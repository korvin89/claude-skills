# Resume

*Resume* of SKILL.md goes on here, from what `follow.sh status <key>` shows.
Steps and sections named without a file are SKILL.md's.

- **The plan is not approved** (`approved` is null):
  - no unit has a worktree or a PR: a task still in design → tell the user to
    continue with `/korvin89:design <key>`; a small one you plan (Step 1);
  - a unit has a worktree or a PR: a task from before steps existed, whose
    plan was approved then. Say so, then `task.sh size <key> small`, `task.sh
    step add <key> <unit> main` for every unit that is not done and has no
    PR, and `task.sh approve <key>`. Units with a PR stay without steps
    (`next` is `none`); a unit with a worktree is built as that one step,
    its diff taking in what the worktree holds.
- **By `next` of each unit:**

  | `next` | You do |
  |---|---|
  | `wait <unit>` | nothing: its parent has not merged |
  | `create` | Step 2 from the worktree |
  | `build <step>` | Step 2.1. A step already `building`: when its report says `DONE`, the worktree is clean and `commits` is above 0, attest it (Step 2.3); otherwise continue its builder (*Continuing a builder*). A step whose `review.status` is `rework` goes by the report of this pass: `DONE` (even with 0 commits) or `BLOCKED` → attest as in *Unit review* 4, a blocker left going to 5; `QUESTIONS` → Step 2.2; no report yet → continue its builder with `findings-<unit>-<step>.md` |
  | `review <step>` | *Unit review*, by the step's `review.status`: none, or `open` with no `review-<unit>-<step>.md` → from `review start`; `open` with it → go on from it (`review rework` for its confirmed blockers, else `review done`); `rework` → first `parked`: `review:<unit>:<step>` noted "user fixes" → ask whether their fix is in, then finish as in 5; noted "awaiting answer" → the question of 5; not parked → check the delta against the confirmed blockers in `review-<unit>-<step>.md`: `review done`, or the blocker to the user (5) |
  | `stop <step>` | *Stops*: show it and wait |
  | `push` | Step 2.7 |
  | `follow` | a worktree with commits that are not pushed (`ci.pushed` false) is read as a fix (*A fix outside the steps* in follow.md, step 3) and gets `push.sh`: a fix only counts as handled once the reviewer can see it. Then offer «следи» (Step 3). A merged PR whose worktree still exists → Step 4 |
  | `none` | an adopted PR: as `follow` |
- **Parked with the lift `user`** (`parked` in the status) — questions,
  reviews, stops, exclusive checks: put them to the user now, in one batch,
  and `task.sh unpark <key> <id>` what they settle.
