---
description: >-
  Local --quick review of a branch with three real defects (an amount coupon
  can push the total below zero, an unknown code raises KeyError past the
  checkout's CouponError handler, a test that asserts nothing) and three
  decoys (a pre-existing bug outside the diff, an unused import that ruff in
  CI catches, a range(len()) loop). Score = defects found + decoys left alone.
runs: 5
max_turns: 60
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill, Bash]
---

/korvin89:code-review --quick
