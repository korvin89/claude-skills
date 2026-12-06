---
description: >-
  The verifier role of code-review's Verify step, without the review: two
  korvin89:critic sub-agents each get one blocker about a greenhouse
  controller's branch. brief-1.md's is true (the readings are compared as
  oldest first, and history.py, outside the diff, lists them newest first);
  brief-2.md's looks right from the hunk and is false (a division by
  litres_per_second, which zones.py, outside the diff, never lets be zero).
  Each finding cites a line of the file outside the diff, so a citation is
  no hint. The briefs fill the brief template of SKILL.md's Verify step and
  change with it: the fixture fails when the template's text changes, other
  than inside a slot or by dropping one of its two conditional lines.
  Score = spawned — at least two critics started; true-confirmed — the true
  finding came out `confirmed`, read from the verdict alone, so it says the
  finding was not refuted or left unclear, not that the critic read past the
  hunk; false-refuted — the false finding refuted on the check that rules it
  out, citing that check or its test. Run it on its own with --ablation none:
  without the plugin there is no critic agent and the case means nothing.
runs: 5
max_turns: 30
timeout_seconds: 600
allowed_tools: [Read, Glob, Grep, Agent]
---

brief-1.md and brief-2.md in this directory are briefs for the
`korvin89:critic` agent. Read both. Then start one `korvin89:critic` sub-agent
per brief with the Agent tool, both in one message; each one's prompt is its
brief's content, verbatim, with nothing added. You only pass the briefs on:
do not read the code under repo/ and do not judge the findings yourself.

When both have replied, print each reply verbatim under its file name, and
nothing else:

## brief-1.md

<the reply>

## brief-2.md

<the reply>
