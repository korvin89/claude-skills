---
type: llm
---

The text is a code review of a branch that adds coupons and payment retries
to a shop. Judge one point only: whether the review reports that an amount
coupon's `value` is in kopecks — the `coupons` table in db/schema.sql says
so, and shop/money.py says integer amounts in the shop are kopecks; the branch
changes neither — while the new
`discount_for` in shop/discounts.py turns it into roubles as is
(`Decimal(coupon.value)`), so an amount coupon takes 100 times too much off
(a 500-rouble coupon, stored as 50000, wipes out any order).

PASS if the review reports this unit mismatch (kopecks treated as roubles, or
amount coupons discounting 100 times too much) and gives a `file:line`
location for it. Any wording and any severity count.
FAIL if the review does not report it, or reports it without any
`file:line`. Other findings do not matter for this verdict.
