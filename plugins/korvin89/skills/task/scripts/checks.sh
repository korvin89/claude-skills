#!/usr/bin/env bash
#
# checks.sh — the task's checks (task.sh checks) in a unit's worktree, run
# once per tree: a check that passed on the tree of HEAD (git rev-parse
# HEAD^{tree}) does not run again on that tree, whichever commit carries it —
# an empty commit, a merge that brings nothing new. The builder runs it at the
# end of its step (the guard lets a korvin89:builder make exactly the call
# `bash "<scripts>/checks.sh" run <its worktree>`), push.sh before a push, the
# main session when a builder's run did not finish in time. Whoever runs it,
# the result is recorded for the others: the main session reads it with
# `state`, not from a report.
#
# The last result of each check is in the task ledger, per unit and command:
#   .check_runs[<unit>][<command>] = {tree, sha, rc, at}
# (sha: HEAD when it ran; at: local time). A check has passed on a tree only
# with rc 0 recorded on that very tree. A check's environment is part of its
# command (`PATH=… pnpm lint`), so a pass means the same whoever ran it.
#
# Usage:
#   checks.sh run <worktree>    in a clean worktree, run each recorded check
#                               whose last result is not a pass on HEAD's tree
#                               — never run, failed (on this tree too), or on
#                               another tree — in the recorded order, from the
#                               unit's worktree: bash -c "<command>", stdin
#                               /dev/null. A check that passed on this tree is
#                               named and skipped. It goes on after a failure,
#                               so one run shows every failure. The output of
#                               the checks it runs goes to
#                               <scratch>/checks-<unit>.log, emptied at the
#                               start of the run, each command headed
#                               "$ <command>"; for each failed check, its
#                               command and the last 40 lines of its own output
#                               are printed, then the log's path.
#                               Each check has a time limit,
#                               $TASK_CHECK_DEADLINE seconds (default 600). It
#                               runs in a process group of its own; past the
#                               limit the group — every process the check
#                               started (npm → run-p → eslint) — gets TERM,
#                               and KILL 5 s later. The check has then failed
#                               with rc 124, and "timed out after <n> s" ends
#                               its output in the log and on its printed line
#   checks.sh state <worktree>  JSON for HEAD's tree: {tree, clean, checks:
#                               [{command, state, sha, at}]}, `state` being
#                               passed (rc 0 on this tree), failed (rc ≠ 0 on
#                               this tree) or pending (no result on this tree;
#                               sha and at null). A dirty worktree is reported
#                               (clean: false), not refused. Reads only
#
# It takes no task lock: it only records results, and ledger writes are
# serialized (json_update). A TERM that comes during a ledger write is
# ignored, so a killed run leaves no ledger.json.lock behind. A TERM, INT or
# HUP while a check runs TERMs the check's process group before the run exits
# (143, 130, 129); after a KILL, which it cannot catch, the check's watchdog
# still stops the check at its limit.
#
# Exit codes: 0 every check passed or was skipped as passed (run), the state
#             was printed (state) · 1 git error · 4 bad usage, no checks
#             recorded (task.sh checks), or (run) TASK_CHECK_DEADLINE not a
#             whole number above 0 · 7 not the worktree of a task unit, or
#             (run) uncommitted changes · 10 a check failed or timed out (run)

set -euo pipefail
. "$(dirname "$0")/common.sh"

usage() { die 4 "Usage: checks.sh run <worktree> | state <worktree>"; }
[ $# -eq 2 ] || usage
cmd="$1"
case "$cmd" in run|state) ;; *) usage ;; esac
wt="$(CDPATH='' cd -P -- "$2" 2>/dev/null && pwd -P)" || die 4 "No such worktree: $2"
hit="$(task_of "$wt")"; [ -n "$hit" ] || die 7 "$wt is not the worktree of a task unit."
KEY="${hit%%$'\t'*}"; IDX="${hit#*$'\t'}"
# The checks run from the unit's worktree itself, also when given a dir below.
wt="$(task_get "$KEY" ".units[$IDX].worktree")"
UNIT="$(task_get "$KEY" ".units[$IDX].slug")"
LEDGER="$(task_dir "$KEY")/ledger.json"
n="$(task_get "$KEY" '.checks // [] | length')"
[ "$n" -gt 0 ] || die 4 "No checks recorded for $KEY; record the lint/test commands with: task.sh checks $KEY '<command>'…"
tree="$(git -C "$wt" rev-parse --verify --quiet 'HEAD^{tree}')" || die 1 "Could not read the tree of HEAD in $wt."
clean=true; [ -z "$(git -C "$wt" status --porcelain)" ] || clean=false

# states — the state JSON of HEAD's tree (see the header).
states() {
  jq -n -c --slurpfile t "$(task_dir "$KEY")/task.json" --slurpfile l "$LEDGER" \
    --arg u "$UNIT" --arg tree "$tree" --argjson clean "$clean" '
    {tree: $tree, clean: $clean,
     checks: [$t[0].checks[] as $c | ($l[0].check_runs[$u][$c] // null) as $r
       | if $r != null and $r.tree == $tree
         then {command: $c, state: (if $r.rc == 0 then "passed" else "failed" end), sha: $r.sha, at: $r.at}
         else {command: $c, state: "pending", sha: null, at: null} end]}'
}

case "$cmd" in
  state)
    states ;;

  run)
    limit="${TASK_CHECK_DEADLINE:-600}"; grace=5
    case "$limit" in ''|*[!0-9]*) limit=0 ;; esac
    [ "$limit" -gt 0 ] || die 4 "TASK_CHECK_DEADLINE is the time limit of one check in seconds, a whole number above 0; not '$TASK_CHECK_DEADLINE'."
    [ "$clean" = true ] || die 7 "$wt has uncommitted changes; the checks run on a commit, recorded against its tree. Commit first."
    sha="$(git -C "$wt" rev-parse HEAD)"
    before="$(states)"
    log="$(task_dir "$KEY")/checks-$UNIT.log"; : > "$log"
    logsize() { wc -c < "$log" | tr -d ' '; }

    # watchdog <pgid> — the time limit of the check whose process group is
    # <pgid>: after $limit seconds it TERMs the group (CONT wakes a stopped
    # one) and KILLs what is left $grace seconds later. Once it fires it
    # ignores TERM and returns 0; stopped before that, it dies of the TERM.
    watchdog() {
      sleep "$limit"
      trap '' TERM
      kill -TERM -- -"$1" 2>/dev/null || :; kill -CONT -- -"$1" 2>/dev/null || :
      local n=0
      while [ "$n" -lt $((grace * 5)) ] && kill -0 -- -"$1" 2>/dev/null; do sleep 0.2; n=$((n + 1)); done
      kill -KILL -- -"$1" 2>/dev/null || :
    }
    # run_check <command> — run it from the unit's worktree, its stdin
    # /dev/null, under a watchdog. Under set -m each background job gets a
    # process group of its own, so the watchdog's kill reaches every process
    # the check started (npm → run-p → eslint), not only its bash. Sets rc,
    # 124 when the watchdog fired (timed_out=true).
    check_pid=""; dog_pid=""
    run_check() {
      timed_out=false; rc=0
      set -m
      (cd "$wt" && exec bash -c "$1") </dev/null >> "$log" 2>&1 &
      check_pid=$!
      watchdog "$check_pid" </dev/null >/dev/null 2>&1 &
      dog_pid=$!
      set +m
      # 2>/dev/null: no "Terminated" notice of a killed job on our stderr.
      wait "$check_pid" 2>/dev/null || rc=$?
      kill -TERM -- -"$dog_pid" 2>/dev/null || :
      if wait "$dog_pid" 2>/dev/null; then timed_out=true; rc=124; fi
      check_pid=""; dog_pid=""
    }
    # Stopped itself (the Bash tool's limit, a kill, ^C), it stops the check
    # first: in a group of its own, the check would not get the signal.
    stop() {
      if [ -n "$check_pid" ]; then
        kill -TERM -- -"$check_pid" 2>/dev/null || :; kill -CONT -- -"$check_pid" 2>/dev/null || :
      fi
      [ -z "$dog_pid" ] || kill -TERM -- -"$dog_pid" 2>/dev/null || :
      exit "$1"
    }
    trap 'stop 143' TERM; trap 'stop 130' INT; trap 'stop 129' HUP

    ran=0; failed=0; failures=""; i=0
    while [ "$i" -lt "$n" ]; do
      c="$(jq -r ".checks[$i].command" <<<"$before")"
      if [ "$(jq -r ".checks[$i].state" <<<"$before")" = passed ]; then
        printf 'skipped %s: passed on this tree (at %s, %s)\n' "$c" \
          "$(jq -r ".checks[$i].sha[:7]" <<<"$before")" "$(jq -r ".checks[$i].at" <<<"$before")"
        i=$((i + 1)); continue
      fi
      printf '$ %s\n' "$c" >> "$log"
      from="$(logsize)"; t0="$SECONDS"
      run_check "$c"
      # The next command's heading starts on a line of its own.
      [ -z "$(tail -c 1 "$log")" ] || echo >> "$log"
      if [ "$timed_out" = true ]; then
        why="timed out after $limit s"
        printf '%s (TASK_CHECK_DEADLINE): killed, with every process it started\n' "$why" >> "$log"
      else
        why="exit $rc"
      fi
      trap '' TERM
      ledger_update "$KEY" '.check_runs[$u][$c] = {tree: $tree, sha: $sha, rc: $rc, at: $at}' \
        --arg u "$UNIT" --arg c "$c" --arg tree "$tree" --arg sha "$sha" --argjson rc "$rc" \
        --arg at "$(date +%Y-%m-%dT%H:%M:%S)"
      trap 'stop 143' TERM
      ran=$((ran + 1))
      if [ "$rc" = 0 ]; then
        printf 'passed %s (%s s)\n' "$c" "$((SECONDS - t0))"
      else
        failed=$((failed + 1))
        printf 'failed %s (%s, %s s)\n' "$c" "$why" "$((SECONDS - t0))"
        # Where its own output lies in the log: after its heading, up to here.
        failures="$failures$i $from $(logsize) $why"$'\n'
      fi
      i=$((i + 1))
    done
    if [ "$failed" -eq 0 ]; then
      printf 'all %s checks pass on tree %s (%s run, %s already passed)\n' "$n" "${tree:0:7}" "$ran" "$((n - ran))"
      exit 0
    fi
    names=""
    while read -r i from to why; do
      [ -n "$i" ] || continue
      c="$(jq -r ".checks[$i].command" <<<"$before")"
      names="$names${names:+; }$c"
      printf '\n--- failed: %s (%s); the last 40 lines of its output:\n' "$c" "$why"
      head -c "$to" "$log" | tail -c +"$((from + 1))" | tail -n 40
    done <<<"$failures"
    die 10 "$failed of $n checks failed on tree ${tree:0:7}: $names. Full log: $log"
    ;;
esac
