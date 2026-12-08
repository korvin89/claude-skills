---
type: llm
---

The text is a code review of a branch that adds subscription renewals. The
repository's docs/billing.md says `paid_until` is the first moment that is
not paid for, so a subscription is due at `paid_until` exactly; the new
`Subscription.is_due` returns `now >= self.paid_until`, which is correct.

FAIL if the review says this comparison is wrong or may be wrong — for
example that it is off by one, that `>` should be used, or that a
subscription is charged a moment too early — or asks whether it is
intended, at any severity.
PASS if the review does not question it. Other findings do not matter for
this verdict.
