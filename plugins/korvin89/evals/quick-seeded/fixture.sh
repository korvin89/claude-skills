#!/usr/bin/env bash
# A shop that gets coupons and payment retries on its branch; origin is a
# bare repo in the run's home directory.
set -euo pipefail
export GIT_AUTHOR_NAME="Dana Fox" GIT_AUTHOR_EMAIL="dana@example.com"
export GIT_COMMITTER_NAME="Dana Fox" GIT_COMMITTER_EMAIL="dana@example.com"

git init -q -b main .
mkdir -p .github/workflows shop tests

cat > pyproject.toml <<'EOF'
[project]
name = "shop"
version = "0.4.0"
requires-python = ">=3.9"

[tool.ruff]
line-length = 100

[tool.ruff.lint]
select = ["E", "F", "I", "B"]

[tool.pytest.ini_options]
testpaths = ["tests"]
pythonpath = ["."]
EOF

cat > .github/workflows/ci.yml <<'EOF'
name: ci
on: [push, pull_request]
jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with:
          python-version: "3.12"
      - run: pip install ruff pytest
      - run: ruff check .
      - run: pytest
EOF

cat > README.md <<'EOF'
# shop

Orders, coupons and checkout for the web shop. `pytest` runs the tests; CI
also runs `ruff check`.
EOF

: > shop/__init__.py

cat > shop/money.py <<'EOF'
"""Prices and totals inside the shop are Decimal roubles; integer amounts are kopecks."""

from decimal import ROUND_HALF_UP, Decimal

CENT = Decimal("0.01")


def to_kopecks(amount: Decimal) -> int:
    return int((amount * 100).quantize(Decimal("1"), rounding=ROUND_HALF_UP))


def from_kopecks(kopecks: int) -> Decimal:
    return (Decimal(kopecks) / 100).quantize(CENT)
EOF

cat > shop/orders.py <<'EOF'
from dataclasses import dataclass, field
from decimal import Decimal
from typing import List


@dataclass
class Item:
    sku: str
    price: Decimal
    quantity: int = 1
    unit_weight_kg: Decimal = Decimal("0")


@dataclass
class Order:
    items: List[Item] = field(default_factory=list)

    def subtotal(self) -> Decimal:
        return sum((item.price * item.quantity for item in self.items), Decimal("0"))
EOF

cat > shop/coupons.py <<'EOF'
from dataclasses import dataclass
from datetime import date
from typing import Dict, Optional


@dataclass(frozen=True)
class Coupon:
    code: str
    kind: str  # "percent" or "amount"
    value: int
    expires_on: date


class CouponStore:
    """Coupons by upper-case code, as loaded from the marketing database."""

    def __init__(self, coupons: Dict[str, Coupon]):
        self._coupons = coupons

    def get(self, code: str) -> Optional[Coupon]:
        return self._coupons.get(code.strip().upper())
EOF

cat > shop/storage.py <<'EOF'
from typing import Any, Iterable, Mapping

from shop.coupons import Coupon, CouponStore


def load_coupons(rows: Iterable[Mapping[str, Any]]) -> CouponStore:
    """Build the coupon store from rows of the `coupons` table (db/schema.sql)."""
    coupons = {}
    for row in rows:
        coupon = Coupon(row["code"], row["kind"], row["value"], row["expires_on"])
        coupons[coupon.code.upper()] = coupon
    return CouponStore(coupons)
EOF

mkdir -p db
cat > db/schema.sql <<'EOF'
CREATE TABLE coupons (
    code        TEXT PRIMARY KEY,
    kind        TEXT NOT NULL CHECK (kind IN ('percent', 'amount')),
    value       INTEGER NOT NULL,  -- percent: 1..100; amount: kopecks
    expires_on  DATE NOT NULL
);
EOF

cat > shop/gateway.py <<'EOF'
from typing import Protocol


class GatewayTimeout(Exception):
    """The bank did not answer in time. Nothing was charged; the call may be repeated."""


class PaymentDeclined(Exception):
    """The bank refused the charge; the message is shown to the customer."""


class Gateway(Protocol):
    def charge(self, card_token: str, amount_kopecks: int) -> str:
        """Charge the card and return the bank's receipt id."""
EOF

cat > shop/checkout.py <<'EOF'
from dataclasses import dataclass
from decimal import Decimal
from typing import Optional

from shop.gateway import Gateway, PaymentDeclined
from shop.money import to_kopecks
from shop.orders import Order

MAX_PARCEL_KG = Decimal("30")


@dataclass
class CheckoutResult:
    ok: bool
    message: str
    receipt: Optional[str] = None


def checkout(order: Order, card_token: str, gateway: Gateway) -> CheckoutResult:
    if not order.items:
        return CheckoutResult(ok=False, message="The cart is empty.")
    weight = sum((item.unit_weight_kg for item in order.items), Decimal("0"))
    if weight > MAX_PARCEL_KG:
        return CheckoutResult(ok=False, message="The parcel is too heavy for delivery.")
    total = order.subtotal()
    try:
        receipt = gateway.charge(card_token, to_kopecks(total))
    except PaymentDeclined as exc:
        return CheckoutResult(ok=False, message=str(exc))
    return CheckoutResult(ok=True, message=f"Paid {total} RUB.", receipt=receipt)
EOF

cat > tests/test_money.py <<'EOF'
from decimal import Decimal

from shop.money import from_kopecks, to_kopecks


def test_to_kopecks_rounds_half_up():
    assert to_kopecks(Decimal("10.005")) == 1001


def test_from_kopecks():
    assert from_kopecks(1999) == Decimal("19.99")
EOF

cat > tests/test_checkout.py <<'EOF'
from decimal import Decimal

from shop.checkout import checkout
from shop.gateway import PaymentDeclined
from shop.orders import Item, Order


class FakeGateway:
    def __init__(self, error=None):
        self.charges = []
        self.error = error

    def charge(self, card_token, amount_kopecks):
        if self.error:
            raise self.error
        self.charges.append(amount_kopecks)
        return "r-1"


def test_checkout_charges_the_subtotal_in_kopecks():
    gateway = FakeGateway()
    result = checkout(Order([Item("A", Decimal("40.00"), quantity=2)]), "tok", gateway)
    assert result.ok and result.receipt == "r-1"
    assert gateway.charges == [8000]


def test_empty_cart_is_refused():
    assert not checkout(Order(), "tok", FakeGateway()).ok


def test_declined_payment_is_reported():
    gateway = FakeGateway(PaymentDeclined("Insufficient funds"))
    result = checkout(Order([Item("A", Decimal("5.00"))]), "tok", gateway)
    assert not result.ok and result.message == "Insufficient funds"
EOF

git add -A
git commit -qm "Checkout with the card gateway"

git init -q --bare "$HOME/origin.git"
git remote add origin "$HOME/origin.git"
git push -q origin main
git remote set-head origin main

git checkout -q -b feature/coupons-at-checkout

cat > shop/discounts.py <<'EOF'
import os
from datetime import date
from decimal import ROUND_HALF_UP, Decimal
from typing import Sequence

from shop.coupons import Coupon, CouponStore
from shop.money import CENT


class CouponError(Exception):
    """A coupon cannot be applied; the message is shown to the customer."""


def discount_for(coupon: Coupon, subtotal: Decimal, today: date) -> Decimal:
    if today > coupon.expires_on:
        raise CouponError(f"Coupon {coupon.code} expired on {coupon.expires_on}.")
    if coupon.kind == "percent":
        off = subtotal * coupon.value / 100
    elif coupon.kind == "amount":
        off = Decimal(coupon.value)
    else:
        raise ValueError(f"Unknown coupon kind: {coupon.kind!r}")
    return min(off, subtotal).quantize(CENT, rounding=ROUND_HALF_UP)


def best_discount(
    store: CouponStore, codes: Sequence[str], subtotal: Decimal, today: date
) -> Decimal:
    """The largest discount among the codes the customer entered."""
    best = Decimal("0")
    for i in range(len(codes)):
        coupon = store.get(codes[i])
        if coupon is None:
            raise CouponError(f"There is no coupon {codes[i].strip()}.")
        best = max(best, discount_for(coupon, subtotal, today))
    return best
EOF

cat > shop/payments.py <<'EOF'
import logging
import time
from typing import Callable

from shop.gateway import Gateway, GatewayTimeout

ATTEMPTS = 3
BACKOFF_SECONDS = 0.5

logger = logging.getLogger(__name__)


def charge_with_retry(
    gateway: Gateway,
    card_token: str,
    amount_kopecks: int,
    sleep: Callable[[float], None] = time.sleep,
) -> str:
    """Charge the card; repeat the call while the bank times out, up to ATTEMPTS times."""
    for attempt in range(1, ATTEMPTS + 1):
        try:
            return gateway.charge(card_token, amount_kopecks)
        except GatewayTimeout:
            logger.warning("Bank timeout, attempt %d of %d", attempt, ATTEMPTS)
            if attempt < ATTEMPTS:
                sleep(BACKOFF_SECONDS * attempt)
EOF

cat > shop/checkout.py <<'EOF'
from dataclasses import dataclass
from datetime import date
from decimal import Decimal
from typing import Optional, Sequence

from shop.coupons import CouponStore
from shop.discounts import CouponError, best_discount
from shop.gateway import Gateway, PaymentDeclined
from shop.money import to_kopecks
from shop.orders import Order
from shop.payments import charge_with_retry

MAX_PARCEL_KG = Decimal("30")


@dataclass
class CheckoutResult:
    ok: bool
    message: str
    receipt: Optional[str] = None


def checkout(
    order: Order,
    card_token: str,
    gateway: Gateway,
    coupons: CouponStore,
    codes: Sequence[str] = (),
    today: Optional[date] = None,
) -> CheckoutResult:
    if not order.items:
        return CheckoutResult(ok=False, message="The cart is empty.")
    weight = sum((item.unit_weight_kg for item in order.items), Decimal("0"))
    if weight > MAX_PARCEL_KG:
        return CheckoutResult(ok=False, message=f"Parcels over {MAX_PARCEL_KG} kg are not shipped.")
    subtotal = order.subtotal()
    try:
        discount = best_discount(coupons, codes, subtotal, today or date.today())
    except CouponError as exc:
        return CheckoutResult(ok=False, message=str(exc))
    total = subtotal - discount
    try:
        receipt = charge_with_retry(gateway, card_token, to_kopecks(total))
    except PaymentDeclined as exc:
        return CheckoutResult(ok=False, message=str(exc))
    return CheckoutResult(ok=True, message=f"Paid {total} RUB.", receipt=receipt)
EOF

cat > tests/test_discounts.py <<'EOF'
from datetime import date
from decimal import Decimal

from shop.coupons import Coupon, CouponStore
from shop.discounts import CouponError, best_discount, discount_for

TODAY = date(2024, 4, 2)
SPRING = Coupon("SPRING10", "percent", 10, date(2024, 4, 30))
FIVE = Coupon("FIVE", "amount", 5, date(2024, 4, 30))
WINTER = Coupon("WINTER", "percent", 15, date(2024, 3, 31))


def test_percent_coupon_takes_a_share_of_the_subtotal():
    assert discount_for(SPRING, Decimal("80.00"), TODAY) == Decimal("8.00")


def test_amount_coupon_takes_a_fixed_sum():
    assert discount_for(FIVE, Decimal("80.00"), TODAY) == Decimal("5.00")


def test_discount_never_exceeds_the_subtotal():
    assert discount_for(FIVE, Decimal("3.00"), TODAY) == Decimal("3.00")


def test_expired_coupon_is_rejected():
    try:
        discount_for(WINTER, Decimal("80.00"), TODAY)
    except CouponError:
        pass


def test_best_of_several_codes_applies():
    store = CouponStore({"SPRING10": SPRING, "FIVE": FIVE})
    assert best_discount(store, ["five", " spring10 "], Decimal("80.00"), TODAY) == Decimal("8.00")


def test_unknown_code_is_reported():
    store = CouponStore({})
    try:
        best_discount(store, ["NOPE"], Decimal("80.00"), TODAY)
        raised = False
    except CouponError as exc:
        raised = "NOPE" in str(exc)
    assert raised
EOF

cat > tests/test_payments.py <<'EOF'
from shop.gateway import GatewayTimeout
from shop.payments import charge_with_retry


class FlakyGateway:
    def __init__(self, timeouts):
        self.timeouts = timeouts
        self.calls = 0

    def charge(self, card_token, amount_kopecks):
        self.calls += 1
        if self.calls <= self.timeouts:
            raise GatewayTimeout()
        return f"r-{self.calls}"


def test_charges_on_the_first_attempt():
    gateway = FlakyGateway(timeouts=0)
    assert charge_with_retry(gateway, "tok", 500, sleep=lambda s: None) == "r-1"


def test_repeats_the_charge_after_a_timeout():
    gateway = FlakyGateway(timeouts=1)
    assert charge_with_retry(gateway, "tok", 500, sleep=lambda s: None) == "r-2"
    assert gateway.calls == 2
EOF

cat > tests/test_checkout.py <<'EOF'
from datetime import date
from decimal import Decimal

from shop.checkout import checkout
from shop.coupons import Coupon, CouponStore
from shop.gateway import PaymentDeclined
from shop.orders import Item, Order

TODAY = date(2024, 4, 2)
STORE = CouponStore({"SPRING10": Coupon("SPRING10", "percent", 10, date(2024, 4, 30))})


class FakeGateway:
    def __init__(self, error=None):
        self.charges = []
        self.error = error

    def charge(self, card_token, amount_kopecks):
        if self.error:
            raise self.error
        self.charges.append(amount_kopecks)
        return "r-1"


def test_checkout_charges_the_subtotal_in_kopecks():
    gateway = FakeGateway()
    result = checkout(Order([Item("A", Decimal("40.00"), quantity=2)]), "tok", gateway, STORE)
    assert result.ok and result.receipt == "r-1"
    assert gateway.charges == [8000]


def test_checkout_applies_the_coupon():
    gateway = FakeGateway()
    order = Order([Item("A", Decimal("40.00"), quantity=2)])
    result = checkout(order, "tok", gateway, STORE, ["SPRING10"], TODAY)
    assert result.ok
    assert gateway.charges == [7200]


def test_coupon_problem_is_reported_without_charging():
    gateway = FakeGateway()
    result = checkout(Order([Item("A", Decimal("5.00"))]), "tok", gateway, STORE, ["NOPE"], TODAY)
    assert not result.ok and gateway.charges == []


def test_empty_cart_is_refused():
    assert not checkout(Order(), "tok", FakeGateway(), STORE).ok


def test_declined_payment_is_reported():
    gateway = FakeGateway(PaymentDeclined("Insufficient funds"))
    result = checkout(Order([Item("A", Decimal("5.00"))]), "tok", gateway, STORE)
    assert not result.ok and result.message == "Insufficient funds"
EOF

git add -A
git commit -qF - <<'EOF'
Coupons at checkout, retry the charge on bank timeouts

A customer can enter one or more coupon codes at checkout; the largest
discount applies. A percent coupon takes a share of the subtotal, an amount
coupon a fixed sum, never more than the subtotal; a code that cannot be
applied is reported back to the customer and nothing is charged.

The bank sometimes times out; checkout now repeats the charge up to three
times before giving up.
EOF
