#!/usr/bin/env bash
# A revenue report with a fix on its branch; origin is a bare repo in the
# run's home directory.
set -euo pipefail
export GIT_AUTHOR_NAME="Sam Reid" GIT_AUTHOR_EMAIL="sam@example.com"
export GIT_COMMITTER_NAME="Sam Reid" GIT_COMMITTER_EMAIL="sam@example.com"

git init -q -b main .
mkdir -p .github/workflows reports tests

cat > pyproject.toml <<'EOF'
[project]
name = "reports"
version = "2.0.1"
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
# reports

Sales reports for the finance team. `pytest` runs the tests; CI also runs
`ruff check`.
EOF

: > reports/__init__.py

cat > reports/orders.py <<'EOF'
from dataclasses import dataclass
from datetime import date
from decimal import Decimal
from enum import Enum


class OrderStatus(Enum):
    PAID = "paid"
    CANCELLED = "cancelled"  # cancelled before payment was taken; never charged
    REFUNDED = "refunded"  # paid, then returned and refunded


@dataclass(frozen=True)
class Order:
    id: int
    placed_on: date
    amount: Decimal
    status: OrderStatus = OrderStatus.PAID
EOF

cat > reports/revenue.py <<'EOF'
from datetime import date
from decimal import Decimal
from typing import Iterable

from reports.orders import Order


def daily_revenue(orders: Iterable[Order], day: date) -> Decimal:
    """Sum of the amounts of the orders placed on `day`."""
    total = Decimal("0")
    for order in orders:
        if order.placed_on == day:
            total += order.amount
    return total
EOF

cat > tests/test_revenue.py <<'EOF'
from datetime import date
from decimal import Decimal

from reports.orders import Order
from reports.revenue import daily_revenue

MAY_1 = date(2024, 5, 1)
MAY_2 = date(2024, 5, 2)


def test_daily_revenue_sums_the_orders_of_that_day():
    orders = [
        Order(1, MAY_1, Decimal("10.00")),
        Order(2, MAY_1, Decimal("5.50")),
        Order(3, MAY_2, Decimal("7.00")),
    ]
    assert daily_revenue(orders, MAY_1) == Decimal("15.50")
EOF

git add -A
git commit -qm "Daily revenue report"

git init -q --bare "$HOME/origin.git"
git remote add origin "$HOME/origin.git"
git push -q origin main
git remote set-head origin main

git checkout -q -b fix/revenue-skip-cancelled

cat > reports/revenue.py <<'EOF'
from collections import defaultdict
from datetime import date
from decimal import Decimal
from typing import Dict, Iterable

from reports.orders import Order, OrderStatus


def revenue_by_day(orders: Iterable[Order]) -> Dict[date, Decimal]:
    """Revenue per day, for the days that have orders."""
    totals: Dict[date, Decimal] = defaultdict(Decimal)
    for order in orders:
        if order.status is OrderStatus.REFUNDED:
            continue
        totals[order.placed_on] += order.amount
    return dict(totals)


def daily_revenue(orders: Iterable[Order], day: date) -> Decimal:
    """Revenue of the orders placed on `day`."""
    return revenue_by_day(orders).get(day, Decimal("0"))
EOF

cat > tests/test_revenue.py <<'EOF'
from datetime import date
from decimal import Decimal

from reports.orders import Order, OrderStatus
from reports.revenue import daily_revenue, revenue_by_day

MAY_1 = date(2024, 5, 1)
MAY_2 = date(2024, 5, 2)


def test_daily_revenue_sums_the_orders_of_that_day():
    orders = [
        Order(1, MAY_1, Decimal("10.00")),
        Order(2, MAY_1, Decimal("5.50")),
        Order(3, MAY_2, Decimal("7.00")),
    ]
    assert daily_revenue(orders, MAY_1) == Decimal("15.50")


def test_daily_revenue_of_a_day_without_orders_is_zero():
    assert daily_revenue([Order(1, MAY_1, Decimal("10.00"))], MAY_2) == Decimal("0")


def test_revenue_leaves_out_refunded_orders():
    orders = [
        Order(1, MAY_1, Decimal("10.00")),
        Order(2, MAY_1, Decimal("5.50"), OrderStatus.REFUNDED),
    ]
    assert daily_revenue(orders, MAY_1) == Decimal("10.00")


def test_revenue_by_day_groups_orders_by_day():
    orders = [
        Order(1, MAY_1, Decimal("10.00")),
        Order(2, MAY_2, Decimal("7.00")),
        Order(3, MAY_2, Decimal("3.00")),
    ]
    assert revenue_by_day(orders) == {MAY_1: Decimal("10.00"), MAY_2: Decimal("10.00")}
EOF

git add -A
git commit -qF - <<'EOF'
Leave cancelled orders out of daily revenue

Cancelled orders were counted in the daily revenue report although the
customer was never charged for them. Revenue now skips cancelled orders.
Also adds revenue_by_day, which the weekly report will use.
EOF
