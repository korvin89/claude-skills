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
