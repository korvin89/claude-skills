# Leaving it in the background

The skill's own tool grant lasts one turn; it reaches the builders started in
that turn, and no further. On first use, tell the user once that an unattended
run needs, in `~/.claude/settings.json` or the project's
`.claude/settings.local.json`:
- the task scripts allowed — the installed path carries the plugin version,
  so the pattern must not pin it;
- the worktrees dir as an additional working directory, because it lies
  outside the project;
- for the builders, which inherit the session's rules and get nothing from
  the plugin: edits in the worktrees dir, `git -C` there, and the
  repository's check commands. A builder that still needs a permission asks
  in the main session, by name.

```json
{ "permissions": {
    "allow": ["Bash(bash *skills/task/scripts/*)",
              "Edit(//<parent>/<repo>.worktrees/**)",
              "Bash(git -C <parent>/<repo>.worktrees/*)",
              "Bash(<a check command>*)"],
    "additionalDirectories": ["<parent>/<repo>.worktrees"] } }
```

## When the session moves or is killed

A session that goes to the background — `/bg`, ← on an empty prompt, or by
accident — goes on under a new session id, and the task follows it with
nothing from the user. Claude Code records the move in the old session's
transcript; by it the guard knows this session continues the one the task
was active in, so at your first Bash or edit call it moves `active` here and
tells you, and the next task script takes the lock. A builder running at the
move goes on in the new session. A watcher armed before the move is a
background command of the old session: its line reaches you only as a
completion with exit code -1 (follow.md). The guard's notice asks you to
re-arm it; `follow.sh watch <key>` replaces it.

A session that is killed, or crashes, is not restarted: Claude Code marks it
stopped and leaves it, and the builder it ran dies with it. What was
committed, and what the worktree holds, stays. So tell the user, with the
permissions, that a move needs nothing from them, and that after a crash the
task comes back only by their hand:
- `claude attach <id>`, then `/korvin89:task <key>` in that session; or
- `/korvin89:task <key>` in a new session: it takes the task over once the
  old session's process is gone.

Either way *Resume* (SKILL.md) continues from git and the scratch. The id is
in `claude agents`, which lists the background sessions; the journal
(`task.sh journal <key>`, or `tail -f <scratch>/journal.log` from a shell)
names the session of each line by the first 8 characters of its id, and
`follow.sh status <key>` gives the driving one whole, under `driver`.
