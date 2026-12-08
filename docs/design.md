# korvin89:design

[All skills](../README.md)

The conversation before the plan, for a task that is too big to plan in
passing. It reads the code, on a large task gets two independent evaluations,
verifies the facts the work will stand on, brings you the disputed points and
the open decisions, and ends with a brief and a plan that you approve.
[`task`](task.md) then builds that plan. It writes no code and changes nothing
in your repository. User-invoked only:

```text
/korvin89:design ABC-123            # a tracker task, read through the tracker skill your session has
/korvin89:design 56                 # a GitHub issue
/korvin89:design "replace the settings storage"
/korvin89:design t-20261203-export  # a task already started: continue the design
/korvin89:design                    # the tasks in flight; pick one
```

Requires `gh` and `jq` 1.6+.

## How big is the task

The path depends on the size. The session proposes it with the plan; you
correct it when you approve.

| | Small | Medium | Large |
|---|---|---|---|
| Sign | one step, nothing to decide | several steps; facts to verify, or 1–2 decisions | rethinks what exists; many decisions; several PRs |
| Entry | [`task`](task.md) | `design`, short | `design`, full |
| Evaluators | no | no | two |
| Fact check | from the code | yes | yes |
| Plan critic | no | yes | yes |
| PRs and steps | 1 PR, 1 step | 1 PR, 2–4 steps | several PRs, steps inside |
| Stops mid-build | no | no | where needed |

It tells you which mode it is in once it has read the code. You can ask for
the evaluators at any size. A task that turns out small stays in the short
mode, without evaluators and without the plan critic. The plan waits for your
approval at every size.

## The steps

1. **The task and its key.** The same registry as `task`: a tracker key, an
   issue or text becomes a task with a key, and both skills share its working
   files.
2. **Reading** the code and the documents the task touches.
3. **Two evaluators** — full mode, or when you ask. Two read-only sub-agents
   that have not seen the conversation, each from a different side, for
   example behaviour and structure. Each gets the material, not the session's
   conclusions; each first gives its own assessment, then tests your
   intentions: what holds, what form would be better, what it breaks.
4. **Facts.** Versions, APIs, protocols, limits — each verified against the
   source code or the documentation and written down with its source. What
   could not be verified is marked unverified.
5. **The summary** for you: what comes out of this; where the evaluators
   disagree with you and with each other, with the session's advice on each
   point; what was found beyond your list. Open decisions come as questions,
   each with a default; everything else moves on without you. The same batch
   asks, step by step of the coming plan, what a builder would otherwise
   stop on mid-build ([below](#may-be-decided-without-you)).
6. **The brief and the plan.** The brief holds the task, your decisions with
   their dates, what a builder may decide without you, what was chosen
   without you, the verified facts and the acceptance criteria — a builder
   that never saw the conversation works from it. The plan holds the size,
   the PRs, and the steps of each PR: a step's goal, its files, the step it
   follows, how it is verified (exclusive checks included), what is not in
   it, and whether the build stops after it.
7. **The plan critic** (not for a small task), which also looks for where a
   builder would stop on a choice the brief leaves to you, then **your
   approval**: the plan is shown with its size and its stops. Once you
   approve, it shows the permissions a build left alone in the background
   needs, as a block for your repository's `.claude/settings.local.json`,
   and says that such a build needs auto mode too
   ([how](task.md#leaving-it-in-the-background)): this is the last moment
   you are surely there. After that `/korvin89:task <key>` builds the plan
   from the first step, and calls you only for the reasons in
   [task's guide](task.md#when-it-calls-you).

A stop is a step marked "show it and wait": the next steps are built on
something you need to see — how an interface looks, a format, a public API —
and redoing it later is expensive. You see the stops in the plan and can add
or remove them when you approve.

An answer you give later, during the build, is added to the brief with its
date.

## May be decided without you

A builder that meets a choice only you make — a new dependency, a public
API, a schema, a deletion, a rule the brief does not state — stops, and its
step waits for your answer, even while the build runs in the background
with nobody there. The brief's section "May be decided without the user"
answers such choices ahead. Each entry names the choice a builder would stop
on, your answer, its bounds, and what still comes to you, for example:

```markdown
- 2026-12-07: Names of shell functions and the wording of script messages:
  the builder's, in the style of the existing scripts. Still the user's: a
  new subcommand, flag or exit code.
```

A builder takes an entry only for that very choice and within its bounds,
and its report names the entry it followed; those choices reach the PR
description with the builders' other choices. A dependency, a public API, a
schema or a deletion passes only under an entry that names the exact
package, API, table or file; work beyond the PR and a change to the plan
never do. The session checks those choices when it accepts each step, and
the review before the push blocks one outside its entry.

## Three walk-throughs

**Small** — "cache the user list for 5 minutes". Not a job for `design`: run
`/korvin89:task` with it. If you start here anyway, it says the task is small
and goes the short way.

| You | Without you | It waits for you |
|---|---|---|
| `/korvin89:design "cache the user list for 5 minutes"` | reads the code; says the task is small; writes the brief and a one-step plan | «Утвердить план?» |
| approve, then `/korvin89:task <key>` | the build ([`task`](task.md)) | — |

**Medium** — an export with a new file format: three steps, one decision.

| You | Without you | It waits for you |
|---|---|---|
| `/korvin89:design "export reports as CSV"` | reads the code; verifies the facts (the library's API, the size limits) against sources | the summary and one question, with a default |
| answer | writes the brief and a plan of one PR in three steps; a critic checks the plan | «Утвердить план?» |
| approve, then `/korvin89:task <key>` | the build, step by step | a builder's question that the brief does not answer |

**Large** — replacing the settings storage: several PRs, many decisions.

| You | Without you | It waits for you |
|---|---|---|
| `/korvin89:design ABC-123` | reads the code; two evaluators assess the area and test your intentions; facts are verified | the summary: where the evaluators disagree with you and with each other, with advice on each point; the open decisions |
| decide (more than one round, if answers open new questions) | brief; a plan of several PRs with steps and stops; the plan critic | «Утвердить план?» — with the size and the stops |
| approve, then `/korvin89:task <key>` | the first PR, step by step | at each stop; then each PR's review |
