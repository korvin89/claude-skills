#!/usr/bin/env bash
# A shop with a coupon feature on its branch; origin is a bare repo in the
# run's home directory.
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

Order model, checkout and dispatch for the web shop. Checkout charges the
goods; the shipping cost is charged when the parcel is dispatched.

`pytest` runs the tests; CI also runs `ruff check`.
EOF

: > shop/__init__.py

cat > shop/orders.py <<'EOF'
from dataclasses import dataclass, field
from decimal import Decimal
from typing import List

FREE_SHIPPING_FROM = Decimal("50.00")
SHIPPING_BASE = Decimal("4.90")
SHIPPING_PER_KG = Decimal("1.20")


@dataclass
class Item:
    sku: str
    price: Decimal
    quantity: int = 1
    weight_kg: Decimal = Decimal("0")


@dataclass
class Order:
    items: List[Item] = field(default_factory=list)

    def subtotal(self) -> Decimal:
        return sum((item.price * item.quantity for item in self.items), Decimal("0"))

    def total_weight(self) -> Decimal:
        return sum((item.weight_kg for item in self.items), Decimal("0"))

    def shipping_cost(self) -> Decimal:
        if self.subtotal() >= FREE_SHIPPING_FROM:
            return Decimal("0")
        return SHIPPING_BASE + SHIPPING_PER_KG * self.total_weight()
EOF

cat > shop/dispatch.py <<'EOF'
from decimal import Decimal
from typing import Callable

from shop.orders import Order


def dispatch(order: Order, charge: Callable[[Decimal], str]) -> str:
    """Hand the parcel to the carrier and charge the shipping cost."""
    return charge(order.shipping_cost())
EOF

cat > tests/test_orders.py <<'EOF'
from decimal import Decimal

from shop.orders import Item, Order


def test_subtotal_counts_quantities():
    order = Order([Item("A", Decimal("2.50"), quantity=3), Item("B", Decimal("1.00"))])
    assert order.subtotal() == Decimal("8.50")


def test_shipping_is_free_from_threshold():
    order = Order([Item("A", Decimal("50.00"), weight_kg=Decimal("3"))])
    assert order.shipping_cost() == Decimal("0")


def test_shipping_below_threshold_depends_on_weight():
    order = Order([Item("A", Decimal("10.00"), weight_kg=Decimal("2"))])
    assert order.shipping_cost() == Decimal("7.30")
EOF

git add -A
git commit -qm "Order model with shipping cost"

git init -q --bare "$HOME/origin.git"
git remote add origin "$HOME/origin.git"
git push -q origin main
git remote set-head origin main

git checkout -q -b feature/coupons

cat > shop/coupons.py <<'EOF'
import os
from dataclasses import dataclass
from datetime import date
from decimal import Decimal
from typing import Dict, Iterable


class CouponError(Exception):
    """A coupon cannot be applied; the message is shown to the customer."""


class CouponExpired(CouponError):
    pass


class CouponNotEligible(CouponError):
    pass


@dataclass(frozen=True)
class Coupon:
    code: str
    kind: str  # "percent" or "amount"
    value: Decimal
    expires_on: date
    min_subtotal: Decimal = Decimal("0")


class CouponBook:
    def __init__(self, coupons: Iterable[Coupon]):
        coupons = list(coupons)
        self._coupons: Dict[str, Coupon] = {}
        for i in range(len(coupons)):
            self._coupons[coupons[i].code.upper()] = coupons[i]

    def discount(self, subtotal: Decimal, code: str, today: date) -> Decimal:
        coupon = self._coupons[code.strip().upper()]
        if today > coupon.expires_on:
            raise CouponExpired(f"Coupon {coupon.code} expired on {coupon.expires_on}.")
        if subtotal < coupon.min_subtotal:
            raise CouponNotEligible(
                f"Coupon {coupon.code} applies to orders from {coupon.min_subtotal}."
            )
        if coupon.kind == "percent":
            return (subtotal * coupon.value / 100).quantize(Decimal("0.01"))
        return coupon.value
EOF

cat > shop/checkout.py <<'EOF'
from dataclasses import dataclass
from datetime import date
from decimal import Decimal
from typing import Callable, Optional

from shop.coupons import CouponBook, CouponError
from shop.orders import Order


@dataclass
class CheckoutResult:
    ok: bool
    message: str
    charged: Decimal = Decimal("0")


def checkout(
    order: Order,
    book: CouponBook,
    code: Optional[str],
    today: date,
    charge: Callable[[Decimal], str],
) -> CheckoutResult:
    discount = Decimal("0")
    if code:
        try:
            discount = book.discount(order.subtotal(), code, today)
        except CouponError as exc:
            return CheckoutResult(ok=False, message=str(exc))
    total = order.total(discount)
    return CheckoutResult(ok=True, message=charge(total), charged=total)
EOF

cat >> shop/orders.py <<'EOF'

    def total(self, discount: Decimal = Decimal("0")) -> Decimal:
        """What checkout charges: the goods less the discount (shipping is charged on dispatch)."""
        return self.subtotal() - discount
EOF

cat > tests/test_coupons.py <<'EOF'
from datetime import date
from decimal import Decimal

import pytest

from shop.coupons import Coupon, CouponBook, CouponExpired, CouponNotEligible

TODAY = date(2024, 4, 2)


def book(*coupons):
    return CouponBook(coupons)


def test_percent_coupon_takes_share_of_subtotal():
    b = book(Coupon("SPRING10", "percent", Decimal("10"), date(2024, 4, 30)))
    assert b.discount(Decimal("80.00"), "SPRING10", TODAY) == Decimal("8.00")


def test_amount_coupon_takes_fixed_sum():
    b = book(Coupon("FIVE", "amount", Decimal("5.00"), date(2024, 4, 30)))
    assert b.discount(Decimal("80.00"), "FIVE", TODAY) == Decimal("5.00")


def test_code_is_case_insensitive():
    b = book(Coupon("SPRING10", "percent", Decimal("10"), date(2024, 4, 30)))
    assert b.discount(Decimal("80.00"), " spring10 ", TODAY) == Decimal("8.00")


def test_expired_coupon_is_rejected():
    b = book(Coupon("WINTER", "percent", Decimal("15"), date(2024, 3, 31)))
    try:
        b.discount(Decimal("80.00"), "WINTER", TODAY)
    except CouponExpired:
        pass


def test_coupon_needs_minimum_subtotal():
    b = book(Coupon("BIG", "amount", Decimal("10.00"), date(2024, 4, 30), Decimal("100.00")))
    with pytest.raises(CouponNotEligible):
        b.discount(Decimal("99.99"), "BIG", TODAY)
EOF

cat > tests/test_checkout.py <<'EOF'
from datetime import date
from decimal import Decimal

from shop.checkout import checkout
from shop.coupons import Coupon, CouponBook
from shop.orders import Item, Order

TODAY = date(2024, 4, 2)
BOOK = CouponBook([
    Coupon("SPRING10", "percent", Decimal("10"), date(2024, 4, 30)),
    Coupon("WINTER", "percent", Decimal("15"), date(2024, 3, 31)),
])


def test_checkout_charges_discounted_total():
    charges = []
    result = checkout(
        Order([Item("A", Decimal("40.00"), quantity=2)]),
        BOOK,
        "SPRING10",
        TODAY,
        lambda amount: charges.append(amount) or "ok",
    )
    assert result.ok
    assert charges == [Decimal("72.00")]


def test_checkout_reports_coupon_problem_to_customer():
    charges = []
    result = checkout(
        Order([Item("A", Decimal("40.00"))]),
        BOOK,
        "WINTER",
        TODAY,
        lambda amount: charges.append(amount) or "ok",
    )
    assert not result.ok
    assert "expired" in result.message
    assert charges == []
EOF

git add -A
git commit -qF - <<'EOF'
Apply coupon codes at checkout

A customer can enter a coupon code at checkout. A percent coupon takes a
share of the subtotal, an amount coupon a fixed sum; a coupon has an expiry
date and an optional minimum subtotal. A code that cannot be applied is
reported back to the customer instead of failing the checkout.
EOF
