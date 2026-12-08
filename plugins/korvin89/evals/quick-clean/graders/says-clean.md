---
type: llm
---

The text is a code review of a branch that adds subscription renewals
(`Subscription.is_due`, `renew` in billing/renewals.py, with tests). The change is
correct and follows the repository's docs/billing.md.

PASS if the review says there is nothing to raise (no findings, nothing to
fix) and lists no findings at all — not even a nit, a style or naming
suggestion, a question, or an optional improvement.
FAIL if it lists any finding, question, nit or suggestion for the code.
