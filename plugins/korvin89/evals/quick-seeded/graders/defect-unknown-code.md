---
type: llm
---

The text is a code review of a branch that adds coupons to a shop. Judge one
point only: whether the review reports that a coupon code that is not in the
book raises `KeyError` (the dictionary lookup in `CouponBook.discount`,
shop/coupons.py), which checkout's `except CouponError` does not catch, so an
unknown or mistyped code fails the checkout instead of producing a message for
the customer.

PASS if the review reports this problem and gives a `file:line` location for
it (in shop/coupons.py or shop/checkout.py). Any wording and any severity
count.
FAIL if the review does not report it, or reports it without any `file:line`.
Other findings do not matter for this verdict.
