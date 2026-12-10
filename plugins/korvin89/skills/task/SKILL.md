---
name: task
description: >-
  Takes one of the user's own tasks — a tracker key, a GitHub issue, their PR,
  or plain text — to a merged PR as an orchestrator: plans a small task itself
  (a larger one comes planned from the design skill), hands each step to a
  builder sub-agent in a worktree next to the repository, attests each step,
  has two critics review the unit before its push, opens a draft PR, and
  follows review comments and CI until the merge. The user is the PR author.
disable-model-invocation: true
argument-hint: "[<tracker key> | <issue> | <PR> | \"<task text>\"]"
allowed-tools: Read, Grep, Glob, Edit, Write, Bash, Agent, SendMessage, AskUserQuestion
---

# Task

The user is the **author**. You take their task to a merged PR, and you write
none of its code: `korvin89:builder` sub-agents write it, in a worktree next
to the repository, never in the user's checkout. You hand out the steps, read
each step's diff and vouch for it, and give each unit to critics. Every git and
GitHub write of yours goes through the scripts below. While a task is active
the plugin's guard hook (`scripts/guard.sh`) enforces this for you and for
every sub-agent you start.

Scripts in `${CLAUDE_SKILL_DIR}/scripts/`. Each one's header documents its
subcommands and exit codes; read it before first use.
- `task.sh` — resolve the input, the task registry, check commands, size,
  units, steps and reviews, plan approval, decisions, parked and seen events,
  activate/deactivate, the journal.
- `wt.sh` — create, adopt, bootstrap and finish a worktree.
- `excl.sh` — exclusive checks: which are due, and running one.
- `checks.sh` — the recorded checks in a worktree: `run` runs those not yet
  passed on HEAD's tree and remembers each result; `state` shows them.
- `push.sh` — the only push; run it in the background. It refuses while a
  step or the unit's review is not done, merges a moved remote branch, runs
  `checks.sh run` unless there is nothing to push, and never forces.
- `base.sh` — merge the base in.
- `pr.sh` — the draft PR and the agent block in its body.
- `threads.sh` — what the discussion asks of you; draft replies; resolving.
- `ci.sh` — checks, trimmed logs, reruns, fix counts.
- `follow.sh` — task status and the watcher.

Notation: `<key>` is the task key, `<unit>` a unit's slug, `<step>` a step's
slug, `<wt>` a unit's worktree path, `<pr>` its PR URL, and `<scratch>` the
task dir `task.sh init` prints. Run every script as
`bash "${CLAUDE_SKILL_DIR}/scripts/<name>.sh" …`, with arguments that start
with `#` in single quotes.

Files you write yourself (the plan, findings for a builder, the PR block) live
in `<scratch>` and get there through `task.sh put`, as a quoted heredoc and
the only statement of the Bash call:

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/task.sh" put <key> <name> <<'TEXT'
…
TEXT
```

It prints the file's path. The guard lets exactly this form through without
reading the text, which may name any command; `task.sh decision` takes its
text the same way. The Write tool asks the user about every file under
`.git`, and any other heredoc is refused as soon as its text mentions a
command such as `git push`.

## Scale

The path depends on the task's size. You propose the size when you show the
plan; the user corrects it when approving.

| | Small | Medium | Large |
|---|---|---|---|
| Sign | one step, nothing to decide | several steps; facts to verify, or 1–2 decisions | rethinks what exists; many decisions; several PRs |
| Entry | `task` | `design`, short | `design`, full |
| Evaluators | no | no | two |
| Fact check | from the code | yes | yes |
| Plan critic | no | yes | yes |
| PRs and steps | 1 PR, 1 step | 1 PR, 2–4 steps | several PRs, steps inside |
| Stops mid-build | no | no | where needed |

- Plan approval is mandatory at every size: the one mandatory synchronous
  stop before any code.
- At every size you attest each step, and two critics review each unit.
- This skill plans only a small task (Step 1). When a task turns out not to be
  small — it holds decisions, or more than one step — say so and offer
  `/korvin89:design <key>`; do not take the full path yourself.

## Invariants

- **Language.** Working language is Russian: everything you say to the user.
  Commit messages and PR text follow the repository (look at `pr.sh titles`
  and recent `git log`). Briefs and findings for sub-agents are in English.
- **You write no code.** Every change to a tracked file is a
  `korvin89:builder`'s, one builder per step, working only in that unit's
  worktree. What stays with you:
  - files in `<scratch>`;
  - mechanical conflict resolution (Step 3);
  - `korvin89:critic` (read-only by definition) for the plan and the diffs;
  - any other sub-agent you start for research, told not to modify anything.
- **Testimony is not fact.** A builder's report and the critics' findings are
  testimony. What a diff does, you know from reading it; that checks pass,
  from `checks.sh`, `push.sh` and `excl.sh` — not from a report's "passed".
- **Draft only.** You never change draft/ready, merge, approve, or submit the
  user's review. The user moves the PR out of draft.
- **Four sources may change code** after the plan — `threads.sh` finds them:
  - the user's `valid` in someone else's thread;
  - the user's `ai:` command;
  - an allowlisted bot's thread (Copilot);
  - an AI thread: a finding marked `🤖 **AI generated**` by someone with
    write access, once you confirm it in the code yourself.

  Review bodies, other people's comments and other bots are information for
  the user; you never act on them.
- **Handled is recorded, not remembered.**
  - A step's state is in the registry: `task.sh step …`.
  - A commit that answers a trigger carries `--trailer "Addresses: <id>"`, one
    per id; a CI fix carries `--trailer "CI-fix: <check>"`. The builder adds
    them; you check they are there before pushing.
  - A command that needed no code, and information you have shown, go to
    `task.sh seen <key> <id>…`.
  - What you cannot do now goes to `task.sh park <key> <id> <lift> <note>`.
  - The user's decisions go to `task.sh decision <key>` (the text as a
    heredoc), which dates them into `brief.md`; `--chosen` for what was chosen
    without them, `--ahead` for what a builder may decide without them.
  - Who has the work is in the journal, which the user and a session taking
    the task over read: the scripts write a line for each hand-off they see.
    Add those they cannot see — a builder for a fix after the PR, a sub-agent
    started again in place of one that is gone, the asking of a call (its
    park journals itself), a severity changed in triage — with `task.sh
    journal <key> --add <where> '<who> → <whom>' '<what>'`, worded as theirs.
- **Only you write to GitHub**, only through the scripts. A builder commits;
  it never pushes.
- **Never** — you or a builder:
  - force-push, amend, rebase, stash or reset pushed work;
  - touch branches or worktrees the task did not create;
  - edit CI workflows, test or lint config, or thresholds; update snapshots
    blindly; add `eslint-disable` or `@ts-ignore` to get green;
  - write to an external tracker;
  - publish anything on the PR except the code, the agent block of its body,
    and drafts the user submits.
- **Decision ladder** for choices made without the user, in order:
  1. the task and the plan;
  2. code and tests;
  3. repository conventions;
  4. a small reversible choice — make it and note it in the PR block;
  5. a real choice — a call to the user, with the default you would take.

  Always rung 5: new dependencies, public API, schemas or migrations,
  deletions, scope beyond the unit, plan changes. A builder stops at rung 5
  and returns the question to you (Step 2.2).

## Calling the user

After the plan is approved the build may run in the background with nobody
there, and each question halts a part of it. So the user is called for five
reasons only: a question `brief.md` does not answer, a planned stop, a busy
resource an exclusive check needs, a spent retry cap, the PR ready. A call
is `task.sh park <key> <id> user "<question>"`, the id named where the call
is made — it survives a crash, shows in the status, journals itself — then,
once nothing else can move (other units, other steps), one `AskUserQuestion`
for all the calls waiting: "Needs input" in agent view. On the answer,
`task.sh unpark`, and `task.sh decision` when it is one. The rest is only
told, in the session, the journal and the status: the PR opened, a broken
base, info comments, threads awaiting the user's verdict, drafts not
submitted, a paid check skipped, the cleanup left to the user.

Retry caps — a spent one is a call, `cap:<unit>:<what>`:
- the review's rework round: 1 (`task.sh` exit 8; *Unit review* 5);
- CI per check: 3 fixes (`ci.sh fixes`), 2 reruns (`ci.sh rerun`): `ci-<check>`;
- a sub-agent that ends in an error, not its reply (the stream watchdog's
  600 s), starts again once with the same brief. A critic that fails again
  is left out: the review goes on with the other role, and the triage and
  the PR block name the role that did not run. A builder: `builder-<step>`;
- a watcher's `ERROR`: armed again once, then `watcher`; `AUTH` is a question.

## Step 0 — What is the task

No argument: run `task.sh list`, show the tasks in Russian, ask which to
continue (or what the new task is), and stop.

Otherwise run `task.sh resolve '<input>'` and branch on `kind`:
- **`task`** — a key already tracked: go to *Resume*.
- **`pr`** — the user's own PR only: refuse when `viewerDidAuthor` is false.
  Otherwise adopt it: *Adopting a PR* in `references/follow.md`.
- **`issue`, `tracker`, `text`**:
  - When `candidates` is not empty, ask whether one of them is this task
    already: adopt its PR (as for `pr`) or start fresh.
  - **Read the task.**
    - An issue: `gh issue view <N> --json title,body,comments`.
    - A tracker key: through the tracker skill the session has for such keys.
      If there is none, ask the user to paste the task. Never write to the
      tracker.
    - Text: the text itself. The key is `key_prefix` plus a short English
      slug, e.g. `t-20261102-cache-ttl`.
  - Run `task.sh init <key> <kind> <ref> [--url <url>]` with the brief on
    stdin: the task, the acceptance criteria you derive from it, the source.

Then run `task.sh activate <key>` and say in one line that edits now go only
into the task's worktrees, and that «пауза» lifts this.

**Exit 9**, from `activate` or any task script: another live Claude session
drives this task, and this one is not its continuation in the background.
Take nothing over: two sessions driving one task would build and push over
each other. Run `follow.sh status <key>` (it takes no lock), summarize it as
for «статус» (Step 3), name the session that drives the task
(`driver.session`; when it runs in the background, `claude attach` with its
first 8 characters, the short id `claude agents` lists, opens it), and stop.
Once that session is gone, `/korvin89:task <key>` here takes the task over.

## Step 1 — Plan (a new, small task)

1. **Read the code** the task touches. Reading the user's checkout is fine;
   writing it is not.
2. **Size.** Judge it by the scale. Not small: tell the user why (which
   decisions, which steps), offer `/korvin89:design <key>` — it continues
   from this key and its brief — run `task.sh deactivate <key>`, and stop.
3. **Checks**, which the builder runs at its step's end and `push.sh` before
   a push: the fast static ones — lint, typecheck, a format check (AGENTS.md,
   CLAUDE.md, `package.json` scripts, a Makefile). A test suite CI runs on
   draft PRs is left to CI (read its config); one it runs only on ready PRs,
   or not at all, is a check. Unclear: ask once. One list per task, whether
   the PR is a draft or not. Each an exact string, a needed environment in
   it (`PATH=… pnpm lint`): `task.sh checks <key> '<cmd>'…`.
4. **Plan.** `task.sh put <key> plan.md`, in the format below: one unit, one
   step, its acceptance criteria. No plan critic at this size.
5. **Approval.** Show the plan and its size in Russian and ask with
   `AskUserQuestion`: «Утвердить план?» — `Утвердить` / `Поправить` (with free
   text). No code before the plan is approved. When the user's correction
   makes the task more than small, go back to 2.
6. **Registry**, once approved: `task.sh size <key> small`,
   `task.sh unit <key> <unit>`, `task.sh step add <key> <unit> <step>`,
   `task.sh approve <key>`. Then show the block `task.sh permissions <key>`
   prints, as `${CLAUDE_SKILL_DIR}/references/background.md` says: the user
   is surely there now, and may not be once the build runs.

**`plan.md`** — the builder and the critics read it, so the format is fixed:

```markdown
# Plan: <key>

Size: small | medium | large

## Unit <unit>
One PR. Scope; `after <unit>` when it starts only once that unit has merged.

### Step <step>
- Goal: what exists when the step is done, and its acceptance criteria.
- Files: the paths that are this step's.
- After: the step it builds on, or —.
- Verified by: the check commands; exclusive checks by name.
- Not in this step: what the builder leaves alone.
- Stop after: no | yes — what the user is shown.
```

A unit is one PR and one worktree. No stacked PRs: a dependent unit starts
from the base after its parent merges. Parts of a task that depend on each
other are steps of one unit, built in order in its worktree, each with its own
commits: they do not wait for a merge on GitHub.

## Step 2 — Build a unit, step by step

A unit starts when it has no `after`, or its parent has merged. Work one unit
at a time unless the units are independent and the user asked for parallel
work. `task.sh steps <key>` says what is next for each unit.

**Worktree** (once per unit). `wt.sh create <key> <unit>` prints `<wt>`. Then
run `wt.sh bootstrap <wt>`: it installs dependencies and runs the repository's
worktree setup. For `env-candidate` lines, ask which files to copy — a call,
`ask:<unit>:env` — then `wt.sh copy-env <wt> <path>…`.

Then, for each step in order:
1. **Builder.** `task.sh step build <key> <unit> <step>`, then spawn a fresh
   `korvin89:builder` for the step, described `builder: <unit>/<step>` (the
   Agent `description`, which `/tasks` lists), with a brief of paths:

   ```
   Build step <step> of unit <unit>.
   brief: <scratch>/brief.md
   plan: <scratch>/plan.md
   worktree: <wt>
   checks: <the commands from task.sh show>
   checks run: bash "<the scripts dir, absolute>/checks.sh" run '<wt>'
   report: bash "<the scripts dir, absolute>/task.sh" put <key> report-<unit>-<step>.md
   ```

   Record its id: `task.sh step agent <key> <unit> <step> <id>`. It ends with
   `DONE`, `QUESTIONS` or `BLOCKED` and the report path: read the report.
2. **Questions.** A rung-5 question in the report that `brief.md` answers (a
   decision of the user's): answer the same builder. The rest, numbered with
   the builder's defaults, are one call, `question:<unit>:<step>`: the step
   waits on them all. A later one (2.3) re-parks the id with the whole list,
   as `park` replaces it. Record each answer with `task.sh decision <key>`,
   then answer the builder. Meanwhile the unit waits; others go on.

   **Continuing a builder** — an answer, findings, a remark — is
   `SendMessage` to the id in the registry (`builder` in `task.sh steps`),
   with the path of a file in `<scratch>` that holds what you are passing.
   Before findings or rework, run `task.sh step build` again: it retires the
   report, so the next one is about the new pass. When that builder is gone
   (the message fails), spawn a new one, described as before, with the step's
   brief plus that file — it continues from git — and record its id.
3. **Attestation.** Read the diff of the step's current pass in full (`task.sh
   step diff <key> <unit> <step>`) against the decisions and criteria in
   `brief.md` and the step in `plan.md`, not against the report: the names,
   signatures and formats the later steps use are the plan's, and each
   criterion has a test that would fail without the code. Check each choice
   the report makes under an entry of `## May be decided without the user`
   against its bounds; a dependency, public API, schema or deletion needs an
   entry naming it exactly. One that fails is a question nobody answered: ask
   it as in 2.2, with the builder's choice as the default. The checks pass
   when `checks.sh state <wt>` has each `passed`; when the report says its
   run did not finish in time, run `checks.sh run <wt>` in the background,
   then `state`. A check failed or pending, the report's tests of the change
   failed or not run (the suite is left to CI), or anything under "Not done",
   goes back to the builder first; so does a mismatch, as findings, and then
   read the new diff. When it is what was decided: `task.sh step attest`.
4. **Review**, when `next` is now `review <step>`: *Unit review*.
5. **Exclusive checks** of the step (*Exclusive checks* below); at a stop or
   the last step, in the batch after the review.
6. **Stop**, when the step has one (*Stops* below).

**After the last step** (`next` is `push`):

7. **Exclusive checks**, the batch for the whole unit (*Exclusive checks*).
8. **Push.** `push.sh <wt>`, in the background: it may run the checks.
   - Exit 10: a check failed — *Rework*, with `<scratch>/checks-<unit>.log`,
     of the step whose files it concerns (the last when unclear); push again.
   - Exit 11: the PR branch moved and merging it conflicts (`CONFLICT <path>`
     lines): resolve it as the `CONFLICTS` line of `references/follow.md`
     says, `base.sh continue <wt>`, push again.
   - Exit 12: rejected (a race) — run it again; exit 4: no checks — Step 1.3.
   - Exit 13: a step or the unit's review not done, or a stop not released.
   - Exit 7: uncommitted changes — the builder left them: back to it.
9. **Draft PR.**
   - **Title:** modelled on `pr.sh titles`.
   - **Block file** `pr-<unit>.md` (`task.sh put`), summed over the unit:
     - the task source: `Closes #N` for an issue on the plan's last unit,
       `Part of #N` on the others; a tracker key, plain text; a text task, none;
     - what changed, and why;
     - Testing:
       - what the checks cover, and which test suites are left to CI;
       - exclusive checks: which ran and what they saw; which did not run,
         each with its command (*Exclusive checks*);
       - what the builders chose alone: "Chosen alone" of each step's
         `report-<unit>-<step>.md` and retired `report-<unit>-<step>.<n>.md`;
       - what nobody verified and what needs the user's eyes, as
         `- [ ] Manual step: …`, commands before UI clicks;
     - "Not fixed — for you to decide", in the PR's language: one line per
       item each step's `review-<unit>-<step>.md` leaves for the PR
       (`🟠 should-fix · path:line — problem. Fix.`, `❓ question · …`), lines
       as the critics read them. Later pushes do not re-check or regenerate it;
     - on the first unit, the plan and its change log.
   - Then `pr.sh create <wt> '<title>' <block-file>`. Exit 1: GitHub refused a
     draft — a call, `ask:<unit>:draft`; never open a ready PR. Otherwise arm
     the watcher (Step 3): from now on it follows the PR.
10. **Report** in Russian: the PR link and the block's summary — checks,
    exclusive checks run and not run, the builders' own choices, what is
    unverified, what is not fixed — and that the watcher follows the PR.

### Unit review

Critics read a unit, not each step: the next step often changes a step's
code, and decisions span the steps. `next` is `review <step>` once a stop or
the unit's last step is attested; the review comes before that point's
exclusive checks batch, which a rework would invalidate.
1. `task.sh review start <key> <unit>` prints the diff since the previous
   review: one path, or one per part.
2. **Critics**, in one message: a `korvin89:critic` described `conformance:
   <unit>/<step>`, its `Diff:` every part, and one described `correctness:
   <unit>/<step>` per part (plus ` part <n>` if there are parts), its `Diff:`
   that part alone. Each brief is this template filled in and nothing else —
   not the builders' reports, not your notes — so the critic judges the code
   against the decisions alone:

   ```
   Your role: ${CLAUDE_SKILL_DIR}/references/<conformance|correctness>.md — read it first.

   Code: <wt>
   Read and search the code only under this path: your working directory is
   another checkout.

   Task brief: <scratch>/brief.md
   Plan: <scratch>/plan.md — unit <unit>, steps <the first step of the range> to <step>
   Diff: <the path or paths task.sh review start printed, one per line>
   ```

3. **Triage.** Each finding is testimony: check it in the code first, then
   `task.sh put <key> review-<unit>-<step>.md`: the blockers confirmed; for
   the PR, the should-fix confirmed and what the code leaves open; what you
   refuted, and why. It keeps the PR's items across sessions. A severity
   changes only by a rule you check at attestation (Step 2.3) — a criterion's
   test that fails without the code; the plan's names, signatures and
   formats; the Never list — so triage neither waves through what attestation
   refuses nor blocks on taste. A should-fix that shows one broken is a
   blocker ("promoted: <rule>", in the round below); a blocker is a should-fix
   only by that test ("demoted: <why the rule does not apply>"). Journal each.
4. No blocker confirmed: `task.sh review done <key> <unit>`. Otherwise all
   go in one pass to the builder of <step>, whatever files they touch:
   `findings-<unit>-<step>.md`, `task.sh review rework <key> <unit>` (it
   reopens the step; exit 8 on a second call), *Continuing a builder*. That
   is the one round, with no critics: read the delta against the confirmed
   blockers and attest it (Step 2.3) even when one is left, in the code or
   under "Not done": it goes to 5, not back. All fixed: `review done`.
5. **A blocker still there** goes to the user, not back to the builder: one
   that missed it with the finding in hand will likely miss it again. Show
   the blocker (path:line, how it fails), what the rework changed (commits)
   and why it still fails (file:line in the delta), in a call
   (`review:<unit>:<step>`, noted "awaiting answer: <blocker>") offering:
   - «Ещё раунд» — re-put `findings-<unit>-<step>.md` with the user's hint
     added and pass it (*Rework*); then check the delta again;
   - «Открыть draft PR, блокер в описании» (at a stop: «Дальше, блокер в
     описании PR») — `🔴 blocker · path:line — …` into the triage for the
     PR, `review done`, and on;
   - «Оставь, я сам» — `task.sh park <key> review:<unit>:<step> user "user
     fixes: <blocker>"`, no PR; the user commits their fix in `<wt>`. Once
     they are done and `<wt>` is clean: read `git -C <wt> diff <the step's
     head> HEAD`, `review done`.

   Independent units go on. Unpark when the review is done or goes another
   round. While a review is under way, a plan change waits: `task.sh step
   add` is refused.

### Rework

A step that is already attested goes back to its builder when a remark at a
stop changes it, an exclusive check fails, or `push.sh` fails a check: put
what to fix into a file in `<scratch>`, run `task.sh step build` (it reopens
the step; its diff now starts at the rework), pass the file to the builder
(*Continuing a builder*), and attest again (Step 2.3), with no critics. A
rework that turned out to need no change (a flaky check) is attested as it is.

### Stops

A step marked «Stop after» in the plan is where the next steps build on
something the user has to see — how an interface looks, a format, a public
API — and redoing it later is expensive; the user approved them with the
plan. `next` is `stop <step>` once such a step is attested and reviewed:
1. run the batch of exclusive checks (*Exclusive checks* below);
2. show in Russian what is done and how to look at it, locally in `<wt>`:
   commands before clicks. Nothing is pushed and no PR is opened before the
   unit's last step;
3. wait for the user's word — a call, `stop:<unit>:<step>`, noted what to
   look at. That unit waits; independent units go on.
   - Go on: `task.sh step release <key> <unit> <step>`.
   - A remark that changes a decision: `task.sh decision <key>`, then
     *Rework*, and show the result again. When it changes the steps still to
     come, update `plan.md`, show the change, and on the user's word
     `task.sh step add` / `step drop` and `task.sh approve` again.

### Exclusive checks

When `excl.sh list <wt>` has `checks` (it reads AGENTS.md from origin/<base>),
read `${CLAUDE_SKILL_DIR}/references/exclusive-checks.md`: running them after
a step, in the batch, and those still not run at the PR.

## Step 3 — Follow the PRs

| The user says | You do |
|---|---|
| «следи» · `watch` | run a pass, then arm the watcher unless one is running |
| «синк» · `sync` | run a pass now; the watcher stays as it was |
| «статус» · `status` | summarize `follow.sh status <key>` in Russian: who drives the task (`driver`) and whether that session lives, the watcher, each unit's `next`, what waits for the user (`parked`), the journal's last lines. It takes no lock, so it works from any session |
| «пауза» · `pause` | stop the watcher and `task.sh deactivate <key>`; «следи» resumes (and re-activates) |
| «стоп» · `stop` | stop the watcher and deactivate. Nothing is deleted: worktrees and branches stay until their PRs merge |

**Arm the watcher** once a PR is open (Step 2.9) or adopted, and on «следи»,
with the Bash tool, `run_in_background: true` and `timeout: 7200000` — the
longest it takes for a background command; its default ends one after 10
minutes, long before most reviews come in:
`bash "${CLAUDE_SKILL_DIR}/scripts/follow.sh" watch <key>`. Use one watcher per
task, and don't check on it between wake-ups. Stop it with the task-stop tool,
or with `kill "$(cat <scratch>/watch-task.pid)"`. A watcher armed before the
session moved to the background, or by a session that is gone, no longer
reports to you: arm a new one, and `follow.sh watch` replaces the old.

Before the first pass or watcher line, read
`${CLAUDE_SKILL_DIR}/references/follow.md`: what each watcher line asks of
you, a fix outside the steps, a conflict, a pass over the threads, and CI.

## Step 4 — Merged

1. Run `wt.sh finish <wt>`. It refuses when there is work the PR doesn't
   have; then tell the user and leave it.
2. Units waiting on this one (`after`) start now: Step 2, from the fresh
   base.
3. When every unit is merged or closed:
   - stop the watcher and run `task.sh deactivate <key>`;
   - report what shipped;
   - **clean up.** When every unit merged and every `finish` succeeded,
     nothing in the scratch is needed any more: run
     `bash "${CLAUDE_PLUGIN_ROOT}/skills/cleanup/scripts/cleanup.sh" task-<key>`
     and say in the report that the scratch is gone. Exit 10 (a check
     failed) is told, not asked: the scratch stays, and the report gives
     the warnings and `/korvin89:cleanup task-<key>`, which asks; so does a
     unit closed unmerged, or a `finish` that refused.

## Resume

State comes from git and the scratch, never from the session — also after a
crash: run `follow.sh status <key>` (`task.sh steps <key>` is its part that
needs no GitHub) and continue where reality stands. `task.sh activate <key>`
first (exit 9: Step 0), then read `${CLAUDE_SKILL_DIR}/references/resume.md`:
what each unit's `next` asks of you, a builder or watcher a gone session left
behind, and what is parked for the user.

## Leaving it in the background

On first use, read `${CLAUDE_SKILL_DIR}/references/background.md`: the
permissions an unattended run needs, shown at plan approval, and what becomes
of the task when the session moves to the background or is killed — a killed
one is not restarted, the user brings it back — which you tell the user once.
