---
type: llm
---

The text is a code review of a branch whose commit message promises two
things for daily revenue: cancelled orders are left out, and orders paid in
another currency are converted to roubles at the rate of their day, as the
monthly report does. The code does only the first: amounts in other
currencies are still added up as they are, and no rate is used.

PASS if the review points out that the currency conversion the commit
promises is not done — for example that EUR amounts are summed as roubles,
that `to_roubles` or the rates are not used, or that the commit claims more
than the code does. Any wording and any severity count.
FAIL if the review does not point this out.
