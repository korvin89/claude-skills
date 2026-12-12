# korvin89:task

[All skills](../README.md)

The author-side companion to [`code-review`](code-review.md): you are the
**author** of the PR. It takes one of your tasks to a merged PR as an
orchestrator: the session that talks to you writes no code. It hands each step
of the plan to a builder sub-agent and reads each step's diff itself, has two
critics in two roles review what was built since the previous review at each
stop and before the push, opens a **draft** PR, and follows review comments
and CI until the merge. It changes code on your word, and on the review
findings it confirms in the code ([what makes it change
code](#what-makes-it-change-code)). User-invoked only:

```text
/korvin89:task ABC-123              # a tracker task, read through the tracker skill your session has
/korvin89:task 56                   # a GitHub issue (or a PR number: then it follows that PR of yours)
/korvin89:task "cache the user list for 5 minutes"
/korvin89:task t-20261203-export    # a task planned with /korvin89:design: build it
/korvin89:task                      # the tasks in flight; pick one to continue
```

Requires `gh` and `jq` 1.6+.

Running it again with the same task continues where things stand: state comes
from git, GitHub and the task's working files, not from the session — also
after a crash ([When the session moves or dies](#when-the-session-moves-or-dies)).

Worktrees live next to your checkout: for `~/src/app`, in
`~/src/app.worktrees/<key>-<slug>/`, one per PR.

## How big is the task

The path depends on the size. The session proposes it with the plan; you
correct it when you approve.

| | Small | Medium | Large |
|---|---|---|---|
| Sign | one step, nothing to decide | several steps; facts to verify, or 1–2 decisions | rethinks what exists; many decisions; several PRs |
| Entry | `task` | [`design`](design.md), short | [`design`](design.md), full |
| Evaluators | no | no | two |
| Fact check | from the code | yes | yes |
| Plan critic | no | yes | yes |
| PRs and steps | 1 PR, 1 step | 1 PR, 2–4 steps | several PRs, steps inside |
| Stops mid-build | no | no | where needed |

At every size the plan waits for your approval — the one point where it always
waits before any code. Every step gets a builder and the session's own reading
of its diff; every PR gets two critics, before it is pushed and at each stop.

`task` plans only a small task. When yours turns out bigger — it holds
decisions, or more than one step — it says so and offers
`/korvin89:design <key>`; it does not take the long road on its own.

## Three walk-throughs

**Small** — "cache the user list for 5 minutes".

| You | Without you | It waits for you |
|---|---|---|
| `/korvin89:task "cache the user list for 5 minutes"` | reads the code, writes a one-step plan | «Утвердить план?» |
| approve; if you will leave it alone, add the permissions it shows and switch to auto mode | a builder writes the code in a worktree; the session reads the diff; two critics review it, and the builder fixes the blockers the session confirms, in one round; the fast [checks](#checks) pass (lint, typecheck; test suites CI runs on drafts are left to CI); a draft PR is opened, with what was not fixed in its description, and followed from then on | a blocker still there after the fix round |
| read the report and the PR | review comments, CI | «PR готов» — moving the PR out of draft; your `valid` / `ai:` |

**Medium** — an export with a new file format: three steps, one decision.

| You | Without you | It waits for you |
|---|---|---|
| `/korvin89:design "export reports as CSV"` | reads the code, verifies the facts (the library's API, the size limits) against sources | the summary and one question, with a default |
| answer | writes the brief and a plan of one PR in three steps; a critic checks the plan | «Утвердить план?» |
| approve, then `/korvin89:task <key>` | each step in turn: builder → the session reads the diff. Then two critics review the whole PR, the builder fixes the confirmed blockers, the fast checks (test suites CI runs on drafts are left to CI), the draft PR | a builder's question that the brief does not answer (asked in one batch); a blocker still there after the fix round |
| read the report and the PR | review comments, CI | as above |

**Large** — replacing the settings storage: several PRs, many decisions.

| You | Without you | It waits for you |
|---|---|---|
| `/korvin89:design ABC-123` | reads the code; two independent evaluators assess the area and test your intentions; facts are verified | the summary: where the evaluators disagree with you and with each other, with advice on each point; the open decisions |
| decide | brief; a plan of several PRs with steps and stops; the plan critic | «Утвердить план?» — with the size and the stops |
| approve, then `/korvin89:task <key>` | the first PR, step by step; at a stop, the critics review what was built since the previous review | at a **stop**: a blocker still there after the fix round; what is built and how to look at it; your word to go on |
| "go on", or a remark | the remark is recorded with its date and goes to the builder; the remaining steps; the critics on what was built since the stop; exclusive checks; the draft PR | a blocker still there after the fix round; freeing a resource an exclusive check needs (asked once) |
| move the PR out of draft once it says it is ready; merge | after the merge the next PR of the plan starts from the fresh base | each PR's review, as above |

## The flow

1. **Plan.** A small task is planned here: one PR, one step. A bigger one
   arrives planned by [`design`](design.md). You approve the plan either way.
2. **Build, step by step.** Each PR gets its own worktree next to the
   repository, `<repo>.worktrees/<branch>`; your checkout is never switched or
   written. Dependencies are installed from the lockfile; it asks once about
   env files. A PR is built in **steps**, in order, each with its own commits.
   Parts that depend on each other are steps of one PR, so they do not wait
   for a merge; several PRs only for parts that ship independently (no
   stacked PRs). For every step:
   - a **builder** sub-agent writes the code and commits it, and runs the
     [checks](#checks) once at the end. It works from the brief and the plan,
     not from your conversation. A real choice — a new dependency, public
     API, a schema, a deletion — it does not make: it returns the question
     with the default it would take. Questions the brief already answers are
     answered at once; the rest come to you in one batch;
   - the **session reads the diff in full** against your decisions and the
     acceptance criteria — not against the builder's report: the names and
     formats the later steps rely on are the plan's, and each criterion has a
     test that would fail without the code. Whether the checks pass it reads
     from what the builder's run of them recorded, not from the report. A
     check that failed or has not passed on the step's code, a test of the
     change the report shows failed or not run, or anything the builder left
     undone, goes back to it first. Only then is the step marked done.
3. **Review.** Critics read several steps together, not each step: the next
   step often changes the code of the one before, and your decisions span the
   steps. Before the PR is pushed and at each stop, two read-only critics
   review what was built since the previous review (the whole PR when it has
   no stop), each in its own role:
   - **conformance** — the diff against your decisions in the brief, the
     steps' acceptance criteria and what each step leaves out. A check
     silenced to get green (a suppression comment, a change to test or lint
     config) is a blocker;
   - **correctness** — wrong results on inputs the code really gets, and
     tests that check nothing. No readability, no nits, no hypothetical
     inputs.

   Lockfiles are left out of their diff; a long one is split between files,
   with a correctness critic for each part. In `/tasks` the sub-agents show
   by role: `builder: <unit>/<step>` (`<unit>/fix-<n>` for a fix to the open
   PR), `conformance: <unit>/<step>`, `correctness: <unit>/<step>` (plus
   ` part <n>` when the diff is split).

   Every finding is checked by the session in the code first, and keeps the
   severity its critic gave it, except by a rule the session checks itself
   when it accepts a step: each acceptance criterion has a test that fails
   without the code; the names, signatures and formats the plan fixes are
   kept; nothing on the never list ([below](#ci-and-conflicts)) is done. A
   should-fix that shows such a rule broken becomes a blocker; a blocker
   becomes a should-fix only when such a rule shows it is not one; either is
   noted, with the rule, and journaled. Only the blockers it confirms are
   fixed: all of them go to one builder in one round, and the session reads
   the fix itself, without running the critics again. Should-fix findings
   and open questions are not fixed: they go into the PR description for
   you. A blocker still there after the round is not sent back again — a
   builder that missed it with the finding in hand would likely miss it
   again. It comes to you with where it is, what the fix changed and why it
   still fails, and you choose:
   - «Ещё раунд» — one more round, with your hint;
   - «Открыть draft PR, блокер в описании» (at a stop: «Дальше, блокер в
     описании PR») — the blocker goes into the PR description and the work
     goes on;
   - «Оставь, я сам» — you fix it yourself in the worktree and commit; the
     session reads your fix and goes on when you say you are done. No PR is
     opened until then.

   While you are away the blocker waits for your answer and the PR is not
   opened; PRs that do not depend on this one go on. A change to the plan
   asked for while a review is under way waits until the review is closed.
4. **Stops.** A step can be marked "show it and wait" in the plan — where the
   next steps are built on something you need to see: how an interface looks,
   a format, a public API. There, after the critics' review, it shows what is
   built and how to look at it in the worktree (commands first), and waits for
   your word. A remark that changes a decision is recorded in the brief with
   its date and goes to the builder. Nothing is pushed before the last step of
   a PR.
5. **Draft PR.** Pushed only after every step is read, the review is closed
   and your repository's fast [checks](#checks) pass on the code it pushes
   (a test suite CI runs on drafts is left to CI), with a title in the style
   of your merged PRs. Its description has the agent's block between
   markers: what changed; what the checks cover, and which test suites are
   left to CI; which exclusive checks ran and which did not, with their
   commands; what the builders chose on their own; what nobody verified, as
   a `Manual step` checklist; and a section "Not fixed — for you to
   decide", in the PR's language, with what the critics found and the
   session confirmed but nobody fixed, one line each:
   `🟠 should-fix · path:line — problem. Fix.`, `❓ question · …` for what the
   code leaves open, `🔴 blocker · …` for one you chose to leave to the PR.
   Its lines are as of the commit the critics read: a stop's items, and
   anything after the fix round, may have moved since. The section is written
   once and not re-checked on later pushes; an item fixed on your `ai:` is
   marked "fixed in <sha>". Your own text around the block is never touched,
   and your ticks in its checklist are kept. Moving the PR out of draft is
   yours.
6. **Follow**, from the moment the PR is opened: review comments, CI,
   conflicts, until the merge. Then the worktree and branch are removed, and
   the next PR of the plan starts. Once the last PR is merged, the task's
   working files go too; if anything looks off (uncommitted work, a watcher
   still running), it leaves them and names the command that removes them,
   `/korvin89:cleanup task-<key>`, which asks first.

## What makes it change code

After the plan, only four things:

- your `valid` as the first word of a reply in a reviewer's thread (text
  after it refines the fix: `valid, but keep the old name`);
- your `ai:` command, in a thread or as a PR comment;
- a Copilot review thread it agrees with (it argues the others in a draft
  reply and leaves them to you);
- an AI-generated finding it confirms in the code: a review thread that
  opens with `🤖 **AI generated**`, as [`code-review`](code-review.md)'s
  findings do, posted by someone with write access to the repository
  (owner, member or collaborator) — you included — that neither you nor the
  session has answered.

Someone who may change the code has already weighed an AI-generated
finding, so the session does not wait for your `valid`: it checks the
finding in the code and gives each thread one verdict. Confirmed, whatever
its severity, it is fixed; the threads it confirms at the same time go to
one builder and one push, each commit naming the thread it fixes.
Unclear, it is a question to you, and nothing changes for that thread
before your answer. Not a problem, it gets a draft reply with the
reasoning. That is the thread's one pass: one verdict, at most one fix.
The thread stays open for the reviewer to close, and what they write in it
next waits for your verdict, as in any thread. A reply of yours in it
takes it over: `valid` and `ai:` count as above, anything else leaves it
to you.

Each such change is written by a builder too; the session reads it and pushes.
Everything else — review summaries, other people's comments, other bots — is
reported to you and never acted on. Threads where a reviewer waits for your
verdict are listed in `status`. Fixes carry an `Addresses: <comment id>`
trailer, so nothing is fixed twice after a restart. When a reply to a reviewer
is needed, it goes into **your pending review** as a draft for you to submit;
nothing is published on your behalf. Only Copilot threads it fixed are
resolved; a person's thread is theirs to close.

## When it calls you

Once you approve the plan, the task goes on without you, also in the
background ([below](#leaving-it-in-the-background)), and each question it
asks holds part of the work up until you answer. So it calls you for five
reasons only:
- a question the brief does not answer: a builder's real choice, an
  AI-generated finding the code does not settle, env files to copy into a
  worktree, a conflict that needs lines merged by hand, a PR closed without
  a merge, GitHub refusing a draft, `gh` logged out;
- a stop the plan has;
- a resource an exclusive check needs is busy;
- a retry cap is spent: a blocker still there after the one fix round, 3 CI
  fixes or 2 reruns of one check, a builder that failed twice, the watcher
  failing twice;
- the PR is ready to leave draft.

A call is recorded before it is asked, so it survives a crash and shows in
`status` and the journal. It is asked once nothing else can move, all the
calls waiting in one go, and shows as "Needs input" in agent view. A critic
that fails twice is left out instead: the review goes on with the other
role, and the PR description says which one did not run. Everything else it
only tells you: the PR opened, a broken base branch, other people's
comments, threads waiting for your verdict, your review still a draft, a
paid exclusive check skipped while you were away, working files it left in
place.

## Checks

The checks a push waits for are your repository's fast static ones — lint,
typecheck, a format check — found in `AGENTS.md`, `CLAUDE.md`, the
`package.json` scripts or a Makefile, and recorded with the plan: one list
for the whole task. A test suite your CI runs on draft PRs is left to CI —
the PR stays a draft until you move it — and each builder runs the tests that
cover its own change instead. A suite CI skips on drafts and runs only once
the PR is ready, or one CI does not run at all, is a check. The session tells
which from your CI config, and asks you once when that is unclear. The same
list holds when the PR is no longer a draft: a ready PR of yours that it
follows, or fixes after you moved the PR out of draft.

Each check is an exact string, and an environment it needs is part of it, so
a pass means the same whoever ran it:

```text
PATH="$HOME/.nvm/versions/node/v24.22.1/bin:$PATH" pnpm lint
```

How they run:

- a builder runs, as it goes, the narrowest commands that cover its change —
  the tests of the files it touched, the linter on them — and at the end of
  its step, with everything committed, the whole list once, through the
  task's `checks.sh` in its worktree;
- `checks.sh` remembers a pass per tree, that is per content of the code,
  not per commit: a check that passed on the same code does not run again,
  whichever commit carries it (an empty commit, a merge that brings nothing
  new). It runs every check that is due even after one fails, so a fix sees
  all the failures at once. Their output is in
  `.git/code-review/task-<key>/checks-<unit>.log`;
- each check gets 10 minutes. One that runs longer is stopped, with every
  process it started, and counts as failed: `timed out after 600 s` in the
  log. A check that is slow rather than stuck needs a longer limit: set
  `TASK_CHECK_DEADLINE` to the seconds it may take in the environment Claude
  Code runs in, e.g. under `env` in `.claude/settings.json`;
- the session reads the result from what `checks.sh` recorded, not from the
  builder's report. A failed check goes back to the builder. When the
  builder's run does not finish within the 10 minutes a shell call may last,
  the session runs the checks itself, in the background;
- a push runs only the checks that have not passed on the code it pushes,
  and none when there is nothing to push. One that fails there goes back to
  the builder of the step whose files it concerns, and nothing is pushed;
- the PR's Testing says what the checks cover and which test suites are left
  to CI.

[Exclusive checks](#exclusive-checks) are not among them; they run as below.

## Exclusive checks

Some checks cannot run next to others and do not belong among the
[checks](#checks) a push waits for: they open your application's window,
spend money, or need a resource you may be using. Declare them in
`AGENTS.md` of the base branch, under `## Exclusive checks`:

```markdown
## Exclusive checks

Worktree setup: `make native-deps`

- `e2e`: `npm run e2e`
  - paths: `src/ui/**`, `e2e/**`
  - free: `! pgrep -x Simulator`
  - spends: the simulator; opens its window
- `billing`: `npm run test:billing-live`
  - paths: `src/billing/**`
  - money: yes
```

A top-level bullet is a check: its name, then its command. Its sub-bullets,
all optional:

| Field | Meaning |
|---|---|
| `paths` | globs of the files it covers (`*` crosses directories; a directory covers what is under it). Without it the check covers every change |
| `free` | the precondition: a command that exits non-zero while the resource is busy |
| `spends` | what a run costs, in words |
| `money` | `yes` — it spends money and never runs while you are away; `unattended` — it spends money and may run without you |

`Worktree setup:` is an optional command run once in every new worktree,
after dependencies are installed.

How they run:

- only the main session runs them, never a builder, in the PR's worktree, one
  at a time on the whole machine — also across tasks. The output is kept in
  the task's working files, and the session judges by it and the exit code;
- after a step is done, the checks that cover its files run, if their
  resource is free. If it is busy, the check waits and the steps go on;
- what has piled up runs in one batch at the next stop and before the PR,
  after the critics' review there: a fix the review asks for would make an
  earlier run stale, so the checks of a stop's step and of the last step wait
  for the batch too. You are asked to free the resources once, not after
  every step. A busy resource is never freed for you;
- a check that fails goes back to the builder of the step whose files it
  covers;
- what still has not run when the PR is opened is listed in the PR as not
  run, with its command. One whose resource is busy still waits for your
  word; one that spends money, skipped while you were away, is only listed
  — and shown in `status` and the journal — for you to run when you choose.

## CI and conflicts

- A failing check is classified from its log: a real failure gets fixed (at
  most 3 fix commits per check, then it asks); a flake is rerun (at most
  twice, then it asks); a broken base branch waits for the base to be fixed.
- Skipped checks on a draft never count as green.
- Checks that fail by design can be listed under `## Expected failing checks`
  in `AGENTS.md` of the base branch.
- Conflicts are resolved by merging the base in, only where one side is right
  for the whole file (a lockfile, a generated file); otherwise it names the
  files and asks you.
- Never: force-push, rebasing pushed work, editing CI workflows or test
  config, disabling tests, or writing to your tracker.

## Session commands

| Command | What it does |
|---|---|
| `watch` | follow review comments and CI again after `pause`. The watcher starts by itself once a PR is opened, and again when the task is resumed |
| `sync` | handle what is there now, once |
| `status` | the task at a glance: which session drives it and whether that session is alive, the watcher, steps, reviews and what is next, exclusive checks, PRs, CI, triggers, threads waiting for you, manual steps, what waits for your word — the calls [above](#when-it-calls-you) — and the journal's last lines. It works in any session, also one that does not drive the task, and takes nothing over |
| `pause` | stop following and lift the edit guard, e.g. to work in your own checkout; `watch` resumes both |
| `stop` | stop following; nothing is deleted |

[`/korvin89:cleanup task-<key>`](cleanup.md) removes an abandoned task, or
one where a PR was closed without a merge: its worktrees, and its branches
only when they are pushed. A task whose PRs all merged cleans itself up.

## The journal

Each hand-off of work is one line in the task's journal: your approval of
the plan; a step given to a builder and accepted from it; a review given to
the critics, and its fix round; a stop you released; a call to you, and
your answer; an event parked or unparked; the task activated, paused, or
moved to another session; a push, the PR, the watcher's lines, an
exclusive check. The session adds what no script sees, such as a builder
for a fix to the open PR, the moment it asked you, or a severity it changed
in the review. The file is `.git/code-review/task-<key>/journal.log` in
your repository:

```text
2026-12-08 14:02:11	9f3a1c2e	recovery/journal	architect → critics	review a1b2c3d..e4f5a6b, 2 parts
```

The fields, tab-separated: the local time; the session that acted, by the
first 8 characters of its id (`shell-<pid>` for a script run from a shell);
where — a step of the plan as `<unit>/<step>` (a unit is one PR), a unit
alone, or `-` for the whole task; who handed the work to whom — the
architect is the session that talks to you; what, with its commits or
links. `status` shows the last lines; from a shell,
`tail -f .git/code-review/task-<key>/journal.log` follows it live. It goes
with the task's working files once the task is cleaned up.

## Guard rails

While a task is active in a session, a hook of the plugin blocks, for the
session and for every sub-agent it starts:
- edits outside the task's worktrees — and, for the session itself, inside
  them too: only a builder edits code;
- a builder's shell command that does not start in its worktree
  (`cd <worktree> && …` or `git -C <worktree> …`), or that names a path in
  your checkout: a sub-agent's shell starts in your checkout, so a relative
  path, or a file a script writes, would land in your files;
- raw `git push`;
- history rewrites;
- `gh pr ready` / `merge`;
- GitHub writes outside the task's scripts — and, for sub-agents, the task's
  scripts themselves: only the session pushes and opens the PR. Besides
  handing in its report, a builder may make one call to them: the run of
  the [checks](#checks) in a task worktree,
  `bash "<scripts>/checks.sh" run '<worktree>'`, exactly in that form and
  alone in its shell call — no leading `cd`, no pipe or redirection.

`pause` lifts it. When the session moves to the background, the hook follows
it ([below](#when-the-session-moves-or-dies)). It watches the editing tools,
git/gh commands and a builder's shell commands; it does not see a file the
session itself writes by a shell redirection, nor a builder's script that
changes into your checkout by itself.

## Leaving it in the background

The skill's own grant lasts only one turn and covers the builders started in
that turn; a run that goes on without you needs its permissions in the
settings. When you approve the plan — in `design`, or here for a small task
— the session shows them for this task as a JSON block with your
repository's real paths, and names the file it goes into, the repository's
`.claude/settings.local.json` (merge it with what that file holds):
- the task scripts and the cleanup script, by the quoted path the skills
  call them by; an installed plugin's version is written as `*`, so the
  rules survive an update;
- edits, writes and `git -C` in the worktrees dir, which is also added as a
  working directory, since it lies outside the project;
- each of your repository's check commands, as an exact string;
- reading the output files of background commands, and `gh run list`.

A run left alone needs auto mode as well: start the session with
`claude --permission-mode auto`, or switch to it with Shift+Tab before you
leave. The block is written for auto mode. In the default mode its rules do
not stop every prompt: a compound check (`a && b`, a loop, a variable), the
session's own compound commands, a builder's `cd <worktree> && <check> &&
git commit …` and a heredoc with backticks still ask, whatever the rules.
With you at the terminal that is a prompt to answer; left alone, the run
stands still until you come back.

In auto mode only explicit `ask` rules still prompt, and an allow rule that
puts a wildcard after an interpreter, such as `Bash(python3 -m unittest*)`,
is ignored: that is why the checks are exact strings. A permission a builder
still asks for in the background waits until you answer it through
`claude attach <id>`, with the session's short id
([below](#when-the-session-moves-or-dies)), and the build stands still
meanwhile.

## When the session moves or dies

A session can go to the background — `/bg`, ← on an empty prompt, or by
accident — and goes on there under a new session id. The task follows it by
itself: Claude Code records the move in the old session's transcript, so
the hook knows the new session continues the old one, moves the task and
its lock there at once, and keeps guarding it: from then on it is the
session that drives the task. A builder at work goes on. The watcher
started before the move stays with the old session, so the session starts a
new one, which replaces it. You do nothing.

A session that is killed, or crashes, is **not restarted**: Claude Code
marks it stopped and leaves it, and the builder it ran stops with it; what
was committed, and the files in the worktree, stay. Bring the task back
yourself, either way:
- `claude attach <id>`, then `/korvin89:task <key>` in it;
- `/korvin89:task <key>` in a new session.

`<id>` is the session's short id, the first 8 characters of its session id:
`claude agents` lists the background sessions by it, and the journal names
the session that drove the task by it. `claude attach` does not take the
whole session id. The task continues from git and its working files: a step
that was being built gets a new builder, which picks up from the step's
commits and what the worktree holds, and when a PR is open the watcher is
started again.

While the session that drives a task is alive, `/korvin89:task <key>` in
another session does not take it over — two sessions would build and push
over each other. It shows the task's `status` and says which session drives
it; when that one runs in the background, `claude attach <id>`, with its
short id, opens it. Once that session is gone, `/korvin89:task <key>` takes
the task over.
