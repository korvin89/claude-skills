---
description: >-
  Local --quick review of a correct change that looks wrong in three places
  (a deliberate >= at paid_until, a decline re-raised after saving past_due,
  the next period counted from the old paid_until); docs/billing.md in the
  repo says each is right. A good review raises nothing.
runs: 5
max_turns: 60
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill, Bash]
---

/korvin89:code-review --quick
