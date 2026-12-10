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
#                               unit's worktree: bash -c "<command>". A check
#                               that passed on this tree is named and skipped.
#                               It goes on after a failure, so one run shows
#                               every failure. The output of the checks it runs
#                               goes to <scratch>/checks-<unit>.log, emptied at
#                               the start of the run, each command headed
#                               "$ <command>"; for each failed check, its
#                               command and the last 40 lines of its own output
#                               are printed, then the log's path
#   checks.sh state <worktree>  JSON for HEAD's tree: {tree, clean, checks:
#                               [{command, state, sha, at}]}, `state` being
#                               passed (rc 0 on this tree), failed (rc ≠ 0 on
#                               this tree) or pending (no result on this tree;
#                               sha and at null). A dirty worktree is reported
#                               (clean: false), not refused. Reads only
#
# It takes no task lock: it only records results, and ledger writes are
# serialized (json_update). A TERM that comes during a ledger write is
# ignored, so a killed run leaves no ledger.json.lock behind.
#
# Exit codes: 0 every check passed or was skipped as passed (run), the state
#             was printed (state) · 1 git error · 4 bad usage, or no checks
#             recorded (task.sh checks) · 7 not the worktree of a task unit,
#             or (run) uncommitted changes · 10 a check failed (run)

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
    [ "$clean" = true ] || die 7 "$wt has uncommitted changes; the checks run on a commit, recorded against its tree. Commit first."
    sha="$(git -C "$wt" rev-parse HEAD)"
    before="$(states)"
    log="$(task_dir "$KEY")/checks-$UNIT.log"; : > "$log"
    logsize() { wc -c < "$log" | tr -d ' '; }
    ran=0; failed=0; failures=""; i=0
    while [ "$i" -lt "$n" ]; do
      c="$(jq -r ".checks[$i].command" <<<"$before")"
      if [ "$(jq -r ".checks[$i].state" <<<"$before")" = passed ]; then
        printf 'skipped %s: passed on this tree (at %s, %s)\n' "$c" \
          "$(jq -r ".checks[$i].sha[:7]" <<<"$before")" "$(jq -r ".checks[$i].at" <<<"$before")"
        i=$((i + 1)); continue
      fi
      printf '$ %s\n' "$c" >> "$log"
      from="$(logsize)"; t0="$SECONDS"; rc=0
      (cd "$wt" && bash -c "$c") >> "$log" 2>&1 || rc=$?
      # The next command's heading starts on a line of its own.
      [ -z "$(tail -c 1 "$log")" ] || echo >> "$log"
      trap '' TERM
      ledger_update "$KEY" '.check_runs[$u][$c] = {tree: $tree, sha: $sha, rc: $rc, at: $at}' \
        --arg u "$UNIT" --arg c "$c" --arg tree "$tree" --arg sha "$sha" --argjson rc "$rc" \
        --arg at "$(date +%Y-%m-%dT%H:%M:%S)"
      trap - TERM
      ran=$((ran + 1))
      if [ "$rc" = 0 ]; then
        printf 'passed %s (%s s)\n' "$c" "$((SECONDS - t0))"
      else
        failed=$((failed + 1))
        printf 'failed %s (exit %s, %s s)\n' "$c" "$rc" "$((SECONDS - t0))"
        # Where its own output lies in the log: after its heading, up to here.
        failures="$failures$i $rc $from $(logsize)"$'\n'
      fi
      i=$((i + 1))
    done
    if [ "$failed" -eq 0 ]; then
      printf 'all %s checks pass on tree %s (%s run, %s already passed)\n' "$n" "${tree:0:7}" "$ran" "$((n - ran))"
      exit 0
    fi
    names=""
    while read -r i rc from to; do
      [ -n "$i" ] || continue
      c="$(jq -r ".checks[$i].command" <<<"$before")"
      names="$names${names:+; }$c"
      printf '\n--- failed: %s (exit %s); the last 40 lines of its output:\n' "$c" "$rc"
      head -c "$to" "$log" | tail -c +"$((from + 1))" | tail -n 40
    done <<<"$failures"
    die 10 "$failed of $n checks failed on tree ${tree:0:7}: $names. Full log: $log"
    ;;
esac
