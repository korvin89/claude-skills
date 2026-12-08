# Leaving it in the background

The skill's own tool grant lasts one turn; it reaches the builders started in
that turn, and no further. Builders inherit the session's rules and get
nothing from the plugin. So a run left alone needs its permissions in the
settings, and `task.sh permissions <key>` prints them for this task as a
JSON block, with this repository's real paths:
- the task scripts and the cleanup script, by the quoted path the skills call
  them by: a rule without the opening quote does not match. An installed
  plugin's path carries its version, printed as `*` so that an update keeps
  the rules;
- edits and `git -C` in the worktrees dir, which is also an additional
  working directory, because it lies outside the project;
- each recorded check as an exact string. A builder's `cd <wt> && <check>`
  needs nothing more: `cd` into an additional directory passes;
- reading the output files of background commands, where a watcher that
  outlived its session leaves its line, and `gh run list`, which tells a
  base that is broken from a PR that is.

The block is shown when the plan is approved — design's Step 7, or this
skill's Step 1 for a small task — because that is the last moment the user
is surely there. Show it as printed, with its last two lines: the file it
goes into, the repository's `.claude/settings.local.json`, merged with what
that file holds; and that a run left alone needs auto mode too. Say with it:
- the block is written for auto mode (`claude --permission-mode auto`, or
  Shift+Tab to it). In default mode the rules do not stop every prompt: a
  compound check (`a && b`, a loop, a variable), your own compound
  commands, a builder's `cd <wt> && <check> && git commit …` and a heredoc
  with backticks still ask, whatever the rules, and the run stands still
  until someone answers;
- in auto mode only explicit `ask` rules still prompt, and an allow rule that
  puts a wildcard after an interpreter, such as `Bash(python3 -m unittest*)`,
  is ignored: that is why each check is an exact string;
- a permission a builder asks for in the background waits until the user
  answers it through `claude attach <id>`, `<id>` the session's short id
  (below); nothing else answers it, and the build stands still meanwhile.

## When the session moves or is killed

A session that goes to the background — `/bg`, ← on an empty prompt, or by
accident — goes on under a new session id, and the task follows it with
nothing from the user. Claude Code records the move in the old session's
transcript; by it the guard knows this session continues the one the task
was active in, so at the first Bash or edit call here — yours or a
builder's — it moves `active` and the task's lock here, and tells you: with
that call, or with your next one when it was a builder's. From then on
another live session gets exit 9 from the task, as from any session that
drives it. A builder running at the move goes on in the new session. A watcher armed before the move is a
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

Either way *Resume* (SKILL.md) continues from git and the scratch. `<id>` is
the session's short id, the first 8 characters of its session id: `claude
agents` lists the background sessions by it, and the journal (`task.sh
journal <key>`, or `tail -f <scratch>/journal.log` from a shell) names the
session of each line by it. `claude attach` does not take the whole id that
`follow.sh status <key>` gives under `driver`: cut it to its first 8
characters.
