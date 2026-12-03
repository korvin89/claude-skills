# korvin89:task

[All skills](../README.md)

The author-side companion to [`code-review`](code-review.md): you are the
**author** of the PR. It takes one of your tasks to a merged PR as an
orchestrator: the session that talks to you writes no code. It hands each step
of the plan to a builder sub-agent, gives the builder's diff to two critics,
reads the result itself, opens a **draft** PR, and follows review comments and
CI until the merge. You decide what changes: it only acts on your word.
User-invoked only:

```text
/korvin89:task ABC-123              # a tracker task, read through the tracker skill your session has
/korvin89:task 56                   # a GitHub issue (or a PR number: then it follows that PR of yours)
/korvin89:task "cache the user list for 5 minutes"
/korvin89:task t-20261203-export    # a task planned with /korvin89:design: build it
/korvin89:task                      # the tasks in flight; pick one to continue
```

Requires `gh` and `jq` 1.6+.

Running it again with the same task continues where things stand: state comes
from git, GitHub and the task's working files, not from the session.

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
waits before any code — and every step gets a builder, two critics of its
diff, and the session's own reading of that diff.

`task` plans only a small task. When yours turns out bigger — it holds
decisions, or more than one step — it says so and offers
`/korvin89:design <key>`; it does not take the long road on its own.

## Three walk-throughs

**Small** — "cache the user list for 5 minutes".

| You | Without you | It waits for you |
|---|---|---|
| `/korvin89:task "cache the user list for 5 minutes"` | reads the code, writes a one-step plan | «Утвердить план?» |
| approve | a builder writes the code in a worktree; two critics review the diff; the builder fixes what both found; the session reads the diff; lint and tests run; a draft PR is opened | — |
| read the report and the PR; `watch` | review comments, CI | your `valid` / `ai:`, moving the PR out of draft |

**Medium** — an export with a new file format: three steps, one decision.

| You | Without you | It waits for you |
|---|---|---|
| `/korvin89:design "export reports as CSV"` | reads the code, verifies the facts (the library's API, the size limits) against sources | the summary and one question, with a default |
| answer | writes the brief and a plan of one PR in three steps; a critic checks the plan | «Утвердить план?» |
| approve, then `/korvin89:task <key>` | each step in turn: builder → two critics → the session reads the diff. Then lint and tests, the draft PR | a builder's question that the brief does not answer (asked in one batch) |
| `watch` | review comments, CI | as above |

**Large** — replacing the settings storage: several PRs, many decisions.

| You | Without you | It waits for you |
|---|---|---|
| `/korvin89:design ABC-123` | reads the code; two independent evaluators assess the area and test your intentions; facts are verified | the summary: where the evaluators disagree with you and with each other, with advice on each point; the open decisions |
| decide | brief; a plan of several PRs with steps and stops; the plan critic | «Утвердить план?» — with the size and the stops |
| approve, then `/korvin89:task <key>` | the first PR, step by step | at a **stop**: what is built and how to look at it; your word to go on |
| "go on", or a remark | the remark is recorded with its date and goes to the builder; the remaining steps; exclusive checks; the draft PR | freeing a resource an exclusive check needs (asked once) |
| `watch`; move the PR out of draft; merge | after the merge the next PR of the plan starts from the fresh base | each PR's review, as above |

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
   - a **builder** sub-agent writes the code and commits it. It works from
     the brief and the plan, not from your conversation. A real choice — a new
     dependency, public API, a schema, a deletion — it does not make: it
     returns the question with the default it would take. Questions the brief
     already answers are answered at once; the rest come to you in one batch;
   - **two independent critics** review the step's diff with the
     `code-review` rubric; what both found goes back to the same builder, at
     most twice;
   - the **session reads the diff in full** against your decisions and the
     acceptance criteria — not against the builder's report — and only then
     marks the step done.
3. **Stops.** A step can be marked "show it and wait" in the plan — where the
   next steps are built on something you need to see: how an interface looks,
   a format, a public API. There it shows what is built and how to look at it
   in the worktree (commands first), and waits for your word. A remark that
   changes a decision is recorded in the brief with its date and goes to the
   builder. Nothing is pushed before the last step of a PR.
4. **Draft PR.** Pushed only after every step is read and your repository's
   lint and tests pass, with a title in the style of your merged PRs. Its
   description has the agent's block between markers: what changed; what the
   checks cover; which exclusive checks ran and which did not, with their
   commands; what the builders chose on their own; what nobody verified, as a
   `Manual step` checklist. Your own text around the block is never touched,
   and your ticks in its checklist are kept. Moving the PR out of draft is
   yours.
5. **Follow** (after `watch`): review comments, CI, conflicts, until the merge.
   Then the worktree and branch are removed, and the next PR of the plan
   starts. Once the last PR is merged, the task's working files go too;
   if anything looks off (uncommitted work, a watcher still running) it asks
   first.

## What makes it change code

After the plan, only three things:

- your `valid` as the first word of a reply in a reviewer's thread (text
  after it refines the fix: `valid, but keep the old name`);
- your `ai:` command, in a thread or as a PR comment;
- a Copilot review thread it agrees with (it argues the others in a draft
  reply and leaves them to you).

Each such change is written by a builder too; the session reads it and pushes.
Everything else — review summaries, other people's comments, other bots — is
reported to you and never acted on. Threads where a reviewer waits for your
verdict are listed in `status`. Fixes carry an `Addresses: <comment id>`
trailer, so nothing is fixed twice after a restart. When a reply to a reviewer
is needed, it goes into **your pending review** as a draft for you to submit;
nothing is published on your behalf. Only Copilot threads it fixed are
resolved; a person's thread is theirs to close.

## Exclusive checks

Some checks cannot run next to others and do not belong among the checks run
before every push: they open your application's window, spend money, or need
a resource you may be using. Declare them in `AGENTS.md` of the base branch,
under `## Exclusive checks`:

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
- what has piled up runs in one batch at the next stop and before the PR, and
  you are asked to free the resources once, not after every step. A busy
  resource is never freed for you;
- a check that fails goes back to the builder of the step whose files it
  covers;
- what still has not run when the PR is opened is listed in the PR as not
  run, with its command.

## CI and conflicts

- A failing check is classified from its log: a real failure gets fixed (at
  most 3 fix commits per check, then it stops and asks); a flake is rerun (at
  most twice); a broken base branch waits for the base to be fixed.
- Skipped checks on a draft never count as green.
- Checks that fail by design can be listed under `## Expected failing checks`
  in `AGENTS.md` of the base branch.
- Conflicts are resolved by merging the base in, only where one side is right
  for the whole file (a lockfile, a generated file); otherwise it stops and
  names the files.
- Never: force-push, rebasing pushed work, editing CI workflows or test
  config, disabling tests, or writing to your tracker.

## Session commands

| Command | What it does |
|---|---|
| `watch` | start following review comments and CI (nothing polls GitHub until you say it) |
| `sync` | handle what is there now, once |
| `status` | the task at a glance: steps and what is next, exclusive checks, PRs, CI, triggers, threads waiting for you, manual steps, and what waits for your word |
| `pause` | stop following and lift the edit guard, e.g. to work in your own checkout |
| `stop` | stop following; nothing is deleted |

[`/korvin89:cleanup task-<key>`](cleanup.md) removes an abandoned task, or
one where a PR was closed without a merge: its worktrees, and its branches
only when they are pushed. A task whose PRs all merged cleans itself up.

## Guard rails

While a task is active in a session, a hook of the plugin blocks, for the
session and for every sub-agent it starts:
- edits outside the task's worktrees — and, for the session itself, inside
  them too: only a builder edits code;
- raw `git push`;
- history rewrites;
- `gh pr ready` / `merge`;
- GitHub writes outside the task's scripts — and, for sub-agents, the task's
  scripts themselves: only the session pushes and opens the PR.

`pause` lifts it. The hook watches the editing tools and git/gh commands; it
does not see a file written by a shell redirection.

## Leaving it in the background

The skill's own grant lasts only one turn and covers the builders started in
that turn. For a run that goes on without you, add to
`~/.claude/settings.json`:
- an allow rule for the task scripts;
- the worktrees dir, which lies outside the project;
- for the builders: edits and `git -C` in the worktrees dir, and your
  repository's check commands.

```json
{ "permissions": {
    "allow": ["Bash(bash *skills/task/scripts/*)",
              "Edit(//<parent>/<repo>.worktrees/**)",
              "Bash(git -C <parent>/<repo>.worktrees/*)",
              "Bash(npm run lint*)", "Bash(npm test*)"],
    "additionalDirectories": ["<parent>/<repo>.worktrees"] } }
```

A builder that still needs a permission asks in the main session, by name.
