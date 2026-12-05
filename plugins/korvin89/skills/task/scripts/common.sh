# common.sh — task state shared by the task scripts. Source it after
# `set -euo pipefail`; it sources the plugin's lib/gh.sh as well.
#
# A task keeps its state in <git-common-dir>/code-review/task-<key>/:
#   task.json    the task: source, repository, base branch, size, plan
#                approval, check commands and its units (one per PR: slug,
#                branch, worktree, PR URL, …), each with its steps (slug, stop,
#                status, the commits it spans, pass, review rounds) and its
#                fixes outside the steps (id, status building / done). A step
#                and a fix record their builder session: `session`, `short`,
#                and the earlier ones in `sessions`; and the marks of its
#                waiter: `continued` (epoch s of the last spawn, sent or
#                resume), `reported`, `worked`, `prompted`, `promptedAt`,
#                `busyAt`, `told` (peer.sh)
#   brief.md     the task text as given or read from its source, the user's
#                decisions, what was chosen without them, verified facts
#   plan.md      the plan: size, units, steps
#   ledger.json  handled and parked events, comment ids already seen, results
#                of exclusive checks
#   journal.md   one line per hand-off, "<UTC time> <text>" (task.sh log)
#   report-<unit>-<step>.md, report-<unit>-fix-<n>.md
#                a builder's report on a step, or on a fix outside the steps
#   review-<unit>-<step>.diff
#                the diff of a step's current pass (task.sh step diff)
#   critic-<unit>-<step>-p<pass>-r<round>-<a|b>.md
#                a critic's report on a review round of a step's pass
#   eval-<side>.md
#                a design evaluator's report
#   plan-critic-r<round>.md
#                the plan critic's report on a round; it, the evaluators' and
#                the critics' reports are written with task.sh put
#   excl-<unit>-<check>.log, checks.log
#                output of an exclusive check (excl.sh), of push.sh's checks
#   lock         "<session id> <claude pid> <epoch>" of the session driving it
#                (task.sh unlock frees it)
#   watch-task.pid, wait.pid
#                the pid of a running follow.sh watch, of a running peer.sh
#                wait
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
#                             (CLAUDE_CODE_SESSION_ID); exit 9 when another
#                             session holds it and its Claude process (CLAUDE_PID)
#                             is still alive
#   task_unlock <key>         drop that lock when this session or this Claude
#                             process holds it, or its holder's process is
#                             dead; exit 9 when another live session holds it
#   task_builder_refuse <key> [<name>]
#                             exit 7 when this is a builder session
#                             (CLAUDE_CODE_AGENT korvin89:builder) that a step
#                             or fix of task <key> records, now or earlier:
#                             the registry and the scratch are the architect's,
#                             whichever copy of the scripts runs. <name> is the
#                             file task.sh put writes: the session's own report
#                             passes. task_lock, task_unlock, task_set and
#                             ledger_update run it, and so every script before
#                             it writes the registry; task.sh runs it for each
#                             subcommand that writes. A builder session no step
#                             or fix of <key> records (one testing the scripts
#                             in a throwaway repository) is not concerned

TASK_LIB="$(CDPATH='' cd -P -- "$(dirname "${BASH_SOURCE[0]}")/../../../lib" && pwd)"
. "$TASK_LIB/gh.sh"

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
  task_builder_refuse "$key"
  json_update "$(task_dir "$key")/task.json" "$@"
}

ledger_update() {
  local key="$1"; shift
  task_builder_refuse "$key"
  json_update "$(task_dir "$key")/ledger.json" "$@"
}

task_builder_refuse() {
  [ "${CLAUDE_CODE_AGENT:-}" = korvin89:builder ] || return 0
  local file sid="${CLAUDE_CODE_SESSION_ID:-}" own arch=""
  file="$(task_dir "$1")/task.json"
  { [ -n "$sid" ] && [ -f "$file" ]; } || return 0
  own="$(jq -r --arg s "$sid" '
      def mine: .session == $s or any((.sessions // [])[]; .session == $s);
      .units[] | .slug as $u
      | ((.steps // [])[] | select(mine) | "report-\($u)-\(.slug).md"),
        ((.fixes // [])[] | select(mine) | "report-\($u)-fix-\(.id).md")' "$file")" || return 0
  [ -n "$own" ] || return 0
  if [ -n "${2:-}" ] && printf '%s\n' "$own" | grep -Fxq -- "$2"; then return 0; fi
  read -r arch _ 2>/dev/null < "$(task_dir "$1")/lock" || true
  die 7 "This builder session is recorded in task $1, whose registry and scratch are the architect's${arch:+ (session $arch)}: it writes nothing there but its own report ($(printf '%s' "$own" | tr '\n' ' ')), put with the command its brief gives. Tell the architect the rest in that report."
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

# lock_refuse_if_held <file> <key> — exit 9 (die) when the lock in <file> is
# held by another session whose Claude process is alive; return otherwise. The
# same Claude process (e.g. after /clear gave it a new session id) is still us.
# The file may vanish under us (task.sh unlock): then nobody holds it.
lock_refuse_if_held() {
  local holder="" pid=""
  [ -f "$1" ] || return 0
  read -r holder pid _ 2>/dev/null < "$1" || true
  if [ "$holder" != "${CLAUDE_CODE_SESSION_ID:-shell-$PPID}" ] && [ -n "$pid" ] \
     && [ "$pid" != "${CLAUDE_PID:-$PPID}" ] && kill -0 "$pid" 2>/dev/null; then
    die 9 "Task $2 is driven by another Claude session (pid $pid). Finish it there, or close that session."
  fi
}

task_lock() {
  local file
  task_builder_refuse "$1"
  file="$(task_dir "$1")/lock"
  lock_refuse_if_held "$file" "$1"
  printf '%s %s %s\n' "${CLAUDE_CODE_SESSION_ID:-shell-$PPID}" "${CLAUDE_PID:-$PPID}" "$(date +%s)" > "$file"
}

task_unlock() {
  local file
  task_builder_refuse "$1"
  file="$(task_dir "$1")/lock"
  lock_refuse_if_held "$file" "$1"
  rm -f "$file"
}
