---
name: design
description: >-
  Talks one of the user's own tasks through before any code: reads the code,
  on a large task gets two independent evaluations, verifies the facts the
  work will stand on, brings the user the disputed points and open decisions,
  and ends with a brief and a plan cut into PRs and steps that the user
  approves. The task skill then builds that plan.
disable-model-invocation: true
argument-hint: "<task key | issue | \"<task text>\">"
allowed-tools: Read, Grep, Glob, Bash, Agent, AskUserQuestion, WebFetch, WebSearch
---

# Design

The user is the **author** of a task that is too big to plan in passing. You
talk it through with them and end with a plan they approve; `/korvin89:task
<key>` then builds it, in this session or any other. You write no code and
change nothing in the repository: the only files you write are in the task's
scratch dir — `brief.md`, `plan.md`, the reports of the evaluators and of the
plan critic, and lines of its journal.

The task registry is the task skill's: run its script as
`bash "${CLAUDE_PLUGIN_ROOT}/skills/task/scripts/task.sh" …`, with arguments
that start with `#` in single quotes. Its header documents the subcommands;
read it before first use. `<key>` is the task key and `<scratch>` the task
dir `task.sh init` prints; both skills share it.

Your files reach the scratch through `task.sh put`, as a quoted heredoc —
the Write tool asks the user about every file under `.git`:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/skills/task/scripts/task.sh" put <key> plan.md <<'TEXT'
…
TEXT
```

**Journal.** At every hand-off, once the task is registered, add one line
in English to `<scratch>/journal.md` with `task.sh log`, the line given the
same way (it takes no lock):

```bash
bash "${CLAUDE_PLUGIN_ROOT}/skills/task/scripts/task.sh" log <key> <<'TEXT'
design: evaluators behaviour and structure started
TEXT
```

The hand-offs: the task registered; the evaluators started, and each report
in; the facts verified; questions put to the user, and answered; the brief and
the plan put; each plan critic round, with its number of findings; the plan
shown for approval; approved; the task freed for the build. The user can
follow them with `tail -f <scratch>/journal.md`, and the task skill's
«статус» shows the latest.

Working language is Russian: everything you say to the user. `brief.md`,
`plan.md` and briefs for sub-agents are in English, with the user's own words
kept as they wrote them.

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

- **Short mode** (a medium task): steps 1, 2, 4–7.
- **Full mode** (a large task): every step.
- A task that turns out small once you have read the code: say so and stay in
  short mode, without evaluators and without the plan critic.
- Plan approval is mandatory at every size: no code exists before it.

Judge the size after step 2 and tell the user in one line which mode you are
in and why. They can ask for the evaluators at any size.

## Step 1 — The task and its key

No argument: run `task.sh list`, show the tasks in Russian, ask which to
design (or what the new task is), and stop.

Otherwise run `task.sh resolve '<input>'` and branch on `kind`:
- **`task`** — a key already tracked. Read `<scratch>/brief.md`, and
  `plan.md` when it exists. Already approved (`task.sh show <key>` has
  `approved`) → say that `/korvin89:task <key>` builds it, in this session
  or any other, and stop, unless the user wants the plan changed. Otherwise
  continue from what is there: read the evaluators' and the plan critic's
  reports already in `<scratch>` (`eval-<side>.md`, `plan-critic-r<round>.md`)
  instead of spawning them again.
- **`pr`** — not for design: an open PR is followed with `/korvin89:task`.
- **`issue`, `tracker`, `text`**:
  - When `candidates` is not empty, tell the user: work on this task may
    already exist.
  - **Read the task.**
    - An issue: `gh issue view <N> --json title,body,comments`.
    - A tracker key: through the tracker skill the session has for such keys.
      If there is none, ask the user to paste the task. Never write to the
      tracker.
    - Text: the text itself. The key is `key_prefix` plus a short English
      slug, e.g. `t-20261102-cache-ttl`.
  - Run `task.sh init <key> <kind> <ref> [--url <url>]` with the task as given
    on stdin. Step 6 rewrites that brief in full.

Exit 9 from the script means another live Claude session drives this task:
stop, and tell the user to finish it there.

## Step 2 — Read

Read the code and the documents the task touches, whole files, in the user's
checkout. Note what the task assumes about them, and where the code says
otherwise.

## Step 3 — Two evaluators (full mode, or when the user asks)

Spawn two `korvin89:critic` agents in parallel. They are read-only, they have
not seen this conversation, and each looks from a different side — for
example:
- **behaviour**: what the people and systems that use this get, what changes
  for them, what breaks;
- **structure**: how it sits in the code, what it couples, what form would be
  simpler.

Pick the two sides that fit the task. Give each the material as paths —
`brief.md`, the files and documents — and not your conclusions: an evaluator
handed your view returns it. Ask each, in this order:
1. its own assessment of the area as it stands and of what the task needs;
2. then the user's intentions, tested for strength: what holds, what form
   would be better, what it breaks.

Put each report into the scratch as it came back, with `task.sh put <key>
eval-<side>.md` — `<side>` the side's name in one lower-case word, such as
`behaviour` or `structure` — so that a later session reads it instead of
asking again. An evaluator only reads: the report is yours to put.

Their reports are testimony. Check a claim that the plan will stand on
against the code before you repeat it.

## Step 4 — Facts

List the facts the work will stand on: versions, APIs, protocols, limits,
what a tool really does. Verify each against the source code or the
documentation — not from memory — and write it down with its source: a
`path:line`, or a URL and the date you read it. A small experiment is a
source too; say what you ran. What you could not verify is recorded as
unverified, in those words.

## Step 5 — Bring it to the user

One summary in Russian:
- what comes out of this: the shape of the solution in a few lines;
- where the evaluators disagree with the user, and with each other — each
  point with your advice;
- what was found beyond the user's list;
- the facts that changed the picture, and what stays unverified.

Then the open decisions, as questions with the default you would take
(`AskUserQuestion`, in one batch). Ask only what is the user's to decide: new
dependencies, public API, schemas or migrations, deletions, scope, anything
that is expensive to redo. The rest you choose, and record as chosen without
them. Repeat this step when the answers open new questions.

## Step 6 — The brief and the plan

**`<scratch>/brief.md`** — put in full (`task.sh put <key> brief.md`). A
builder who has not seen this conversation works from it:

```markdown
# <key>: <title>

## Task
The task as the user gave it, and its source.

## Decisions — the user's
- <yyyy-mm-dd>: the decision, in a line or two.

## Chosen without the user
- <yyyy-mm-dd>: the choice and why.

## Verified facts
- the fact — its source.
- UNVERIFIED: the assumption, and what would verify it.

## Acceptance criteria
- what must be true when the task is done.
```

Later answers are added by `task.sh decision <key> [--chosen]` (the text as a
heredoc), which dates them under those two headings: also the task skill's way to record an
answer the user gives during the build. Keep the headings as they are.

**`<scratch>/plan.md`** — the format is fixed; the builders and the critics
read it:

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

How to cut it:
- **A unit** is one PR and one worktree. No stacked PRs: a dependent unit
  (`after`) starts from the base once its parent has merged. Split into units
  only what ships independently, or what would be too large to review as one
  PR.
- **A step** is what one builder builds and what gets its own review round.
  Steps of a unit are built in order in its worktree. Parts that depend on
  each other are steps of one unit — they do not wait for a merge on GitHub.
- **A stop** («Stop after: yes») goes where the next steps are built on
  something the user has to see with their own eyes — how an interface looks,
  a format, a public API — and redoing it later is expensive. Few of them:
  each one waits for the user.
- **Exclusive checks** — the repository may declare them under
  `## Exclusive checks` in AGENTS.md (the header of
  `${CLAUDE_PLUGIN_ROOT}/skills/task/scripts/excl.sh` has the format). Name
  under «Verified by» the ones a step's files call for.

Then the **checks**: find the lint and test commands (AGENTS.md, CLAUDE.md,
`package.json` scripts, a Makefile). If they are unclear, ask once. Record
them with `task.sh checks <key> '<cmd>'…`.

## Step 7 — The plan critic and approval

1. **Critic** (not for a small task). Spawn one `korvin89:critic` whose brief
   gives the paths of `brief.md` and `plan.md` and the repository to read.
   Ask it for gaps against the task and the decisions, wrong order, risky
   scope, missing tests, and steps a builder could not build from the files
   alone. Put its report as it came back, `task.sh put <key>
   plan-critic-r<round>.md` (`<round>` 1 or 2). Revise the files; at most 2
   rounds.
2. **Approval.** Show in Russian the plan, its size, and the stops — which
   steps the build will wait at, and what the user will be shown there. Ask
   with `AskUserQuestion`: «Утвердить план?» — `Утвердить` / `Поправить` (with
   free text). On `Поправить`, revise and ask again.
3. **Registry**, once the user has approved — from `plan.md` as approved:
   - `task.sh size <key> <size>`;
   - `task.sh unit <key> <unit> [--after <unit>]` for each unit;
   - `task.sh step add <key> <unit> <step> [--stop]` for each of its steps,
     in build order;
   - `task.sh approve <key>`.
4. **Free the task**: `task.sh unlock <key>`. Until then this session holds
   the task's lock, and any other session's task scripts get exit 9; after
   it, the build may run anywhere.
5. Tell the user that `/korvin89:task <key>` builds the plan from its first
   step, in this session or in any other. Stop here: this skill starts no
   build.

A plan changed after its approval: first run `task.sh unlock <key>`. Exit 9
means a build holds the task in another live session — put nothing, not even
`plan.md`: the plan is changed there (the task skill does it at a stop), or
here once that session is closed. Otherwise put the changed plan, show it and
have it approved again; then bring the registry in line, `task.sh approve`
again and `task.sh unlock <key>` again. The registry changes:
- a new step is added at the end of its unit: to put one earlier, `task.sh
  step drop` the steps not yet started that follow it and add them again in
  order;
- a step that is gone is dropped — only one nobody has started;
- a unit that is gone is dropped with `task.sh unit <key> <unit> --drop` —
  only one with no worktree, no PR and no unit after it.
