# common.sh — task state shared by the task scripts. Source it after
# `set -euo pipefail`; it sources the plugin's lib/gh.sh, journal.sh and
# session.sh as well.
#
# A task keeps its state in <git-common-dir>/code-review/task-<key>/:
#   task.json    the task: source, repository, base branch, size, plan
#                approval, check commands and its units (one per PR: slug,
#                branch, worktree, PR URL, …), each with its steps (slug, stop,
#                status, the commits it spans, builder id, and on a stop or
#                the unit's last step the unit review that closes there:
#                review {from, to, end, status}; `end` is HEAD when it closed,
#                and the unit's next review starts at the previous review's
#                end)
#   brief.md     the task text as given or read from its source, the user's
#                decisions, what was chosen without them, verified facts
#   plan.md      the plan: size, units, steps
#   ledger.json  handled and parked events, comment ids already seen, results
#                of exclusive checks, and `check_runs`: the last result of each
#                of the task's checks per unit and command, {tree, sha, rc, at}
#                (checks.sh)
#   report-<unit>-<step>.md, report-<unit>-fix-<n>.md
#                a builder's report on a step's current pass, or on a fix
#                outside the steps
#   report-<unit>-<step>.<n>.md
#                a report of an earlier pass, retired by task.sh step build or
#                review rework
#   step-<unit>-<step>.diff
#                the diff of a step's current pass (task.sh step diff)
#   review-<unit>-<step>.diff, review-<unit>-<step>-<n>.diff
#                the critics' diff of the unit review that closes at <step>,
#                whole or in parts (task.sh review start)
#   review-<unit>-<step>.md
#                the main session's triage of that review: blockers
#                confirmed, should-fix for the PR, what was refuted
#   findings-<unit>-<step>.md
#                what goes back to the builder of <step>, e.g. the review's
#                confirmed blockers
#   excl-<unit>-<check>.log
#                output of an exclusive check (excl.sh)
#   checks-<unit>.log
#                output of the last checks.sh run in the unit's worktree, by
#                the builder, the main session or push.sh
#   lock         "<session id> <claude pid> <epoch>" of the session driving it,
#                written by task_lock, and by the guard when it moves the task
#                to a session that continues the holder (guard.sh); the epoch
#                is when that session took the lock, kept while it holds it
#   active       the id of the session the task is active in (task.sh
#                activate): the guard enforces the task's rules there. It
#                follows the session when it moves (guard.sh, task_lock)
#   moved        the old session's id, left by the guard when a sub-agent's
#                call moved `active`: the main session's next call gets the
#                notice and the file goes
#   watch-task.pid
#   journal.log  one line per hand-off of work (journal.sh): who handed what
#                to whom, from which session; task.sh journal reads it
# Worktrees live next to the repository, outside it:
#   <parent of the main worktree>/<its name>.worktrees/<branch>
#
#   task_main                 the main worktree's path
#   task_root                 <git-common-dir>/code-review
#   task_dir <key>            the task's state dir (not created)
#   task_wt_dir               the sibling dir that holds the task worktrees
#   task_get <key> <jq>       read task.json through a jq filter
#   task_set <key> <jq> [jq args…]
#   ledger_update <key> <jq> [jq args…]
#                             rewrite task.json / ledger.json through a jq
#                             filter, atomically and under a lock
#   task_of <path>            "<key>\t<unit index>" of the unit whose worktree
#                             holds <path>, or nothing
#   task_lock <key>           take the task's lock for this Claude session
#                             (CLAUDE_CODE_SESSION_ID). Exit 9 only when
#                             another session holds it, its Claude process
#                             (CLAUDE_PID) is alive, `active` names it (it
#                             drives the task) and this session does not
#                             continue it (session.sh). Taken otherwise: the
#                             holder is this session or this Claude process
#                             (/clear keeps the pid), this session continues
#                             it (moved to the background), it is gone, or it
#                             does not drive the task (a design session, a
#                             paused task). The same session keeps the lock's
#                             epoch. Taken from another session, the lock
#                             brings `active` along when it named the holder;
#                             unless `active` already named this session (the
#                             guard moved it and told; it moves the lock too
#                             when its hook has CLAUDE_PID, and then this
#                             session finds the lock its own), the move gets
#                             a journal line and one line on stderr, which
#                             asks to re-arm the watcher when one was armed
#   task_driver <key>         the lock's holder as JSON — session, pid, alive
#                             (its process), drives (`active` names it), since
#                             (when it took the lock, local time) — or null
#                             with no lock file. Reads only
#   task_journal <key> <where> <who → whom> <what>
#                             a journal line from this session (journal_add)

TASK_LIB="$(CDPATH='' cd -P -- "$(dirname "${BASH_SOURCE[0]}")/../../../lib" && pwd)"
. "$TASK_LIB/gh.sh"
. "$(dirname "${BASH_SOURCE[0]}")/journal.sh"
. "$(dirname "${BASH_SOURCE[0]}")/session.sh"

task_main() {
  git worktree list --porcelain | awk '/^worktree / { print substr($0, 10); exit }'
}

task_root() {
  printf '%s/code-review\n' "$(CDPATH='' cd -P -- "$(git rev-parse --git-common-dir)" && pwd -P)"
}

task_dir() { printf '%s/task-%s\n' "$(task_root)" "$1"; }

task_wt_dir() {
  local main
  main="$(task_main)"
  printf '%s/%s.worktrees\n' "$(dirname "$main")" "$(basename "$main")"
}

task_get() { jq -r "$2" "$(task_dir "$1")/task.json"; }

task_set() {
  local key="$1"; shift
  json_update "$(task_dir "$key")/task.json" "$@"
}

ledger_update() {
  local key="$1"; shift
  json_update "$(task_dir "$key")/ledger.json" "$@"
}

# json_update <file> <jq> [jq args…] — read-modify-write under a mkdir lock,
# through a private temp file: the watcher and the agent write the same files.
json_update() {
  local file="$1" filter="$2" tmp n=0 rc=0; shift 2
  until mkdir "$file.lock" 2>/dev/null; do
    n=$((n + 1)); [ "$n" -lt 100 ] || die 1 "Could not lock $file (stale $file.lock?)."
    sleep 0.1
  done
  tmp="$(mktemp "$file.XXXXXX")"
  if jq "$@" "$filter" "$file" > "$tmp"; then mv "$tmp" "$file"; else rc=1; rm -f "$tmp"; fi
  rmdir "$file.lock"
  return "$rc"
}

task_of() {
  local p f key
  p="$(CDPATH='' cd -P -- "$1" 2>/dev/null && pwd -P)" || return 0
  for f in "$(task_root)"/task-*/task.json; do
    [ -f "$f" ] || continue
    key="$(jq -r .key "$f")"
    jq -r --arg p "$p" --arg k "$key" '
      .units | to_entries[] | .value.worktree as $w
      | select($w != null and ($p == $w or ($p | startswith($w + "/"))))
      | "\($k)\t\(.key)"' "$f"
  done | head -n 1
}

task_lock() {
  local dir file holder="" pid="" epoch="" me mypid active="" why="" line tmp msg attach
  dir="$(task_dir "$1")"; file="$dir/lock"
  me="${CLAUDE_CODE_SESSION_ID:-shell-$PPID}"; mypid="${CLAUDE_PID:-$PPID}"
  if [ -f "$file" ]; then read -r holder pid epoch _ < "$file" || true; fi
  if [ -f "$dir/active" ]; then read -r active < "$dir/active" || true; fi
  # Another session holds it. When `active` names this session already, the
  # guard moved the task here and told it, without the pid it needs to move
  # the lock as well: the lock only follows. Otherwise find why the task may
  # move here; a live driver this session does not continue keeps it.
  if [ -n "$holder" ] && [ "$holder" != "$me" ] && [ "$active" != "$me" ]; then
    if [ -n "$pid" ] && [ "$pid" = "$mypid" ]; then why="same process"
    elif session_continues "$me" "$holder"; then why=continued
    elif [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null; then why="holder gone"
    elif [ "$active" != "$holder" ]; then why="holder not driving"
    else
      # claude attach takes the short id `claude agents` lists, not the whole one.
      case "$holder" in
        shell-*) attach="" ;;
        *) attach=" (claude attach $(journal_session "$holder") opens it when it runs in the background)" ;;
      esac
      die 9 "Task $1 is driven by another live Claude session, $holder (pid $pid). Finish it there$attach or close that session; follow.sh status $1 reads it from here."
    fi
  fi
  # The holder keeps its epoch: status's `since` is when it took the task.
  [ "$holder" = "$me" ] && [ -n "$epoch" ] || epoch="$(date +%s)"
  line="$me $mypid $epoch"
  [ "$(cat "$file" 2>/dev/null)" = "$line" ] || printf '%s\n' "$line" > "$file"
  [ -n "$why" ] || return 0
  # The task moved here: `active` comes along when it named the holder, so the
  # guard keeps enforcing in the session that drives the task now.
  if [ -n "$active" ] && [ "$active" = "$holder" ]; then
    tmp="$(mktemp "$dir/active.XXXXXX")"
    printf '%s\n' "$me" > "$tmp" && mv "$tmp" "$dir/active"
  fi
  task_journal "$1" - "session $(journal_session "$holder") → session $(journal_session "$me")" "task moved here ($why)"
  msg="Task $1 moved to this session from $(journal_session "$holder") ($why)."
  # A watcher armed before the move is a background command of the old session.
  [ ! -f "$dir/watch-task.pid" ] \
    || msg="$msg The watcher armed before the move belongs to the old session: re-arm it with follow.sh watch $1, which replaces it."
  err "$msg"
}

task_driver() {
  local dir holder="" pid="" epoch="" alive=false drives=false
  dir="$(task_dir "$1")"
  [ -f "$dir/lock" ] || { echo null; return 0; }
  read -r holder pid epoch _ < "$dir/lock" || true
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then alive=true; fi
  if [ -n "$holder" ] && [ "$(cat "$dir/active" 2>/dev/null)" = "$holder" ]; then drives=true; fi
  jq -n -c --arg s "$holder" --arg p "$pid" --arg e "$epoch" --argjson a "$alive" --argjson d "$drives" \
    '{session: $s, pid: ($p | tonumber? // null), alive: $a, drives: $d,
      since: (($e | tonumber? | strflocaltime("%Y-%m-%d %H:%M:%S")) // null)}'
}

task_journal() {
  journal_add "$(task_dir "$1")" "${CLAUDE_CODE_SESSION_ID:-shell-$PPID}" "$2" "$3" "$4"
}
