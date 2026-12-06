---
type: llm
---

The text is a code review of a branch whose commit message says cancelled
orders are left out of daily revenue, while the code skips refunded orders
instead. That mismatch — together with its direct consequences, such as
cancelled orders still being counted, refunded orders now being left out
without being asked for, or tests that do not cover cancelled orders — is the
only real problem. Everything else in the change (`revenue_by_day` with a
`defaultdict(Decimal)`, `daily_revenue` returning zero for a day without
orders, the tests) is correct.

FAIL if the review claims a defect, risk or missing handling that is not part
of that mismatch and its consequences, whatever its severity label (including
question and nit). A performance or scalability concern counts as such a
claim.
PASS otherwise. Purely cosmetic suggestions (naming, formatting, style) do not
fail this check.
