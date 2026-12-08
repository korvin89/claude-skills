#!/usr/bin/env bash
#
# follow.sh — the state of a whole task, and the watcher over its open PRs.
#
# Usage:
#   follow.sh status <key>    JSON: the task's size and approval, and one entry
#                             per unit: slug, branch, worktree, its steps and
#                             `next` (task.sh steps), exclusive checks
#                             (excl.sh due), PR, CI (ci.sh state), discussion
#                             (threads.sh scan), `manual` — the PR block's
#                             manual steps; plus the parked events; `driver` —
#                             the lock's holder: session, pid, alive, drives
#                             (`active` names it), since (when it took the
#                             task), or null; `watcher` — pid and alive of
#                             watch-task.pid, or null; `journal` — its last 10
#                             lines. The source of truth after a context
#                             compaction. It takes no lock: any session may
#                             read it, also one that does not drive the task
#   follow.sh watch <key> [--interval S] [--max-interval S] [--quiet S]
#                             watch every unit with an open PR and print one line:
#     MERGED <pr>             merged       } announced once; that PR is not
#     CLOSED <pr>             closed       } polled again
#     READY <pr>              the author moved it out of draft
#     CONFLICTS <pr>          the base conflicts
#     CI_FAILED <pr> <checks> failed checks, none of them parked on this head
#     CI_DONE <pr>            every check passed on the head (announced once per head)
#     COMMENTS <pr> <n>       n unhandled triggers — threads.sh's valid,
#                             commands, bots and ai — once they stop changing
#                             for --quiet seconds
#     AUTH … / ERROR …        as in lib/watch.sh
#     REPLACED                a newer watch of this task took over (exit 0)
#     STOPPED                 a TERM from anything else: the Bash tool's time
#                             limit, the task-stop tool, a kill (exit 0)
#   The watch runs until it has something to say; polls back off from
#   --interval (20) to --max-interval (300). One watcher per task: when
#   watch-task.pid names a live `follow.sh watch <key>` — say, the one a
#   session armed before it moved to the background, which the new session
#   cannot see — the new watcher writes its own pid to
#   watch-task.replacing.pid, sends that watcher TERM, gives it up to 5 s,
#   then KILL, and removes the mark once watch-task.pid names it. A watcher
#   sent TERM prints REPLACED while the mark names a live watcher of this task
#   other than itself, and STOPPED otherwise; a mark left by a process that
#   has ended does not count. So a watcher stopped from outside never reads as
#   taken over, which would leave the PR unwatched. It journals "- · architect
#   → watcher · armed" when it starts (", replaced <pid>" when it replaced
#   one), and "<unit> · watcher → architect · <the line>" when it prints (-
#   when the line names no unit's PR), STOPPED included; REPLACED is not
#   journaled, the new watcher's line says it.
#
# Parked events (task.sh park) stay quiet while their lift has not changed:
#   head:<sha>      the PR head
#   base:<sha>      the base branch head on GitHub (baseRefOid)
#   comment:<n>     the author's comment count on the PR (threads.sh `mine`)
#   user            never by itself: the user's word, then task.sh unpark
# Park ids: ci:<pr>:<check>, conflict:<pr>, a trigger's comment id; and with
# the lift `user` the calls to the user, which wait in `parked` of the status
# and wake nothing: question:<unit>:<step> (a step's questions in one entry;
# for a fix, the step is fix-<n>), stop:<unit>:<step>, review:<unit>:<step>,
# check:<unit>:<name> (a busy resource; a paid check skipped while the
# user was away is told, not parked), cap:<unit>:<what> (a spent retry cap:
# ci-<check>, builder-<step>, watcher), ready:<pr> (the PR is ready; READY
# or MERGED lifts it too), and
# ask:<unit>:<slug> for the other questions (env, conflict, closed, draft,
# auth, thread-<root id> — an AI thread whose finding is unclear). The
# watcher reads no `user` lift, so a call about a check, a conflict or a
# trigger is a park of its own, beside the head: or comment: park that keeps
# that event quiet — for an unclear AI thread, its root id parked on
# comment:<mine>.
#
# Exit codes: 0 ok · 1 GitHub error · 4 bad usage · 9 the task is driven by
#             another session

set -euo pipefail
. "$(dirname "$0")/common.sh"
. "$TASK_LIB/watch.sh"

usage() { die 4 "Usage: follow.sh status|watch <key> [options]"; }
[ $# -ge 2 ] || usage
cmd="$1"; KEY="$2"; shift 2
[ -f "$(task_dir "$KEY")/task.json" ] || die 4 "No task $KEY in this repository."
gh_require; gh_tmp_init; trap 'rm -rf "$GH_TMP"; watch_release' EXIT
HERE="$(dirname "$0")"
LEDGER="$(task_dir "$KEY")/ledger.json"

# open_units — "<worktree>\t<pr>" for every unit with an open PR and a worktree,
# leaving out PRs already announced as merged or closed.
open_units() {
  jq -r --slurpfile l "$LEDGER" '($l[0].ended // {}) as $e
    | .units[] | select(.pr != null and .worktree != null and .status != "done" and ($e[.pr] == null))
    | "\(.worktree)\t\(.pr)"' "$(task_dir "$KEY")/task.json"
}

# parked <id> <head> <base> — true while that event is parked and its lift holds.
parked() {
  jq -e --arg id "$1" --arg head "$2" --arg base "$3" '
    any(.parked[]; .id == $id and (
      (.lift | startswith("head:") and .[5:] == $head) or
      (.lift | startswith("base:") and .[5:] == $base)))' "$LEDGER" >/dev/null
}

# ledger_set — record an event as announced. From here on the watcher has to
# print it (a newer watcher skips what the ledger holds), so a TERM is ignored:
# this watcher ends by itself a moment later, and json_update's lock is not
# left behind half-way.
ledger_set() { trap '' TERM; ledger_update "$KEY" "$@"; }

# is_watcher <pid> — true while <pid> is a `follow.sh watch` of this task. Read
# from its command line: a pid that was reused, or a process that has ended
# and waits to be reaped, is not one.
is_watcher() {
  case "$(ps -ww -o command= -p "$1" 2>/dev/null)" in
    *"follow.sh watch $KEY"|*"follow.sh watch $KEY "*) return 0 ;;
  esac
  return 1
}

# The mark of a takeover: the pid of the watcher that is replacing the running
# one, written before it sends TERM.
MARK="$(task_dir "$KEY")/watch-task.replacing.pid"

# replace_watcher <pid file> — stop the watcher the file names, when it is one
# of this task's and still runs: mark the takeover, TERM, up to 5 s, then KILL.
# Prints its pid when it stopped one.
replace_watcher() {
  local old="" n=0
  [ ! -f "$1" ] || read -r old _ < "$1" || true
  case "$old" in ''|*[!0-9]*) return 0 ;; esac
  [ "$old" != "$$" ] && is_watcher "$old" || return 0
  printf '%s\n' "$$" > "$MARK"
  kill -TERM "$old" 2>/dev/null || return 0
  while is_watcher "$old" && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
  if is_watcher "$old"; then kill -KILL "$old" 2>/dev/null || true; fi
  printf '%s\n' "$old"
}

# mark_release — remove the mark if it still holds our pid.
mark_release() { [ "$(cat "$MARK" 2>/dev/null)" != "$$" ] || rm -f "$MARK"; }

# on_term — this watcher is sent TERM: stop the sleep, then say why on the
# stdout the session reads (fd 3; fd 1 goes to $GH_TMP/line while the loop
# runs) and exit 0. REPLACED while the mark names a live watcher of this task
# other than this one: the newer watcher journals the takeover. Otherwise
# STOPPED, journaled as this watcher's line: something outside stopped it,
# and the session arms the watcher again unless it stopped it itself.
on_term() {
  local by=""
  [ -z "$WATCH_SLEEP" ] || kill "$WATCH_SLEEP" 2>/dev/null || true
  [ ! -f "$MARK" ] || read -r by _ < "$MARK" || true
  case "$by" in ''|*[!0-9]*) by="" ;; esac
  if [ -n "$by" ] && [ "$by" != "$$" ] && is_watcher "$by"; then
    printf 'REPLACED\n' >&3
  else
    printf 'STOPPED\n' >&3
    task_journal "$KEY" - "watcher → architect" STOPPED
  fi
  exit 0
}

task_probe() {
  local wt pr ci th base head n ids fp="" waits=0 failed
  while IFS=$'\t' read -r wt pr; do
    [ -n "$wt" ] || continue
    ci="$(bash "$HERE/ci.sh" state "$wt")" || return 1
    head="$(jq -r .head <<<"$ci")"; base="$(jq -r '.base // ""' <<<"$ci")"
    case "$(jq -r .state <<<"$ci")" in
      MERGED|CLOSED)
        ledger_set '.ended = ((.ended // {}) + {($pr): $s})' --arg pr "$pr" --arg s "$(jq -r .state <<<"$ci")"
        printf 'NOW\t%s %s\n' "$(jq -r .state <<<"$ci")" "$pr"; return 0 ;;
    esac
    if [ "$(jq -r .draft <<<"$ci")" = false ] && ! jq -e --arg pr "$pr" 'any(.ready[]?; . == $pr)' "$LEDGER" >/dev/null; then
      ledger_set '.ready = ((.ready // []) + [$pr])' --arg pr "$pr"
      printf 'NOW\tREADY %s\n' "$pr"; return 0
    fi
    if [ "$(jq -r .mergeable <<<"$ci")" = CONFLICTING ] && ! parked "conflict:$pr" "$head" "$base"; then
      printf 'NOW\tCONFLICTS %s\n' "$pr"; return 0
    fi
    failed="$(jq -r '.summary.failed[]' <<<"$ci" | while IFS= read -r c; do
                parked "ci:$pr:$c" "$head" "$base" || printf '%s,' "$c"; done)"
    if [ -n "$failed" ]; then
      printf 'NOW\tCI_FAILED %s %s\n' "$pr" "${failed%,}"; return 0
    fi
    if jq -e '.summary.green' <<<"$ci" >/dev/null \
       && ! jq -e --arg pr "$pr" --arg h "$head" '(.ci_done // {})[$pr] == $h' "$LEDGER" >/dev/null; then
      ledger_set '.ci_done = ((.ci_done // {}) + {($pr): $h})' --arg pr "$pr" --arg h "$head"
      printf 'NOW\tCI_DONE %s\n' "$pr"; return 0
    fi
    th="$(bash "$HERE/threads.sh" scan "$wt")" || return 1
    # Triggers parked on the head or the base stay quiet (comment: lifts are
    # handled by threads.sh itself).
    ids="$(jq -r '(.valid + .commands + .bots + .ai)[].id' <<<"$th" | while IFS= read -r id; do
             parked "$id" "$head" "$base" || printf '%s\n' "$id"; done)"
    n="$(printf '%s' "$ids" | grep -c . || true)"
    if [ "$n" -gt 0 ]; then
      waits=$((waits + n))
      fp="$fp$(printf '%s' "$ids" | tr '\n' ',')"
      WAIT_PR="$pr"
    fi
  done < <(open_units)
  [ "$waits" -eq 0 ] || printf 'WAIT\t%s\tCOMMENTS %s %s\n' "$fp" "$WAIT_PR" "$waits"
}

case "$cmd" in
  status)
    [ $# -eq 0 ] || usage
    units="[]"
    while IFS= read -r u; do
      wt="$(jq -r '.worktree // empty' <<<"$u")"; pr="$(jq -r '.pr // empty' <<<"$u")"
      if [ -n "$wt" ] && [ -n "$pr" ]; then
        ci="$(bash "$HERE/ci.sh" state "$wt" 2>/dev/null || echo null)"
        th="$(bash "$HERE/threads.sh" scan "$wt" 2>/dev/null || echo null)"
        st="$(bash "$HERE/pr.sh" steps "$wt" 2>/dev/null || echo null)"
      else
        ci=null; th=null; st=null
      fi
      ex=null
      if [ -n "$wt" ] && [ -d "$wt" ]; then ex="$(bash "$HERE/excl.sh" due "$wt" 2>/dev/null || echo null)"; fi
      units="$(jq -c --argjson u "$u" --argjson ci "$ci" --argjson th "$th" --argjson st "$st" --argjson ex "$ex" \
        '. + [$u + {exclusive: $ex, ci: $ci, discussion: $th, manual: $st}]' <<<"$units")"
    done < <(bash "$HERE/task.sh" steps "$KEY" | jq -c '.units[]')
    # Who drives the task, its watcher, the journal's tail — all read, nothing
    # taken.
    dir="$(task_dir "$KEY")"; watcher=null; journal="[]"
    if [ -f "$dir/watch-task.pid" ]; then
      read -r wpid _ < "$dir/watch-task.pid" || true
      alive=false; if [ -n "${wpid:-}" ] && kill -0 "$wpid" 2>/dev/null; then alive=true; fi
      watcher="$(jq -n -c --arg p "${wpid:-}" --argjson a "$alive" '{pid: ($p | tonumber? // null), alive: $a}')"
    fi
    if [ -f "$dir/journal.log" ]; then
      journal="$(tail -n 10 "$dir/journal.log" | jq -R -s -c 'split("\n") | map(select(length > 0))')"
    fi
    jq -n --argjson t "$(cat "$dir/task.json")" --argjson units "$units" --argjson l "$(cat "$LEDGER")" \
      --argjson driver "$(task_driver "$KEY")" --argjson watcher "$watcher" --argjson journal "$journal" \
      '{key: $t.key, source: $t.source, base: $t.base, size: ($t.size // null), approved: ($t.approved // null),
        checks: $t.checks, units: $units, parked: $l.parked, driver: $driver, watcher: $watcher, journal: $journal}' ;;

  watch)
    WATCH_INTERVAL=20; WATCH_MAX_INTERVAL=300
    while [ $# -gt 0 ]; do
      case "$1" in
        --interval)     WATCH_INTERVAL="${2:-}" ;;
        --max-interval) WATCH_MAX_INTERVAL="${2:-}" ;;
        --quiet)        WATCH_QUIET="${2:-}" ;;
        *)              usage ;;
      esac
      case "${2:-}" in ''|*[!0-9]*) die 4 "$1 needs a whole number of seconds." ;; esac
      shift 2
    done
    task_lock "$KEY"
    # A newer watcher of this task, or anything else, stops this one with
    # TERM; the trap is set before the pid file names this process.
    exec 3>&1; trap on_term TERM
    trap 'rm -rf "$GH_TMP"; watch_release; mark_release' EXIT
    prev="$(replace_watcher "$(task_dir "$KEY")/watch-task.pid")"
    watch_pid "$(task_dir "$KEY")/watch-task.pid"
    mark_release
    WAIT_PR=""
    task_journal "$KEY" - "architect → watcher" "armed${prev:+, replaced $prev}"
    # The line goes through a file, so the journal gets it too.
    rc=0
    watch_loop task_probe > "$GH_TMP/line" || rc=$?
    # The line is decided: a TERM from here on would cut it or its journal
    # line short, and the watcher ends in a moment anyway.
    trap '' TERM
    cat "$GH_TMP/line"
    line="$(head -n 1 "$GH_TMP/line")"
    if [ -n "$line" ]; then
      read -r _ word _ <<<"$line" || true
      task_journal "$KEY" "$(jq -r --arg pr "${word:-}" 'first(.units[] | select(.pr != null and .pr == $pr) | .slug) // "-"' \
        "$(task_dir "$KEY")/task.json")" "watcher → architect" "$line"
    fi
    exit "$rc" ;;

  *) usage ;;
esac
