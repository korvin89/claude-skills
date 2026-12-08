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
| [`code-review`](docs/code-review.md) | Reviews a PR or your local changes in ordered passes, with a severity and a confidence per finding. A nit is raised only when a convention of your repository backs it, and outside `--quick` an independent verifier checks every blocker and should-fix against the code. On a PR the findings go into your GitHub draft review: you curate them there with `ai:` comments and submit it yourself. After the submit it follows the PR and re-reviews what changed when the author asks again. | you, or Claude when you ask for a review |
| [`task`](docs/task.md) | For your own PRs, the counterpart of `code-review`: takes your task — a tracker key, a GitHub issue or text — through a plan you approve to a draft PR, then follows review comments and CI until the merge. The session writes no code: a builder sub-agent builds each step of the plan and the session reads every step's diff; at each stop and before the push two critics in two roles review what was built since the previous review, the blockers the session confirms are fixed in one round (one still there comes to you), and the should-fix findings and open questions it confirms go into the PR description for you to decide. After the plan it runs on its own, in the background too (in auto mode, which a run left alone needs): it follows the PR from the moment it opens, and calls you only for a question the brief does not answer, a planned stop, a busy resource, a spent retry cap or a ready PR. It changes code only on your `valid` or `ai:`, for a Copilot thread it agrees with, for an AI-generated finding (as `code-review` posts them) by someone with write access that it confirms in the code, and to fix CI or a mechanical conflict. | you |
| [`design`](docs/design.md) | The conversation before the plan, for a task too big for `task` to plan in passing: reads the code, gets two independent evaluations on a large task, verifies facts against sources, brings you the disputed points and open decisions, and ends with a brief and a plan of PRs and steps that you approve and `task` builds. Writes no code. | you |
| [`cleanup`](docs/cleanup.md) | Removes the working files (`.git/code-review/…`) and worktrees that one review or an unfinished task keeps (a fully merged task removes its own), after checking that they belong to it, are not in use and hold no uncommitted files; asks when a check fails. | you |
| [`review-artifacts`](docs/review-artifacts.md) | Builds one shareable page of screenshot pairs (base vs PR) and the configs behind them, for a review finding. | you; `code-review` follows it when you write `artifacts` in a finding's thread |

```text
/korvin89:code-review 1234       # review PR #1234 into your draft review
/korvin89:code-review            # review your local changes
/korvin89:task ABC-123           # take a task (tracker key, issue number or text) to a merged PR
/korvin89:design ABC-123         # talk a bigger task through to an approved plan; then /korvin89:task <key>
/korvin89:cleanup 1234           # remove what the review of PR #1234 keeps
/korvin89:review-artifacts <what to compare>
```

The skills talk to you in Russian; `code-review`'s fixed messages are in
English, and it asks which language its comments are in; `task` writes
commits and PR text in the repository's language and style.

While a `task` is active in a session, a hook of the plugin keeps edits inside
the task's worktrees and pushes inside its scripts; in every other session it
does nothing ([guard rails](docs/task.md#guard-rails)).

## Requirements

- `code-review`: `gh` and `jq` 1.6+, for a PR review only.
- `task`: `gh` and `jq` 1.6+.
- `design`: `gh` and `jq` 1.6+.
- `cleanup`: `gh` for a PR, `jq` for a task.
- `review-artifacts`: `jq`, and a claude.ai login (CLI or desktop app) for the
  Artifact tool.
