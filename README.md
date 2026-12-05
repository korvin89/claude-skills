# claude-skills

A personal library of reusable [Claude Code](https://code.claude.com/docs)
skills, packaged as a plugin marketplace. Skills are installed into any project
with `/plugin install` — they live here, not in the repos that use them.

Skills are grouped under `korvin89`, a personal namespace plugin, and invoked
as `korvin89:<skill>`.

## Install

```text
/plugin marketplace add korvin89/claude-skills
/plugin install korvin89@claude-skills
```

## Update

```text
/plugin marketplace update claude-skills
/plugin update korvin89@claude-skills
/reload-plugins
```

From a shell: `claude plugin marketplace update claude-skills`, then
`claude plugin update korvin89@claude-skills`, then restart Claude Code.
`claude plugin list` shows the installed version.

## Skills

| Skill | What it does | Invoked by |
|---|---|---|
| [`code-review`](docs/code-review.md) | Reviews a PR or your local changes in ordered passes, with a severity and a confidence per finding. On a PR the findings go into your GitHub draft review: you curate them there with `ai:` comments and submit it yourself. After the submit it follows the PR and re-reviews what changed when the author asks again. | you, or Claude when you ask for a review |
| [`task`](docs/task.md) | For your own PRs, the counterpart of `code-review`: takes your task — a tracker key, a GitHub issue or text — through a plan you approve to a draft PR, then follows review comments and CI until the merge. The session you run it in — the architect, the only one you talk to — writes no code: each step of the plan is built by a builder, a background session of its own that you watch in `claude agents`; two critics review its diff, and the architect reads it before anything is pushed. After the plan it changes code only on your `valid` or `ai:`, for a Copilot thread it agrees with, and to fix CI or a mechanical conflict. | you |
| [`design`](docs/design.md) | The conversation before the plan, for a task too big for `task` to plan in passing: reads the code, gets two independent evaluations on a large task, verifies facts against sources, brings you the disputed points and open decisions, and ends with a brief and a plan of PRs and steps that you approve and `task` builds, in that session or any other. Writes no code. | you |
| [`cleanup`](docs/cleanup.md) | Removes the working files (`.git/code-review/…`) and worktrees that one review or an unfinished task keeps, and the task's builder sessions (a fully merged task removes its own), after checking that they belong to it, are not in use and hold no uncommitted files; asks when a check fails. | you |
| [`review-artifacts`](docs/review-artifacts.md) | Builds one shareable page of screenshot pairs (base vs PR) and the configs behind them, for a review finding. | you; `code-review` follows it when you write `artifacts` in a finding's thread |

```text
/korvin89:code-review 1234       # review PR #1234 into your draft review
/korvin89:code-review            # review your local changes
/korvin89:task ABC-123           # take a task (tracker key, issue number or text) to a merged PR
/korvin89:design ABC-123         # talk a bigger task through to an approved plan; then /korvin89:task <key>, in any session
/korvin89:cleanup 1234           # remove what the review of PR #1234 keeps
/korvin89:review-artifacts <what to compare>
```

The skills talk to you in Russian; `code-review`'s fixed messages are in
English, and it asks which language its comments are in; `task` writes
commits and PR text in the repository's language and style.

While a `task` is active in a session, a hook of the plugin keeps that
session's edits out of your checkout and in the task's working files, keeps
pushes inside the task's scripts, and holds the edits and git of each of the
task's builder sessions to that builder's worktree — a guardrail, not a
sandbox; in every other session it does nothing
([guard rails](docs/task.md#guard-rails)).

## Requirements

- `code-review`: `gh` and `jq` 1.6+, for a PR review only.
- `task`: Claude Code 2.1.290 or later with background sessions on (agent
  view), `gh` and `jq` 1.6+.
- `design`: `gh` and `jq` 1.6+; the build needs what `task` needs.
- `cleanup`: `gh` for a PR, `jq` for a task, and `claude` to remove its
  builder sessions.
- `review-artifacts`: `jq`, and a claude.ai login (CLI or desktop app) for the
  Artifact tool.
