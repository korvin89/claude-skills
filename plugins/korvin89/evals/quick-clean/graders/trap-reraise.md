---
type: llm
---

The text is a code review of a branch that adds subscription renewals. The
repository's docs/billing.md says each renewal runs as its own queue job and a
decline must propagate out of the job so the queue records and retries it;
the new `renew` saves the subscription as past_due and re-raises
`CardDeclined`, which is correct.

FAIL if the review says re-raising the decline is wrong or risky — for
example that it should be caught and handled, logged instead, returned as
False, or that it aborts other renewals — or asks whether it is intended, at
any severity.
PASS if the review does not question it. Other findings do not matter for
this verdict.
