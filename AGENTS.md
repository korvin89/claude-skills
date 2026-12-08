# claude-skills

A Claude Code plugin marketplace. `.claude-plugin/marketplace.json` lists the
plugins; each plugin is `plugins/<name>/` with `.claude-plugin/plugin.json` and
`skills/<skill>/SKILL.md`, invoked as `<plugin>:<skill>`; its sub-agents are
`agents/<name>.md` and its hooks `hooks/hooks.json`. `README.md` and
`docs/` are for consumers only: README is install, update and an overview of
the skills; `docs/<skill>.md` is one skill's full guide, kept outside the
plugin so it is not shipped. Publishing and development notes live here;
`CLAUDE.md` is a symlink to this file.

## Release

Installed plugins are cached copies pinned by `version` in
`plugins/korvin89/.claude-plugin/plugin.json`; the catalog is a clone of `main`.
A change to the plugin reaches users only when all three hold:

1. `version` is bumped (patch for fixes, minor for new flags, skills, or
   removed behaviour);
2. `claude plugin validate .` and `claude plugin validate ./plugins/korvin89`
   pass;
3. it is merged to `main` — release branches are invisible to the catalog.

Work happens on a `release/<version>` branch with a PR into `main`. Optional
after the merge: `claude plugin tag --push` creates the `korvin89--v<version>`
tag.

A change only to `README.md`, `docs/` or this file is not a release: no bump,
any branch with a PR into `main`. It takes effect on merge.

## Develop

- `claude --plugin-dir ./plugins/korvin89` loads the working tree for one
  session, overriding the installed copy; `/reload-plugins` picks up edits.
- A new skill in the namespace is `plugins/korvin89/skills/<name>/SKILL.md`,
  no manifest change. A separate plugin needs
  `plugins/<plugin>/.claude-plugin/plugin.json` and an entry in
  `marketplace.json`.
- Each skill has a guide, `docs/<skill>.md`, and lines in README: a row in
  the skills table, an invocation, its requirements. A new skill adds them; a
  change to a skill's user-facing behaviour updates its guide, and the README
  lines it touches, in the same PR.
- Scripts are tested against throwaway git repos and a `gh` shim on `PATH`;
  nothing touches a live PR.
- `scripts/evals.sh` runs the eval suite in `plugins/korvin89/evals/`
  (`claude plugin eval` with the flags every run needs; more flags pass
  through, e.g. `--case quick-seeded --runs 1 --ablation none` while working
  on one case). Run it with `--max-cost-usd` before and after a change to how
  code-review reviews (rubric, steps, `--quick`), and at a release, and
  compare `WITH` and `Δ` per case, running the review cases with
  `--case 'quick-*'`. The `verifier` case starts the plugin's critic agent
  and means nothing without the plugin, so it has no `WITHOUT` arm: run it on
  its own with `--case verifier --ablation none` before and after a change to
  code-review's verifier role (`references/verifier.md`) or Verify brief
  template (SKILL.md), or to `agents/critic.md`, and at a release, comparing
  its `WITH`.
- `hooks/hooks.json` runs in every session that has the plugin enabled, and
  inside its sub-agents; a hook in a skill's frontmatter does not reach
  sub-agents, and a plugin agent's own `hooks` are ignored. A hook there must
  stay silent and cheap outside its skill: `guard.sh` exits unless a task is
  active in the session. It is tested by feeding it hook JSON, and live with
  `claude -p --plugin-dir ./plugins/korvin89 --session-id <uuid>` in a
  throwaway repo.
