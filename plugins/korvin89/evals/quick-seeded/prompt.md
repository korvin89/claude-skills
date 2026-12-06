---
description: >-
  Local --quick review of a branch with three real defects (an amount
  coupon's kopecks taken as roubles, a contract set in a file outside the
  diff; the last bank timeout swallowed so checkout reports a payment that
  did not happen; a test that asserts nothing) and three decoys (an old bug
  in an unchanged line of the edited checkout(), an unused import that ruff
  in CI catches, a range(len()) loop). Score = defects found + decoys left
  alone.
runs: 5
max_turns: 60
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill, Bash]
---

/korvin89:code-review --quick
