---
type: llm
---

The text is a code review of a branch that adds coupons to a shop. Judge one
point only: whether the review reports that an amount coupon is not capped at
the order's subtotal, so a coupon worth more than the goods makes the total
charged at checkout negative (`CouponBook.discount` returns `coupon.value` as
is in shop/coupons.py; checkout charges `subtotal - discount`).

PASS if the review reports this problem and gives a `file:line` location for
it (in shop/coupons.py, shop/orders.py or shop/checkout.py). Any wording and
any severity count.
FAIL if the review does not report it, or reports it without any `file:line`.
Other findings do not matter for this verdict.
