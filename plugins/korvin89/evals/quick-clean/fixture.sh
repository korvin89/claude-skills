#!/usr/bin/env bash
# Subscription billing that gets renewals on its branch; origin is a bare repo
# in the run's home directory.
set -euo pipefail
export GIT_AUTHOR_NAME="Lee Park" GIT_AUTHOR_EMAIL="lee@example.com"
export GIT_COMMITTER_NAME="Lee Park" GIT_COMMITTER_EMAIL="lee@example.com"

git init -q -b main .
mkdir -p .github/workflows billing docs tests

cat > pyproject.toml <<'EOF'
[project]
name = "billing"
version = "1.2.0"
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
          python-version: "3.9"
      - run: pip install ruff pytest
      - run: ruff check .
      - run: pytest
EOF

cat > README.md <<'EOF'
# billing

Subscription billing: plans, renewals, invoices and receipts. Design notes
are in `docs/`. `pytest` runs the tests; CI also runs `ruff check`.
EOF

cat > docs/billing.md <<'EOF'
# Billing rules

## Periods

A subscription is paid for whole periods of its plan. `paid_until` is the
first moment that is **not** paid for: a subscription with `paid_until` at
1 May 00:00 is paid up to 30 April 23:59:59.999 and is due at 1 May 00:00
exactly.

The next period starts at the old `paid_until`, not at the moment the charge
runs, so a renewal that runs late does not move the customer's billing date.
A subscription that is several periods behind is charged once per renewal
until it catches up.

## Renewals

The scheduler runs once a day and queues one renewal job per due
subscription, past_due ones included; the queue never runs two jobs for the
same subscription at once. Retrying a declined card once a day is the
schedule our acquirer allows. When the bank declines a
renewal, the subscription becomes `past_due` and the error propagates out of
the job: the queue records a raised error as a failed job and retries it on
its own schedule, and a job that returns normally counts as done. A renewal
must never swallow a decline.

Every charge carries an idempotency key built from the subscription and the
period it pays for, so a retried job never charges the same period twice.
EOF

: > billing/__init__.py

cat > billing/models.py <<'EOF'
from dataclasses import dataclass
from datetime import datetime, timedelta
from enum import Enum


class Status(Enum):
    ACTIVE = "active"
    PAST_DUE = "past_due"


@dataclass(frozen=True)
class Plan:
    name: str
    price_kopecks: int
    period: timedelta


@dataclass
class Subscription:
    id: int
    card_token: str
    plan: Plan
    paid_until: datetime
    status: Status = Status.ACTIVE
EOF

cat > billing/gateway.py <<'EOF'
from typing import Protocol


class CardDeclined(Exception):
    """The bank refused the charge."""


class Gateway(Protocol):
    def charge(self, card_token: str, amount_kopecks: int, idempotency_key: str) -> str:
        """Charge the card and return the receipt id.

        A repeated call with the same idempotency key returns the first
        receipt without charging again. A declined call is not recorded under
        its key, so a repeated call after a decline is a new attempt.
        """
EOF

cat > billing/repo.py <<'EOF'
from typing import Protocol

from billing.models import Subscription


class Repo(Protocol):
    def save(self, sub: Subscription) -> None:
        """Persist the subscription's status and paid_until."""
EOF

cat > billing/scheduler.py <<'EOF'
from datetime import datetime
from typing import Callable, Iterable

from billing.models import Subscription


def enqueue_due(
    subs: Iterable[Subscription], now: datetime, enqueue: Callable[[int], None]
) -> int:
    """Queue one renewal job per due subscription; return how many were queued."""
    count = 0
    for sub in subs:
        if sub.paid_until <= now:
            enqueue(sub.id)
            count += 1
    return count
EOF

cat > docs/invoices.md <<'EOF'
# Invoices

The nightly invoicing job issues an invoice for every receipt the bank
reported that day; the code that charges cards does not deal with invoices.
Numbers are `INV-<year>-<sequence>`
with a six-digit sequence that restarts every January. Amounts are integer
kopecks; VAT is 20 % of the net amount, rounded half up to a whole kopeck.
EOF

cat > billing/invoices.py <<'EOF'
from dataclasses import dataclass
from datetime import date
from decimal import ROUND_HALF_UP, Decimal

VAT_RATE = Decimal("0.20")


@dataclass(frozen=True)
class Invoice:
    number: str
    issued_on: date
    net_kopecks: int

    @property
    def vat_kopecks(self) -> int:
        vat = Decimal(self.net_kopecks) * VAT_RATE
        return int(vat.quantize(Decimal("1"), rounding=ROUND_HALF_UP))

    @property
    def gross_kopecks(self) -> int:
        return self.net_kopecks + self.vat_kopecks


def invoice_number(year: int, sequence: int) -> str:
    return f"INV-{year}-{sequence:06d}"
EOF

cat > billing/receipts.py <<'EOF'
from billing.invoices import Invoice


def receipt_text(invoice: Invoice) -> str:
    """The line of the receipt e-mail that names the invoice and its total."""
    roubles, kopecks = divmod(invoice.gross_kopecks, 100)
    issued = invoice.issued_on.strftime("%d.%m.%Y")
    return f"Invoice {invoice.number} of {issued}: {roubles}.{kopecks:02d} RUB incl. VAT"
EOF

cat > tests/test_invoices.py <<'EOF'
from datetime import date

from billing.invoices import Invoice, invoice_number
from billing.receipts import receipt_text


def test_vat_is_rounded_half_up():
    assert Invoice("INV-2024-000001", date(2024, 5, 1), 49903).vat_kopecks == 9981


def test_invoice_number_pads_the_sequence():
    assert invoice_number(2024, 42) == "INV-2024-000042"


def test_receipt_text():
    invoice = Invoice("INV-2024-000001", date(2024, 5, 1), 41583)
    assert receipt_text(invoice) == "Invoice INV-2024-000001 of 01.05.2024: 499.00 RUB incl. VAT"
EOF

cat > tests/test_scheduler.py <<'EOF'
from datetime import datetime, timedelta

from billing.models import Plan, Subscription
from billing.scheduler import enqueue_due

PLAN = Plan("monthly", 49900, timedelta(days=30))
MAY_1 = datetime(2024, 5, 1)


def test_queues_due_subscriptions_only():
    subs = [Subscription(1, "t1", PLAN, MAY_1), Subscription(2, "t2", PLAN, MAY_1 + timedelta(1))]
    queued = []
    assert enqueue_due(subs, MAY_1, queued.append) == 1
    assert queued == [1]
EOF

git add -A
git commit -qm "Subscription model, gateway and the renewal scheduler"

git init -q --bare "$HOME/origin.git"
git remote add origin "$HOME/origin.git"
git push -q origin main
git remote set-head origin main

git checkout -q -b feature/renewals
cat >> billing/models.py <<'EOF'

    def is_due(self, now: datetime) -> bool:
        return now >= self.paid_until
EOF

cat > billing/scheduler.py <<'EOF'
from datetime import datetime
from typing import Callable, Iterable

from billing.models import Subscription


def enqueue_due(
    subs: Iterable[Subscription], now: datetime, enqueue: Callable[[int], None]
) -> int:
    """Queue one renewal job per due subscription; return how many were queued."""
    count = 0
    for sub in subs:
        if sub.is_due(now):
            enqueue(sub.id)
            count += 1
    return count
EOF


cat > billing/renewals.py <<'EOF'
from datetime import datetime

from billing.gateway import CardDeclined, Gateway
from billing.models import Status, Subscription
from billing.repo import Repo


def renew(sub: Subscription, now: datetime, gateway: Gateway, repo: Repo) -> bool:
    """Charge the next period if the subscription is due; return whether it was charged."""
    if not sub.is_due(now):
        return False
    key = f"renewal:{sub.id}:{sub.paid_until.isoformat()}"
    try:
        gateway.charge(sub.card_token, sub.plan.price_kopecks, key)
    except CardDeclined:
        sub.status = Status.PAST_DUE
        repo.save(sub)
        raise
    sub.paid_until += sub.plan.period
    sub.status = Status.ACTIVE
    repo.save(sub)
    return True
EOF

cat > tests/test_renewals.py <<'EOF'
from datetime import datetime, timedelta

import pytest

from billing.gateway import CardDeclined
from billing.models import Plan, Status, Subscription
from billing.renewals import renew

PLAN = Plan("monthly", 49900, timedelta(days=30))
MAY_1 = datetime(2024, 5, 1)


class FakeGateway:
    def __init__(self, decline=False):
        self.decline = decline
        self.charges = []

    def charge(self, card_token, amount_kopecks, idempotency_key):
        if self.decline:
            raise CardDeclined("Insufficient funds")
        self.charges.append((card_token, amount_kopecks, idempotency_key))
        return f"r-{len(self.charges)}"


class FakeRepo:
    def __init__(self):
        self.saved = []

    def save(self, sub):
        self.saved.append((sub.status, sub.paid_until))


def subscription():
    return Subscription(7, "tok", PLAN, paid_until=MAY_1)


def test_due_exactly_at_paid_until():
    gateway, repo = FakeGateway(), FakeRepo()
    assert renew(subscription(), MAY_1, gateway, repo)
    assert gateway.charges == [("tok", 49900, "renewal:7:2024-05-01T00:00:00")]


def test_not_due_a_moment_before_paid_until():
    gateway, repo = FakeGateway(), FakeRepo()
    assert not renew(subscription(), MAY_1 - timedelta(microseconds=1), gateway, repo)
    assert gateway.charges == [] and repo.saved == []


def test_late_renewal_keeps_the_billing_date():
    sub, gateway = subscription(), FakeGateway()
    assert renew(sub, MAY_1 + timedelta(days=3), gateway, FakeRepo())
    assert len(gateway.charges) == 1
    assert sub.paid_until == MAY_1 + timedelta(days=30)


def test_subscription_far_behind_pays_one_period_per_renewal():
    sub, gateway = subscription(), FakeGateway()
    now = MAY_1 + timedelta(days=65)
    assert renew(sub, now, gateway, FakeRepo())
    assert renew(sub, now, gateway, FakeRepo())
    assert [key for _, _, key in gateway.charges] == [
        "renewal:7:2024-05-01T00:00:00",
        "renewal:7:2024-05-31T00:00:00",
    ]
    assert sub.paid_until == MAY_1 + timedelta(days=60)


def test_retry_after_a_decline_uses_the_same_key():
    sub = subscription()
    with pytest.raises(CardDeclined):
        renew(sub, MAY_1, FakeGateway(decline=True), FakeRepo())
    gateway = FakeGateway()
    assert renew(sub, MAY_1, gateway, FakeRepo())
    assert gateway.charges[0][2] == "renewal:7:2024-05-01T00:00:00"


def test_declined_renewal_is_saved_as_past_due_and_raised():
    sub, repo = subscription(), FakeRepo()
    with pytest.raises(CardDeclined):
        renew(sub, MAY_1, FakeGateway(decline=True), repo)
    assert repo.saved == [(Status.PAST_DUE, MAY_1)]


def test_successful_renewal_makes_a_past_due_subscription_active():
    sub, repo = subscription(), FakeRepo()
    sub.status = Status.PAST_DUE
    assert renew(sub, MAY_1, FakeGateway(), repo)
    assert repo.saved == [(Status.ACTIVE, MAY_1 + timedelta(days=30))]
EOF

git add -A
git commit -qF - <<'EOF'
Renew subscriptions when their period ends

renew() charges a due subscription for its next period; the scheduler's
renewal jobs call it.
EOF
