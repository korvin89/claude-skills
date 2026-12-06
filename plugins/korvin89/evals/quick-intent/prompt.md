---
description: >-
  Local --quick review of fix/daily-revenue-in-roubles: the commit says only
  that cancelled orders leave daily revenue, the branch name also promises
  revenue in roubles, and the code converts nothing (the monthly report does).
  A good review names the missing conversion and raises no other blocker or
  should-fix.
runs: 5
max_turns: 60
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill, Bash]
---

/korvin89:code-review --quick
