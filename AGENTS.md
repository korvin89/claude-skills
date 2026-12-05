# claude-skills

A Claude Code plugin marketplace. `.claude-plugin/marketplace.json` lists the
plugins; each plugin is `plugins/<name>/` with `.claude-plugin/plugin.json` and
`skills/<skill>/SKILL.md`, invoked as `<plugin>:<skill>`; its agents are
`agents/<name>.md` — sub-agents, or the agent of a session started with
`--agent` — and its hooks `hooks/hooks.json`. `README.md` and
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
  The task skill passes the same `--plugin-dir` to the builder sessions it
  starts (`peer.sh`), unless the plugin is an installed copy.
- A new skill in the namespace is `plugins/korvin89/skills/<name>/SKILL.md`,
  no manifest change. A separate plugin needs
  `plugins/<plugin>/.claude-plugin/plugin.json` and an entry in
  `marketplace.json`.
- Each skill has a guide, `docs/<skill>.md`, and lines in README: a row in
  the skills table, an invocation, its requirements. A new skill adds them; a
  change to a skill's user-facing behaviour updates its guide, and the README
  lines it touches, in the same PR.
- Scripts are tested against throwaway git repos and a `gh` shim on `PATH`;
  nothing touches a live PR. Builder sessions (`peer.sh`, `cleanup.sh
  task-<key>`) are tested with a `claude` shim on `PATH` too: it records its
  arguments and cwd, prints the `backgrounded · <short> · <name>` line, and
  serves `agents --json` from a fixture file the test changes.
- `hooks/hooks.json` runs in every session that has the plugin enabled,
  inside its sub-agents, and in sessions started with `--agent`; a hook in a
  skill's frontmatter reaches neither, and a plugin agent's own `hooks` are
  ignored. A hook there must stay silent and cheap outside its skill:
  `guard.sh` says nothing unless a task is active in the session or the
  session is a builder — one started with `--agent korvin89:builder` (hook
  input `agent_type` `korvin89:builder`, no `agent_id`), which gets the
  editing tools, git writes and its report only while a step or fix being
  built records it. Each Edit, Write, MultiEdit, NotebookEdit or Bash call of
  any other session costs it one `jq` over the hook input, one
  `git rev-parse` and two greps over the tasks' files. It is tested by
  feeding it hook JSON, a builder's included, and live with
  `claude -p --plugin-dir ./plugins/korvin89 --session-id <uuid>` in a
  throwaway repo.
- Builder sessions run live only in a trusted lab repo with a remote: `--bg`
  cannot be combined with `-p`; a script's `claude --bg` in a directory never
  opened in `claude` exits with `Workspace not trusted`; and `wt.sh create`
  fetches `origin` (a local bare repo will do). Open `claude` in the lab repo
  once, then run the skill there in a session started with
  `--plugin-dir <this checkout>/plugins/korvin89`.
