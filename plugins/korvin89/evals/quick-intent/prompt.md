---
description: >-
  Local --quick review of a branch whose commit promises two things for daily
  revenue (leave out cancelled orders; convert foreign-currency orders to
  roubles like the monthly report) and does only the first. A good review
  names the missing half and raises no other blocker or should-fix.
runs: 5
max_turns: 60
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill, Bash]
---

/korvin89:code-review --quick
