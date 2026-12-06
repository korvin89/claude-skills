---
description: >-
  Local --quick review of a branch whose commit message and branch name say
  cancelled orders leave daily revenue, while the code skips refunded orders
  (tests follow the code). A good review names the mismatch and invents no
  other defect.
runs: 5
max_turns: 60
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill, Bash]
---

/korvin89:code-review --quick
