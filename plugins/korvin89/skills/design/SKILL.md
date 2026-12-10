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
<key>` then builds it. You write no code and change nothing in the
repository: the only files you write are `brief.md` and `plan.md` in the
task's scratch dir.

The task registry is the task skill's: run its script as
`bash "${CLAUDE_PLUGIN_ROOT}/skills/task/scripts/task.sh" …`, with arguments
that start with `#` in single quotes. Its header documents the subcommands;
read it before first use. `<key>` is the task key and `<scratch>` the task
dir `task.sh init` prints; both skills share it.

Your two files reach the scratch through `task.sh put`, as a quoted heredoc —
the Write tool asks the user about every file under `.git`:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/skills/task/scripts/task.sh" put <key> plan.md <<'TEXT'
…
TEXT
```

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
  `approved`) → say that `/korvin89:task <key>` builds it, and stop, unless
  the user wants the plan changed. Otherwise continue from what is there.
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

The same batch asks what the builders would otherwise stop on. A
`korvin89:builder` that meets a choice only the user makes (rung 5 of its
ladder) stops, and the build waits for the user, who may have left it
running in the background. So go through the steps the plan will have for
such choices the decisions leave open — a library to pick, a public name or
format, a file to delete, a rule the brief does not state — and ask them
now. Each answer becomes an entry of `## May be decided without the user`
(Step 6): the choice, the answer, its bounds, and what still goes to the
user. A builder takes an entry only for that very choice and within its
bounds; a dependency, a public API, a schema or migration, or a deletion
only under an entry that names the exact package, API, table or file.

## Step 6 — The brief and the plan

**`<scratch>/brief.md`** — put in full (`task.sh put <key> brief.md`). A
builder who has not seen this conversation works from it:

```markdown
# <key>: <title>

## Task
The task as the user gave it, and its source.

## Decisions — the user's
- <yyyy-mm-dd>: the decision, in a line or two.

## May be decided without the user
- <yyyy-mm-dd>: the choice a builder would stop on: the answer, and its
  bounds. Still the user's: what goes to them.

## Chosen without the user
- <yyyy-mm-dd>: the choice and why.

## Verified facts
- the fact — its source.
- UNVERIFIED: the assumption, and what would verify it.

## Acceptance criteria
- what must be true when the task is done.
```

Later answers are added by `task.sh decision <key> [--chosen | --ahead]`
(the text as a heredoc), which dates them under those three headings: also
the task skill's way to record an answer the user gives during the build.
Keep the headings as they are.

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
- **A step** is what one builder builds and the main session attests.
  Critics review a unit, not each step: at its stops and before its push.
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

Then the **checks**, which each builder runs at its step's end and `push.sh`
before a push: the fast static ones — lint, typecheck, a format check
(AGENTS.md, CLAUDE.md, `package.json` scripts, a Makefile). A test suite
that CI runs on draft PRs (read the repository's CI config) is left to CI,
and each builder runs the tests that cover its change; one CI runs only on
ready PRs, or not at all, is a check. If the config or the commands are
unclear, ask once. One list for the task, whether its PR is a draft or not.
Record them with `task.sh checks <key> '<cmd>'…`, each an exact string, with
any environment it needs in it (`PATH=… pnpm lint`).

## Step 7 — The plan critic and approval

1. **Critic** (not for a small task). Spawn one `korvin89:critic` whose brief
   gives the paths of `brief.md` and `plan.md` and the repository to read.
   Ask it for gaps against the task and the decisions, wrong order, risky
   scope, missing tests, steps a builder could not build from the files
   alone, and where a builder would stop on a choice only the user makes
   that the brief does not answer. Revise the files; at most 2 rounds. A
   stop it finds is a question for the user, as in Step 5; the answer goes
   in with `task.sh decision <key> --ahead`.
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
4. **Permissions.** Show the user the block `task.sh permissions <key>`
   prints, and say what goes with it, as the opening of
   `${CLAUDE_PLUGIN_ROOT}/skills/task/references/background.md` (above *When
   the session moves or is killed*) says. The build may run in the background
   with nobody there, and this is the last moment the user is surely here.
5. Tell the user that `/korvin89:task <key>` builds the plan from its first
   step. Stop here: this skill starts no build.

A plan changed after its approval is shown and approved again; then bring the
registry in line and `task.sh approve` again:
- a new step is added at the end of its unit: to put one earlier, `task.sh
  step drop` the steps not yet started that follow it and add them again in
  order;
- a step that is gone is dropped — only one nobody has started;
- a unit that is gone is dropped with `task.sh unit <key> <unit> --drop` —
  only one with no worktree, no PR and no unit after it.
