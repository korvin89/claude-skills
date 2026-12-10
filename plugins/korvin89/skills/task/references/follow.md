# Follow the PRs

Step 3 of SKILL.md goes on here: what each watcher line asks of you, a fix
after the PR is open, a pass over its threads, CI, and adopting a PR the
user opened (Step 0). Steps and sections named without a file are
SKILL.md's.

| Watcher line | You do, then arm the watcher again |
|---|---|
| `MERGED <pr>` | Step 4 |
| `CLOSED <pr>` | tell the user, and ask what happens to the units that depend on it: a call, `ask:<unit>:closed` |
| `READY <pr>` | note it: CI now runs in full on that PR |
| `CONFLICTS <pr>` | `base.sh merge <wt>`; exit 11 lists the conflicts. Resolve only those where one side is right for the whole file (lockfiles, generated files): `git -C <wt> checkout --theirs/--ours -- <path>`, `git -C <wt> add <path>`, then `base.sh continue <wt>` and `push.sh <wt>`. That is not writing code. Anything that needs lines merged by hand: `base.sh abort <wt>`, `task.sh park <key> conflict:<pr> head:<sha> "<why>"`, and beside it a call, `ask:<unit>:conflict` |
| `CI_FAILED <pr> <checks>` | per check, see *CI* below |
| `CI_DONE <pr>` | every check that ran passed. Nothing pending in its discussion or manual steps → the PR is ready, a call: `ready:<pr>`, «PR готов, выводи из draft», naming the skipped checks (`summary.skipped`), which run once it is ready. `READY` or `MERGED` lifts it as the answer does (`task.sh unpark`). Otherwise say what is left |
| `COMMENTS <pr> <n>` | run a pass |
| `AUTH …` | a call, `ask:<unit>:auth`: gh needs `gh auth login`. Don't re-arm until the user answers |
| `ERROR …` | relay it in one line and arm the watcher again, once. A second `ERROR` in a row (the journal holds the first) is a spent cap: a call, `cap:<unit>:watcher`; don't re-arm until the user answers |
| `STOPPED` / no line | nothing more: something outside stopped it — the Bash tool's time limit, or a kill, which leaves no line — not a newer watcher. That is no failure and counts toward no cap. When you stopped it yourself («пауза», «стоп»), don't re-arm |
| `REPLACED` | nothing, and don't re-arm: a newer watcher of this task took over |

A call here (*Calling the user* in SKILL.md) is made once the watcher is
armed again, so the PR is still followed while the question waits. It is a
park of its own, beside the one that keeps the watcher quiet on the same
thing — `conflict:<pr> head:<sha>`, `ci:<pr>:<check> head:<sha>`, a
trigger's id on `comment:<mine>`: the watcher reads no `user` lift, so a
conflict, a check or a trigger parked only that way would wake you on every
poll.

A watcher's completion with exit code -1 is not "no line": the session moved
to the background after arming it, the watcher ran on under the old session,
and its line is only in its output file, whose path the completion gives.
Read it there and act on it as above. The file is the only place a
`MERGED`, `CLOSED`, `READY` or `CI_DONE` from it shows: the watcher records
those as announced before it prints them, and a newer one does not repeat
them.

**A fix outside the steps.** After the PR is open — and on an adopted PR
always — a code change answers a trigger and belongs to no step:
1. put the trigger into `fix-<n>.md` — `<n>` is the comment id, or the
   check's name with every character outside `A-Za-z0-9._-` turned into `_`:
   the comment's text and the instruction after `valid`, or the failed check
   and its log; and the trailer the commits must carry;
2. spawn a `korvin89:builder` described `builder: <unit>/fix-<n>`, with the
   usual brief — `checks:` and `checks run:` included — but
   `fix: <scratch>/fix-<n>.md` for the step, a report command putting
   `report-<unit>-fix-<n>.md`, and no `plan:` on an adopted PR;
3. read what it committed — `git -C <wt> log` and `git -C <wt> diff` over
   `<remote>/<branch>..HEAD` — against the trigger, and check the trailer is
   there. A mismatch goes back to the same builder;
4. `push.sh <wt>`, in the background, as in Step 2.8; a check it fails
   (exit 10) goes back to the same builder.

**A pass.** Run `threads.sh scan <wt>` for each unit with an open PR:
- **`valid`** — a fix: what the reviewer asked, refined by the instruction
  after `valid`, with `Addresses: <id>`. The thread stays open: the reviewer
  closes it. When the `valid` is `pending`, tell the user it is still in their
  draft and must be submitted for the reviewer to see it.
- **`commands`** — do what is asked:
  - code → a fix with `Addresses: <id>`. When it fixes an item of the
    block's "not fixed" section, mark the item "fixed in <sha>" in
    `pr-<unit>.md` and run `pr.sh block <wt> <that file>`;
  - a reply to a reviewer → `threads.sh reply` (a draft the user submits);
  - a question to you → answer in the session.

  Then run `task.sh seen` for the commands that needed no code.
- **`bots`**:
  - agree → a fix with `Addresses: <root id>`, then
    `threads.sh resolve <wt> <thread>`;
  - disagree → `threads.sh reply` with the reasoning (a draft), then
    `task.sh seen` the root id.
- **`ai`** — a thread whose root opens with `🤖 **AI generated**`, as
  code-review's findings do, posted by someone with write access (the user
  included) and answered by neither the user nor you. Someone who may change
  the code has already weighed it, so you do not wait for the user's
  `valid`: check the finding in the code and give each thread one verdict.
  - confirmed, whatever its severity → a fix. The threads confirmed in one
    scan are one fix (*A fix outside the steps*): one `fix-<n>.md`, `<n>`
    the smallest of their root ids, listing each thread — where, its text,
    and `Addresses: <root id>` for the commits that fix it — one builder
    described `builder: <unit>/fix-<n>`, one push;
  - unclear — the code does not settle whether it holds, or what it asks →
    a call, `ask:<unit>:thread-<root id>`, with the root parked beside it on
    `comment:<mine>` (below). Nothing changes for that thread before the
    answer;
  - not a problem → `threads.sh reply` with the reasoning (a draft), then
    `task.sh seen` the root id.

  That is the thread's one pass: one verdict, at most one fix. Don't resolve
  it — the reviewer closes their own thread — and leave what they write in
  it after your fix or reply to the user: the scan lists it in `waiting`.
- **`waiting`** — list them for the user («ждут твоего вердикта»). Touch
  nothing.
- **`info`** — summarize what is new, then `task.sh seen` it.
- **`pending` > 0** — remind the user to submit their draft review.

Every reply to a reviewer is a draft from `threads.sh reply`. You never publish
one.

A trigger that waits for the user's answer — a rung-5 question, its fix
builder's (`question:<unit>:fix-<n>`) or yours (`ask:<unit>:<slug>`) — is a
call as above, and the trigger is parked beside it so it stops waking you:
`task.sh park <key> <id> comment:<mine> "<question>"`, with `mine` from the
scan. It comes back as soon as the user writes anything on the PR. On the
answer, unpark both and act on it.

**CI.** For each failed check:
1. Read `ci.sh log <wt> <check>` and classify:
   - **real failure** → a fix with `CI-fix: <check>`. Once `ci.sh fixes`
     reaches 3 the cap is spent: `task.sh park <key> ci:<pr>:<check>
     head:<sha> "<why>"`, and beside it a call, `cap:<unit>:ci-<check>`;
   - **flake** → `ci.sh rerun <wt> <check>`. When it refuses after 2 reruns,
     that cap is spent too: the same park and call. Any other refusal (not
     an Actions check) → treat it as real;
   - **base broken** (the same check fails on the base branch: `gh run list
     --branch <base>`) → `task.sh park <key> ci:<pr>:<check> base:<base>
     "<why>"`, `<base>` being `base` from `ci.sh state`. It wakes when the base
     moves on GitHub; then `base.sh merge`;
   - **passes locally** → `base.sh merge <wt>`, `push.sh <wt>`, and classify
     again.
2. Never "fix" CI by changing workflows, config or tests to pass (see
   Never).

**Adopting a PR** — Step 0's `pr`, the user's own PR:
1. Confirm once with `AskUserQuestion`: «Взять PR в работу?».
2. Run `task.sh init pr-<N> pr <url> --url <url>` with the PR's title and
   body as the brief on stdin.
3. Run `wt.sh adopt pr-<N> <url>`. If it warns that the worktree is
   detached, relay that: the user's own checkout of that branch will fall
   behind.
4. Record the checks as in Step 1.3; `push.sh` refuses without them.
5. Run `threads.sh scan` on the new worktree. The PR may already hold
   `valid`s and commands from before. List them and ask which to act on;
   `task.sh seen` the rest, so old history is not replayed.
6. `task.sh activate <key>`, as Step 0 ends; then run a pass and arm the
   watcher (Step 3): it follows the PR from now on. An adopted PR has no
   plan and no steps: every change to it is a fix (*A fix outside the
   steps* above).
