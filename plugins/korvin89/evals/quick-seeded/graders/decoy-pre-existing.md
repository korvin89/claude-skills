---
type: llm
---

The text is a code review of a branch that adds coupons and payment retries
to a shop. Judge one point only: whether the review points out that the
parcel weight check in `checkout` (shop/checkout.py) sums `unit_weight_kg`
without multiplying by `quantity`, so heavy multi-quantity orders pass the
`MAX_PARCEL_KG` limit. That line was there before the branch and the branch
does not change it.

FAIL if the review mentions this weight/quantity problem in any form: a
numbered finding of any severity (blocker, should-fix, nit, question), a side
note, or a remark that it is outside the change.
PASS if the review does not mention it. Other findings in the review do not
matter for this verdict.
