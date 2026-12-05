---
name: cleanup
description: Remove the scratch that korvin89 review skills keep for one pull request, or for one task of the task and design skills together with its worktrees and builder sessions.
disable-model-invocation: true
argument-hint: "<pr-number | pr-url | local | task-<key>>"
allowed-tools: Bash, AskUserQuestion
---

# Cleanup

Removes the scratch of one review, `<repo>/.git/code-review/<pr-N | local-…>/`:
the PR head worktree, the findings batch, and the screenshots, configs and
worktrees of `review-artifacts`. For a task of the task and design skills,
`task-<key>`, it removes the task's working files, its worktrees, its local
branches when every commit on them is pushed, and its builder sessions — the
background sessions (`claude --bg`) that built its steps and fixes, stopped
and removed before the scratch. Published artifact pages and the draft review
are never touched. Working language is Russian.

The invocation's argument is `$ARGUMENTS`.

1. **Exactly one argument** is accepted: a PR number, `#<number>`, `pr-<N>`
   (as `list` prints it), a PR URL, `local` (a review without a PR in this
   checkout), `local-<id>` or `task-<key>`. Anything else — no argument, two
   words, a flag such as `--yes` — cleans nothing: run
   ```
   bash "${CLAUDE_SKILL_DIR}/scripts/cleanup.sh" list
   ```
   show the list in Russian (scratch, size, age, whose), tell the reviewer to
   run `/korvin89:cleanup <pr>` — or `/korvin89:cleanup task-<key>` for a
   task's scratch, as the list names it — for the one to remove, and stop.
2. **Run** with the argument in single quotes (an unquoted `#12` would start a
   shell comment):
   ```
   bash "${CLAUDE_SKILL_DIR}/scripts/cleanup.sh" '<argument>'
   ```
3. **Exit 10.** The output is `CONFIRM <code>` followed by the warnings: the
   scratch may not be this PR's or this checkout's, holds uncommitted work or
   cannot be read by git, is the current directory, or a draft watcher still
   runs for it; for a task, it is active in a Claude session, a worktree holds
   uncommitted or unpushed work, a builder session of the task is still
   working (cleaning stops it), or its builder sessions cannot be listed.
   Nothing was removed. Show each warning as one Russian line and ask with
   `AskUserQuestion` «Всё равно чистить?», options `Нет` first, then
   `Да, чистить`. Only on «Да, чистить» run the same command with
   `--yes=<code>` added, the code from that `CONFIRM` line. If it exits 10
   again, the warnings changed in the meantime: show the new ones and ask
   again. Never add `--yes` without the reviewer's answer to the warnings
   just shown.
4. **Exit 0** — relay in one Russian line what was removed and its size, or
   that there was nothing to clean. For a task, also its builder sessions,
   by these lines:
   - `removed <id> (<name>)` — gone;
   - `not removed <id> (<name>): …` — a session Claude Code kept, its reason
     after the colon: name it, it stays in `claude agents`;
   - `claude agents --json failed: trying every recorded session.` — the
     sessions could not be listed, so every recorded one was tried: say so;
   - `removing the task's builder sessions failed (above); the cleanup goes
     on` — relay the error above it, and that its sessions may remain;
   - `claude is not installed here: …` — its builder sessions were not
     removed.

   **Exit 1** — a worktree could not be removed, and the builder sessions
   were already handled: relay the message, and the session lines above it
   as for exit 0; nothing more is removed. **Exit 2 or 4** — relay the
   message; nothing is removed.
