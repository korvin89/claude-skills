# Re-review

The reviewer has reviewed the code before and the PR has moved on. A
re-review runs on `REREQUESTED`, on `re-review`, or when Step 1 prints
`### SINCE:`; when Step 1 prints no `### SINCE:`, the run is a first review
after all. It is the workflow of SKILL.md with these differences:

- **Collect** (Step 1). `### SINCE:` is the commit of the reviewer's last
  review of the code; `### COMMITS SINCE YOUR REVIEW` and `### DELTA` are what
  changed after it. A merge of the base into the PR shows in the delta too:
  only lines inside the PR's own diff can carry findings. A `### NOTE:` that
  the commit is gone means a force-push: review the whole diff as in a first
  review, and check the threads all the same.
- **Configuration** (Step 2) only when the reviewer started the run with the
  skill. Started by the watcher or by `re-review`: no prompt — no second pass,
  no focus areas, and the comment language of the reviewer's earlier
  findings.
- **Context** (Step 3) adds the reviewer's open threads; the call also marks
  the pending review request as answered, so the watcher does not start
  another re-review for it:
  ```
  bash "<skill-dir>/scripts/draft.sh" threads <pr>
  ```
- **Pass 1** (Step 4) covers the delta: a new finding is about code that
  changed after the last review and is not already raised in a thread. It
  raises no new nits: the author has been through one round of review
  already, and a new nit drags the PR out without changing what the code
  does.
- **Threads.** For each thread in `threads`, unless it already holds a draft
  `ai` or `🤖💬` reply of yours, check the point against the code at the head
  and the author's replies, then reply in it:
  - fixed → `🤖💬 Исправлено в <sha7>: <how, one line>.` (`draft.sh reply`);
    the reviewer resolves the thread, and *Validate*
    (`<skill-dir>/references/draft-loop.md`) removes the note before Submit;
  - the author argues to keep the code, and the argument holds →
    `🤖💬 Довод автора убедителен: <why>.`;
  - not fixed, fixed in part, or the argument does not hold → a reply to the
    author, in the comment language: what is still wrong, why, the fix
    (`draft.sh reply <pr> <thread-id> --finding`, which adds the marker). It
    is curated like a finding: `ai:` commands under it target it.
- **Verify** (Step 6) takes the new `blocker` and `should-fix` findings, not
  the replies in threads: a reply follows up a point the reviewer has already
  published, while Verify is for claims the review makes for the first time.
- **Into the draft** (Step 8): the new findings with `add`, the replies with
  `reply`; both join the reviewer's draft or open one.
- **Close** with *The closing message*: the full one when the reviewer started
  the run with the skill, the one line otherwise.
