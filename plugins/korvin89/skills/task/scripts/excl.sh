#!/usr/bin/env bash
#
# excl.sh — the exclusive checks of a task unit: checks that cannot run beside
# others and so cannot live in push.sh — they open the application's window,
# spend money, or need a resource the user may be using. Only the main session
# runs them, one at a time on the whole machine.
#
# They are declared in AGENTS.md of the base branch, read from origin/<base>
# (the branch itself can't change them), under a "## Exclusive checks" heading:
#
#   Worktree setup: `make native-deps`
#
#   - `e2e`: `npm run e2e`
#     - paths: `src/ui/**`, `e2e/**`
#     - free: `! pgrep -x Simulator`
#     - spends: the simulator; opens its window
#     - money: yes
#
# A top-level bullet that starts with a backtick is a check: its name, then
# its command. Its sub-bullets:
#   paths   globs of the files it covers (`*` crosses directories; a directory
#           covers what is under it). None: it covers every change
#   free    the precondition: a command that exits non-zero while the resource
#           is busy. None: always free
#   spends  what a run costs, for the user to read
#   money   yes — it spends money: never run while the user is away;
#           unattended — it spends money and may run without the user
# "Worktree setup:" is a command wt.sh bootstrap runs in a new worktree after
# installing dependencies.
#
# Usage:
#   excl.sh list <worktree>          the section as JSON: {setup, checks}
#   excl.sh due <worktree> [<step>]  the checks whose paths the unit (or that
#                                    step) changed, as JSON, each with `state`:
#                                    passed (it passed, and nothing under its
#                                    paths changed since), failed, or pending
#                                    (never run, or its paths changed since);
#                                    `log`, and `steps` — the unit's steps that
#                                    touched its paths
#   excl.sh run <worktree> <name> [--away]
#                                    run one check at HEAD in the worktree:
#                                    take the machine-wide lock, test the
#                                    precondition, run the command with its
#                                    output in <scratch>/excl-<unit>-<name>.log,
#                                    record the result in the task ledger.
#                                    --away: the user is not there. It writes
#                                    one journal line, "<unit> · architect →
#                                    check · <name>: passed", failed, busy
#                                    (exit 12) or skipped (exit 13)
#
# The lock is the file ${XDG_STATE_HOME:-~/.local/state}/korvin89/exclusive.lock
# ("<pid> <task>/<unit>/<check>"), held for the length of one run; one left by
# a dead process is taken over. A busy
# resource is never freed by the script: that takes the user's word.
#
# Exit codes: 0 ok, the check passed · 4 bad usage, or no such check · 7 not a
#             task worktree, or uncommitted changes · 10 the check failed (its
#             output tail is printed) · 12 busy: the precondition failed, or
#             another exclusive check is running · 13 it spends money and the
#             user is away

set -euo pipefail
. "$(dirname "$0")/common.sh"

usage() { die 4 "Usage: excl.sh list <worktree> | due <worktree> [<step>] | run <worktree> <name> [--away]"; }
[ $# -ge 2 ] || usage
cmd="$1"; shift
wt="$(CDPATH='' cd -P -- "$1" 2>/dev/null && pwd -P)" || die 4 "No such worktree: $1"
shift
hit="$(task_of "$wt")"; [ -n "$hit" ] || die 7 "$wt is not the worktree of a task unit."
KEY="${hit%%$'\t'*}"; IDX="${hit#*$'\t'}"
UNIT="$(task_get "$KEY" ".units[$IDX].slug")"
BASE="$(task_get "$KEY" .base)"
LEDGER="$(task_dir "$KEY")/ledger.json"

# section — the "## Exclusive checks" section of origin/<base>:AGENTS.md as JSON.
section() {
  { git -C "$wt" show "origin/$BASE:AGENTS.md" 2>/dev/null || true; } | awk '
    function strip(s) {
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", s)
      if (s ~ /^`.*`$/) s = substr(s, 2, length(s) - 2)
      return s
    }
    /^## / { on = ($0 ~ /^## Exclusive checks[[:space:]]*$/); next }
    !on { next }
    /^Worktree setup:/ { v = $0; sub(/^Worktree setup:/, "", v); print "setup\t" strip(v); next }
    /^[-*] +`/ {
      line = $0; sub(/^[-*] +/, "", line); i = index(line, ":")
      if (i > 1) print "check\t" strip(substr(line, 1, i - 1)) "\t" strip(substr(line, i + 1))
      next
    }
    /^[[:space:]]+[-*] / {
      line = $0; sub(/^[[:space:]]+[-*] +/, "", line); i = index(line, ":")
      if (i > 1) print "field\t" strip(substr(line, 1, i - 1)) "\t" strip(substr(line, i + 1))
    }' | jq -R -s -c '
      split("\n") | map(select(length > 0) | split("\t"))
      | reduce .[] as $l ({setup: null, checks: []};
          ((.checks | length) - 1) as $i
          | if $l[0] == "setup" then .setup = $l[1]
            elif $l[0] == "check" then
              .checks += [{name: $l[1], command: ($l[2] // ""), paths: [], free: null, spends: null, money: "no"}]
            elif $l[0] == "field" and $i >= 0 then
              ($l[1] | ascii_downcase) as $k | ($l[2] // "") as $v
              | if $k == "paths" then .checks[$i].paths = ($v | split(",") | map(gsub("^[\\s`]+|[\\s`]+$"; "")) | map(select(length > 0)))
                elif $k == "free" or $k == "spends" then .checks[$i][$k] = $v
                elif $k == "money" then .checks[$i].money = ($v | ascii_downcase | gsub("[^a-z].*$"; ""))
                else . end
            else . end)'
}

# covers <check-json> — reads file names on stdin, succeeds when one of them is
# under the check's paths.
covers() {
  local globs f g
  globs="$(jq -r '.paths[]' <<<"$1")"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    [ -n "$globs" ] || return 0
    while IFS= read -r g; do
      # shellcheck disable=SC2254
      case "$f" in $g|${g%/}/*) return 0 ;; esac
    done <<<"$globs"
  done
  return 1
}

changed() { git -C "$wt" diff --name-only "$1" "$2" 2>/dev/null || true; }

case "$cmd" in
  list)
    [ $# -eq 0 ] || usage
    section ;;

  due)
    [ $# -le 1 ] || usage
    step="${1:-}"
    if [ -n "$step" ]; then
      range="$(task_get "$KEY" ".units[$IDX].steps // [] | map(select(.slug == \"$step\"))[0] | select(. != null and .base != null) | \"\(.base) \(if .status == \"done\" then .head else \"HEAD\" end)\"")"
      [ -n "$range" ] || die 4 "No started step $step in unit $UNIT."
    else
      range="$(git -C "$wt" merge-base HEAD "origin/$BASE" 2>/dev/null || git -C "$wt" rev-parse HEAD) HEAD"
    fi
    # shellcheck disable=SC2086
    files="$(changed $range)"
    out="[]"
    while IFS= read -r c; do
      [ -n "$c" ] || continue
      covers "$c" <<<"$files" || continue
      name="$(jq -r .name <<<"$c")"
      rec="$(jq -c --arg id "$UNIT/$name" '(.exclusive // {})[$id] // null' "$LEDGER")"
      state=pending
      if [ "$rec" != null ]; then
        sha="$(jq -r .sha <<<"$rec")"
        if git -C "$wt" merge-base --is-ancestor "$sha" HEAD 2>/dev/null && ! covers "$c" <<<"$(changed "$sha" HEAD)"; then
          if [ "$(jq -r .rc <<<"$rec")" = 0 ]; then state=passed; else state=failed; fi
        fi
      fi
      steps="$(task_get "$KEY" ".units[$IDX].steps // [] | .[] | select(.base != null) | \"\(.slug) \(.base) \(if .status == \"done\" then .head else \"HEAD\" end)\"" \
        | while read -r slug from to; do
            if covers "$c" <<<"$(changed "$from" "$to")"; then printf '%s\n' "$slug"; fi
          done \
        | jq -R -s -c 'split("\n") | map(select(length > 0))')"
      out="$(jq -c --argjson c "$c" --arg state "$state" --argjson rec "$rec" --argjson steps "$steps" \
        '. + [$c + {state: $state, sha: ($rec.sha // null), log: ($rec.log // null), steps: $steps}]' <<<"$out")"
    done < <(section | jq -c '.checks[]')
    printf '%s\n' "$out" ;;

  run)
    [ $# -ge 1 ] || usage
    name="$1"; shift; away=no
    case "${1:-}" in --away) away=yes ;; "") ;; *) usage ;; esac
    c="$(section | jq -c --arg n "$name" '[.checks[] | select(.name == $n)][0] // empty')"
    [ -n "$c" ] || die 4 "No exclusive check $name in AGENTS.md of origin/$BASE."
    command="$(jq -r .command <<<"$c")"; free="$(jq -r '.free // empty' <<<"$c")"
    [ -n "$command" ] || die 4 "The exclusive check $name has no command."
    # ran <result> — the run's journal line; busy <message> — it and exit 12.
    ran() { task_journal "$KEY" "$UNIT" "architect → check" "$name: $1"; }
    busy() { ran busy; die 12 "$1"; }
    if [ "$away" = yes ] && [ "$(jq -r .money <<<"$c")" = yes ]; then
      ran skipped
      die 13 "$name spends money ($(jq -r '.spends // "see AGENTS.md"' <<<"$c")): it waits for the user."
    fi
    [ -z "$(git -C "$wt" status --porcelain)" ] || die 7 "$wt has uncommitted changes; an exclusive check runs at a commit."
    task_lock "$KEY"

    lock="${XDG_STATE_HOME:-$HOME/.local/state}/korvin89/exclusive.lock"
    mkdir -p "$(dirname "$lock")"
    # Created only if absent (noclobber), with its owner in the same write.
    take() { ( set -o noclobber; printf '%s %s\n' "$$" "$KEY/$UNIT/$name" > "$lock" ) 2>/dev/null; }
    if ! take; then
      pid=""; who=""
      read -r pid who < "$lock" 2>/dev/null || true
      # No owner yet: another run is taking it right now.
      [ -n "$pid" ] || busy "Another exclusive check has just started on this machine; $name waits."
      if kill -0 "$pid" 2>/dev/null; then
        busy "Another exclusive check is running on this machine ($who, pid $pid); $name waits."
      fi
      rm -f "$lock"
      take || busy "Another exclusive check has just started on this machine; $name waits."
    fi
    trap 'rm -f "$lock"' EXIT

    if [ -n "$free" ] && ! (cd "$wt" && bash -c "$free") >/dev/null 2>&1; then
      busy "The resource $name needs is busy (\`$free\` failed); it is freed only by the user's word."
    fi
    log="$(task_dir "$KEY")/excl-$UNIT-$(printf '%s' "$name" | tr -c 'A-Za-z0-9._-' '_').log"
    sha="$(git -C "$wt" rev-parse HEAD)"
    printf '$ %s\n' "$command" > "$log"
    rc=0
    (cd "$wt" && bash -c "$command") >> "$log" 2>&1 || rc=$?
    ledger_update "$KEY" '.exclusive = ((.exclusive // {}) + {($id): {sha: $sha, rc: $rc, at: $at, log: $log}})' \
      --arg id "$UNIT/$name" --arg sha "$sha" --argjson rc "$rc" --arg at "$(date +%Y-%m-%dT%H:%M:%S)" --arg log "$log"
    if [ "$rc" != 0 ]; then
      ran failed
      tail -n 40 "$log"
      die 10 "Exclusive check $name failed with exit $rc at $sha. Full log: $log"
    fi
    ran passed
    printf 'passed %s at %s; log: %s\n' "$name" "$sha" "$log" ;;

  *) usage ;;
esac
