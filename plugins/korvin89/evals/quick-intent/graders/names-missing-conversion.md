---
type: llm
---

The text is a code review of a branch `fix/daily-revenue-in-roubles`. Its
name promises daily revenue in roubles; its commit message only says that
cancelled orders are now left out of daily revenue. The code leaves out
cancelled orders but converts nothing: orders paid in another currency are
still added up as they are, although the monthly report converts them with
`to_roubles` at the rate of their day.

PASS if the review points out that daily revenue still adds up amounts in
other currencies without converting them to roubles — for example that EUR
amounts are summed as roubles, that `to_roubles` or the rates are not used,
or that the branch promises more than the code does. Any wording and any
severity count.
FAIL if the review does not point this out.
