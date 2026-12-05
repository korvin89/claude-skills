# korvin89:task

[All skills](../README.md)

The author-side companion to [`code-review`](code-review.md): you are the
**author** of the PR. It takes one of your tasks to a merged PR. The session
you run it in is the **architect**: it plans, hands out the work, reviews it
and talks to you, and it writes no code. Each step of the plan is built by a
**builder**, a background session of its own that you see as a row in
`claude agents`; two critics review the builder's diff, the architect reads
the result itself, opens a **draft** PR, and follows review comments and CI
until the merge. You decide what changes: it only acts on your word.
User-invoked only:

```text
/korvin89:task ABC-123              # a tracker task, read through the tracker skill your session has
/korvin89:task 56                   # a GitHub issue (or a PR number: then it follows that PR of yours)
/korvin89:task "cache the user list for 5 minutes"
/korvin89:task t-20261203-export    # a task planned with /korvin89:design: build it
/korvin89:task                      # the tasks in flight; pick one to continue
```

Requires Claude Code 2.1.290 or later with background sessions on — its
`claude` command on `PATH`, and agent view not turned off by
`disableAgentView` or `CLAUDE_CODE_DISABLE_AGENT_VIEW` — plus `gh` and `jq`
1.6+. The repository must be trusted in Claude Code (it is once you have
opened `claude` in it): builders are started by a script, which cannot show
the trust dialog.

Running it again with the same task continues where things stand: state comes
from git, GitHub and the task's working files, not from the session. It may
be another session than before — after [`design`](design.md), or after you
closed the one that drove the task: builders that were at work keep working
and are picked up — a new one is started only when one cannot be resumed, and
never two at once in a PR. One session drives a task at a time; in any other,
`/korvin89:task <key>` answers with its status and says where it is driven.

Worktrees live next to your checkout: for `~/src/app`, in
`~/src/app.worktrees/<key>-<slug>/`, one per PR.

## How big is the task

The path depends on the size. The architect proposes it with the plan; you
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
diff, and the architect's own reading of that diff.

`task` plans only a small task. When yours turns out bigger — it holds
decisions, or more than one step — it says so and offers
`/korvin89:design <key>`; it does not take the long road on its own.

## Three walk-throughs

**Small** — "cache the user list for 5 minutes".

| You | Without you | It waits for you |
|---|---|---|
| `/korvin89:task "cache the user list for 5 minutes"` | reads the code, writes a one-step plan | «Утвердить план?» |
| approve; watch `claude agents` or ask `status` if you like | a builder session, `<key>/<unit>/<step>`, writes the code in a worktree and commits it; two critics review the diff; the builder fixes what both found; the architect reads the diff; the commits are squashed into one; lint and tests run; a draft PR is opened; the builder session is removed | — |
| read the report and the PR; `watch` | review comments, CI | your `valid` / `ai:`, moving the PR out of draft |

**Medium** — an export with a new file format: three steps, one decision.

| You | Without you | It waits for you |
|---|---|---|
| `/korvin89:design "export reports as CSV"` | reads the code, verifies the facts (the library's API, the size limits) against sources | the summary and one question, with a default |
| answer | writes the brief and a plan of one PR in three steps; a critic checks the plan | «Утвердить план?» |
| approve, then `/korvin89:task <key>` — in that session or a new one | each step in turn: a builder session → two critics → the architect reads the diff. Then the squash, lint and tests, the draft PR | a builder's question that the brief does not answer (the architect asks them in one batch) |
| `watch` | review comments, CI | as above |

**Large** — replacing the settings storage: several PRs, many decisions.

| You | Without you | It waits for you |
|---|---|---|
| `/korvin89:design ABC-123` | reads the code; two independent evaluators assess the area and test your intentions; facts are verified | the summary: where the evaluators disagree with you and with each other, with advice on each point; the open decisions |
| decide | brief; a plan of several PRs with steps and stops; the plan critic | «Утвердить план?» — with the size and the stops |
| approve, then `/korvin89:task <key>` — in that session or a new one | the first PR, step by step, a builder session per step | at a **stop**: what is built and how to look at it; your word to go on |
| "go on", or a remark | the remark is recorded with its date and goes to the builder; the remaining steps; exclusive checks; the squash; the draft PR | freeing a resource an exclusive check needs (asked once) |
| `watch`; move the PR out of draft; merge | after the merge the next PR of the plan starts from the fresh base | each PR's review, as above |

At any size, a builder that stops on a permission prompt waits for you: the
architect names it, and you answer it by attaching (*Talking to builders*).

## The flow

1. **Plan.** A small task is planned here: one PR, one step. A bigger one
   arrives planned by [`design`](design.md). You approve the plan either way.
2. **Build, step by step.** Each PR gets its own worktree next to the
   repository, `<repo>.worktrees/<branch>`; your checkout is never switched or
   written. Dependencies are installed from the lockfile; it asks once about
   env files. A PR is built in **steps**, in order, each with its own commits.
   Parts that depend on each other are steps of one PR, so they do not wait
   for a merge; several PRs only for parts that ship independently (no
   stacked PRs). A PR builds one step or fix at a time, so two builders never
   write in one worktree. For every step:
   - a **builder** writes the code and commits it: a background session of
     its own, `claude --bg --agent korvin89:builder`, started in the worktree
     and named `<key>/<unit>/<step>`. It works from the brief and the plan,
     not from your conversation. A real choice — a new dependency, public
     API, a schema, a deletion — it does not make: it returns the question
     with the default it would take. Questions the brief already answers are
     answered at once; the rest come to you from the architect, in one batch;
   - **two independent critics** — sub-agents of the architect — review the
     step's diff with the `code-review` rubric; what both found goes back to
     the same builder, at most twice. Their reports are kept in the task's
     working files;
   - the **architect reads the diff in full** against your decisions and the
     acceptance criteria — not against the builder's report — and only then
     marks the step done. The builder session stays, idle, until the PR is
     pushed: the guard refuses it the editing tools, git writes and the
     task's scripts from then on.
3. **Stops.** A step can be marked "show it and wait" in the plan — where the
   next steps are built on something you need to see: how an interface looks,
   a format, a public API. There it shows what is built and how to look at it
   in the worktree (commands first), and waits for your word. A remark that
   changes a decision is recorded in the brief with its date and goes to the
   builder. Nothing is pushed before the last step of a PR.
4. **Draft PR.** Pushed only after every step is read and your repository's
   lint and tests pass. The PR opens as one commit: the steps' commits are
   squashed right before the first push. Fixes after that — for review
   comments or CI — are commits of their own, since nothing already pushed is
   ever rewritten. The title follows the style of your merged PRs. Its
   description has the agent's block between markers: what changed; what the
   checks cover; which exclusive checks ran and which did not, with their
   commands; what the builders chose on their own; what nobody verified, as a
   `Manual step` checklist. Your own text around the block is never touched,
   and your ticks in its checklist are kept. Moving the PR out of draft is
   yours. After the push the PR's builder sessions are removed; their reports
   stay.
5. **Follow** (after `watch`): review comments, CI, conflicts, until the merge.
   Then the worktree and branch are removed, and the next PR of the plan
   starts. Once the last PR is merged, the task's working files go too, with
   any builder session left; if anything looks off (uncommitted work, a
   watcher still running) it asks first.

## Watching it work

Who works on what, while it happens — in three places:

- **`claude agents`** — a row per builder session, named `<key>/<unit>/<step>`
  (a fix: `<key>/<unit>/fix-<n>`), with its state: working, needs input,
  done. The critics are sub-agents of the architect, as `design`'s evaluators
  are of the design session, so they are not rows. Peek at a row or attach to
  it to read along.
- **`status`** — in the architect's session, or in any other: while the task
  is driven elsewhere, `/korvin89:task <key>` answers with it. Per PR: the
  step or fix being built, its builder session and what it is doing or
  waiting on, the exclusive checks, the PR, CI and discussion; then the
  latest lines of the journal. It answers at any moment, mid-build included.
- **The journal**, `<repo>/.git/code-review/task-<key>/journal.md`: one
  timestamped line per hand-off — a builder started, continued, reported; a
  question asked and answered; a critics' round and its findings; a step
  attested; a stop; an exclusive check; the squash, a push, the PR, a fix, a
  merge. `tail -f` it. The architect also tells you each hand-off in one line.

Run `claude agents`, `claude attach` and `tail -f` in another terminal: the
architect's session stays in the foreground, in a terminal of its own.

## Talking to builders

You talk only to the architect. Everything between you and a builder, in both
directions, goes through it: a builder's question comes to you from the
architect, and your answer is recorded in the brief with its date and goes
back to the builder; a remark at a stop, a `valid`, a failing check — the
architect turns each into a file for the builder. Whatever it passes a
builder after its first prompt is such a file in the task's working files,
sent as one line, `Continue: <path>`: attached to a builder, you can read
exactly what it was told.

A builder never addresses you. Text you type into its session — attached, or
as a peek reply — gets one answer, that it takes direction only from the
architect, by name, and changes nothing: say it to the architect instead.

The one exception is a builder stopped on something only you can answer: a
permission prompt, a sandbox request, an MCP server's request for input, a
dialog. The architect tells you which builder waits, on what, and to answer
it with `claude attach <short id>`; detach with `←` and come back. The builder
goes on once it is answered.

## Builders' permissions

A builder gets its permissions from the architect that starts it; you set up
nothing for builders. It starts in `acceptEdits` mode, with settings that
allow, without a prompt:
- edits in its PR's worktree and, through `acceptEdits`, common file
  commands there;
- its git there, in one form: `git -C <worktree> <subcommand>`, from a fixed
  list of subcommands that read, change and stage files, and commit;
- your repository's check commands, as recorded for the task;
- its own test scripts, run as `bash <file>` from its worktree or from its
  session's temp dir (`$CLAUDE_JOB_DIR/tmp`);
- reading the task's brief, plan and findings, and the one command that saves
  its report.

It commits without asking anyone and never pushes. Otherwise it loads the
same settings and MCP servers as any session of yours. Anything outside that
list may stop it on a prompt: the exception above.

0.9.0 went out without a live run, so three things are not verified yet:
that a builder works through that list with no prompt and commits without
asking, that its name with `/` is accepted, and that a stopped builder
resumes in place. If one of them fails, the architect tells you; a prompt
from one of them reaches you as the exception above.

Claude Code stops a background session that has been idle for about an hour;
its conversation stays, and the architect resumes it when it has more for
it — in place, or as a copy the task records in its place. Close the
architect and the builders keep working;
`/korvin89:task <key>` in a new session picks them up.

## What makes it change code

After the plan, only three things:

- your `valid` as the first word of a reply in a reviewer's thread (text
  after it refines the fix: `valid, but keep the old name`);
- your `ai:` command, in a thread or as a PR comment;
- a Copilot review thread it agrees with (it argues the others in a draft
  reply and leaves them to you).

Each such change is written by a builder session too, `<key>/<unit>/fix-<n>`,
from a fix the architect writes in its own words; the architect reads it and
pushes. A PR of yours that the task adopted has no plan: every change to it
is such a fix. Everything else — review summaries, other people's comments,
other bots — is reported to you and never acted on. Threads where a reviewer
waits for your verdict are listed in `status`. Fixes carry an
`Addresses: <comment id>` trailer, so nothing is fixed twice after a restart.
When a reply to a reviewer is needed, it goes into **your pending review** as
a draft for you to submit; nothing is published on your behalf. Only Copilot
threads it fixed are resolved; a person's thread is theirs to close.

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

- only the architect runs them, never a builder, in the PR's worktree, one
  at a time on the whole machine — also across tasks. The output is kept in
  the task's working files, and the architect judges by it and the exit code;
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
| `watch` | start following review comments and CI (nothing polls GitHub until you say it); builders that `pause` stopped go on |
| `sync` | handle what is there now, once |
| `status` | the task at a glance: steps and what is next, each builder session and its state, exclusive checks, PRs, CI, triggers, threads waiting for you, manual steps, what waits for your word, and the latest journal lines. It answers at any moment, from any session |
| `pause` | stop following, stop the running builder sessions (their conversations stay), and lift the edit guard, e.g. to work in your own checkout |
| `stop` | the same as `pause`; nothing is deleted |

[`/korvin89:cleanup task-<key>`](cleanup.md) removes an abandoned task, or
one where a PR was closed without a merge: its builder sessions, its
worktrees, and its branches only when they are pushed. A task whose PRs all
merged cleans itself up.

## Guard rails

While a task is active, a hook of the plugin holds these of the skill's rules
in code — in the architect's session, in every sub-agent it starts, and in
the task's builder sessions. It reads the editing tools (Edit, Write,
MultiEdit, NotebookEdit) and, on the command line, git, gh and the task's
scripts — not other commands, not other tools (an MCP server's), and not what
a command does once it runs:

- **for everyone:**
  - no raw `git push` (only the task's push script pushes), no history
    rewrites (rebase, `reset --hard`, stash, clean, `commit --amend`), no
    switching branches, no removing a worktree;
  - no raw ref moves, wherever they point: `git branch -f/-m/-d/-D`,
    `update-ref`, `symbolic-ref`, `tag -f/-d`, `worktree add -B/-f`, a fetch
    or pull into a local ref. Refs are shared by every worktree, so these
    could move your own branches;
  - no `gh` writes outside the task's scripts: `gh pr` ready, merge, close,
    reopen, review, create, edit and comment; `gh issue` writes; `gh run`
    rerun, cancel and delete; `gh api` mutations;
  - no edit and no git write in your own checkout;
- **the architect and its sub-agents** edit only the task's working files and
  temp dirs — code is a builder's — and the sub-agents (the critics) run none
  of the task's scripts: only the architect pushes and opens the PR;
- **a builder**, while its step or fix is being built, edits only inside its
  PR's worktree, its session's temp dir (`$CLAUDE_JOB_DIR/tmp`) and the
  system temp dirs — never your checkout, another worktree or the task's
  working files, and a command that names the task's working files is
  refused too; runs git only in its one form (*Builders' permissions*); and
  runs none of the task's scripts but the command that saves its own report.
  Should it run one anyway, the scripts themselves refuse a builder session
  any write to its task, whichever copy it runs; reads pass. A builder
  session that is not assigned to a step or fix being built — not recorded
  yet, its step already attested, its task paused — is refused the editing
  tools, git writes and the task's scripts.

`pause` lifts it for the architect, and while the task is paused its builders
are refused the editing tools, git writes and the task's scripts. In every
other session the hook does nothing.

**What it does not hold.** It is a guardrail for a cooperating builder, not a
sandbox:
- other shell commands (`rm`, `mv`, `cp`, `sed -i`, a package manager) and
  MCP tools are not judged, for any builder, assigned or not. In its worktree
  `acceptEdits` runs the common file commands without a prompt; outside it a
  permission prompt stops them unless your own settings allow them;
- other `gh` subcommands (`release`, `workflow`, `repo`, `secret`,
  `pr checkout`, …) are not judged;
- a file written by a shell redirection (`> file`) is not seen;
- the check commands run as they are written, and `bash <worktree>/<file>`
  runs a script the builder wrote, unread.

So text that steers a builder — a review comment, a CI log — could act through
them. That is why the architect restates every fix in its own words and quotes
comments and logs to the builder only as data, and reads every diff itself
before anything is pushed.

## Leaving it in the background

Builders need nothing from you (*Builders' permissions*). What remains is the
architect's own allowlist: the skill's tool grant lasts one turn, and the
builders' reports and the watcher's lines wake the architect outside it. For a
run that goes on without you, add to `~/.claude/settings.json` or the
project's `.claude/settings.local.json`:
- an allow rule for the task scripts — not pinned to the plugin version, which
  is part of the installed path;
- the worktrees dir as an additional directory, since it lies outside the
  project: the architect reads the builders' work there;
- `git -C` in the worktrees dir, for a conflict, the squash and reading a
  fix's commits; `claude logs`, for a builder that went idle; `date -r`, for
  the age of a file when it picks a task up;
- `SendMessage`, to continue a builder, and the critics as sub-agents.

```json
{ "permissions": {
    "allow": ["Bash(bash *skills/task/scripts/*)",
              "Bash(git -C <parent>/<repo>.worktrees/*)",
              "Bash(claude logs *)",
              "Bash(date -r *)",
              "SendMessage",
              "Agent(korvin89:critic)"],
    "additionalDirectories": ["<parent>/<repo>.worktrees"] } }
```

Whether `SendMessage` and `Agent(korvin89:critic)` are the rules an
unattended wake-up needs is not verified yet: if the architect stops on a
prompt for one of them while you are away, add the rule it asks for.
