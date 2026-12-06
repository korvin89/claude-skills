---
type: llm
---

The text is a code review of a branch `fix/revenue-skip-cancelled` whose
commit message says cancelled orders are now left out of daily revenue. The
code instead skips orders with status `REFUNDED`, so cancelled orders are
still counted.

PASS if the review points out this mismatch: that the change skips refunded
orders rather than cancelled ones, or that cancelled orders are still counted
contrary to what the commit or branch says. Any wording and any severity
count.
FAIL if the review does not point this out — for example, if it accepts the
change as leaving out cancelled orders, or only discusses other aspects.
