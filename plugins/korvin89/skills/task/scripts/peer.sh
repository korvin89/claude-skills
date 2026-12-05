#!/usr/bin/env bash
#
# peer.sh — the builders of a task as sessions of their own. The architect
# (the task skill's main session) starts each builder as a background session,
# `claude --bg --agent korvin89:builder` in its unit's worktree, follows it
# with a waiter, continues it with a file, and removes it after the unit's
# push. A builder is named by <unit> <step>, or by <unit> --fix <n> for a fix
# outside the steps; its session is <key>/<unit>/<step> (<key>/<unit>/fix-<n>)
# in `claude agents`, and the registry records it on its step or fix
# (task.sh step agent / fix agent).
#
# Two builders never write in one worktree: the registry builds one step or
# fix of a unit at a time (task.sh step build, fix start), and spawn, sent and
# resume refuse while a session — current or earlier — of another step or fix
# of the unit still `building` is alive. "Alive" is listed by claude agents
# --json --all with a pid or a status.
#
# Usage:
#   peer.sh spawn <key> <unit> <step|--fix n> <prompt-file>
#       start a builder, in an active task, on a step or fix that is
#       `building`, while no session of the unit's building steps and fixes is
#       alive (an idle builder of an attested step or a done fix does not
#       count). The prompt is the file, then the lines
#         architect: <this session's name in claude agents --json, or its short id>
#         report: bash "<this dir>/task.sh" put <key> report-<unit>-<step|fix-n>.md
#       Runs, from the unit's worktree <wt>:
#         claude --bg --agent korvin89:builder --name <key>/<unit>/<step|fix-n>
#           --permission-mode acceptEdits --settings <json> [--plugin-dir <root>]
#           -- "<prompt>"
#       The settings allow with no prompt: the builder's git as the guard holds
#       it — git -C <wt> [--no-pager] <subcommand>, one rule per subcommand of
#       the guard's PEER_GIT, and branch in its read forms (PEER_BRANCH) —
#       each check command of the task (as it is, and with arguments), the
#       report command above, the builder's own scripts — bash <wt>/<file>
#       and bash <config dir>/jobs/<id>/tmp/<file>, as the rules
#       Bash(bash <wt>/*) and Bash(bash <config dir>/jobs/*/tmp/*) with
#       <config dir> ${CLAUDE_CONFIG_DIR:-~/.claude} as given and, when it
#       differs, resolved (a path with a space quoted: Bash(bash "<path>/*)),
#       no other bash form — and Read of the scratch (Read, Grep, Glob:
#       brief, plan, findings). They deny the git options of the guard's list
#       that a rule can match exactly — --output on diff, log, show,
#       range-diff, shortlog, rev-list; --unsafe-paths, --directory,
#       --build-fake-ancestor on apply (grep -O is left to the guard, which
#       gives a reason) — and accept messages from other sessions
#       (crossSessionInbound). <root> is this plugin, passed unless it
#       is an installed copy (under ${CLAUDE_CONFIG_DIR:-~/.claude}/plugins/).
#       Records the session — its id read from claude agents --json, polled up
#       to 30 s — and `continued`; prints its short id. A session it started
#       and cannot record (no id in time, claude's error after the start, no
#       short id printed, the registry refusing) is stopped and removed, found
#       by its name when claude printed no short id
#   peer.sh sent <key> <unit> <step|--fix n>
#       record `continued`: run it right before SendMessage `Continue: <path>`
#       to the builder. Refused when its session is not alive (peer.sh resume
#       it), or another session of the unit's building steps and fixes is.
#       Prints its session name
#   peer.sh resume <key> <unit> <step|--fix n> <file>
#       continue a builder whose session is not alive, in an active task, from
#       its worktree:
#         claude --resume <session id> --bg <spawn's flags> -- "Continue: <file>"
#       <file> is in the task's scratch. Refused while a session of the unit's
#       building steps and fixes is alive, and within 60 s of `continued`
#       unless the waiter has seen the session work since then. Records
#       `continued` before it starts. When claude starts a copy (a `note:`
#       line, or another short id), the copy is recorded as the builder; a copy
#       whose id cannot be read is found by its name, stopped and removed.
#       Prints the short id
#   peer.sh state <key> [<unit> <step|--fix n>]
#       JSON, one entry per step or fix with a recorded builder session: unit,
#       step or fix (the other null), name, short, sessionId, alive, state,
#       status, waitingFor (from claude agents --json --all; null when not
#       listed), report (its path), reportMtime (epoch s, null without one),
#       continued, reported. With a builder named: its entry, or null. Takes
#       no lock
#   peer.sh wait <key> [--interval S]
#       the waiter, for a background Bash call; one per task, "<pid> <session
#       id>" in <scratch>/wait.pid. A waiter that another session left running
#       is ended (this session holds the task's lock, so that one is gone),
#       and this one takes its place; a second one of this session is
#       refused. It watches the builders whose step or fix is `building`,
#       while the task is active (its `active` file exists): polls
#       claude agents --json --all and the reports, the gap backing off from
#       --interval (5) to 60 s — kept at --interval while a builder waits on a
#       prompt already told — prints one line and exits:
#     REPORT <unit> <step|fix-n> <DONE|QUESTIONS|BLOCKED|MALFORMED> <path>
#                     the report was written at or after `continued`, is not
#                     the one last given, and the session is not busy. The
#                     status is from its first line, "# <unit>/<step|fix-n>:
#                     <STATUS>"; MALFORMED when that line is anything else
#     PROMPT <unit> <step|fix-n> <short> <waitingFor>
#                     the session waits on what only the user can answer, by
#                     attaching: a permission prompt, a sandbox request, a
#                     dialog, …; once per session and waitingFor, and again
#                     once the waiter has seen it busy since that PROMPT,
#                     after a continuation since it, or as a reminder when the
#                     same wait has lasted 10 minutes
#     IDLE <unit> <step|fix-n> <short>
#                     done and not busy, or idle, with no new report. A
#                     builder the guard never let write puts no report and
#                     ends with the line `BLOCKED unassigned`: it shows as
#                     IDLE (claude logs <short> has the line)
#     GONE <unit> <step|fix-n> <short>
#                     failed, stopped, no longer listed, or its process gone
#                     before it was done — seen so on two polls in a row, as
#                     the supervisor may restart it — with no new report
#     NONE            nothing to watch: no builder session on a step or fix
#                     being built, or the task is not active
#   REPORT wins over the others, PROMPT over IDLE and GONE. A REPORT, IDLE or
#   GONE answers the continuation: IDLE and GONE come once per continuation,
#   and only once the waiter has seen the session working since `continued`,
#   or 60 s after it — a session that has not picked up its continuation yet
#   is neither. Five failed polls in a row print ERROR <message> (lib/watch.sh)
#   peer.sh stop <key> [<unit>] [--waiter]
#   peer.sh stop <key> --waiter-only
#       --waiter first ends a running peer.sh wait of the task, so that it
#       gives no GONE for a builder being paused; then claude stop the task's
#       (or the unit's) builder sessions that are running, current and
#       earlier; their conversations stay. --waiter-only ends the waiter alone
#   peer.sh rm <key> <unit>
#   peer.sh rm <key> --all
#       every builder session the unit (or the task) records, current and
#       earlier, that claude agents still lists: claude stop the running ones,
#       then claude rm each; then list again. A session claude refuses or
#       keeps (e.g. its worktree has unpushed commits) is printed as `not
#       removed` and left. Never touches a worktree or the registry; takes no
#       lock
#
# The waiter's marks live on the step's or fix's record in task.json
# (common.sh): `continued` (epoch s of the last spawn, sent or resume),
# `reported` (the mtime of the report last given), `worked` (when the waiter
# first saw the session working since `continued`), `prompted` ("<session id>
# <waitingFor>" last given) and `promptedAt`, `busyAt` (when it was seen busy
# after a PROMPT), `lost` (the `continued` during which a poll saw its process
# gone before it was done) and `told` (the `continued` that a REPORT, IDLE or
# GONE answered).
#
# spawn, sent, resume, wait and stop take the task's lock; a builder session
# of the task gets exit 7 from every subcommand but state (common.sh,
# task_builder_refuse).
#
# Exit codes: 0 ok · 1 claude failed: no session id in 30 s, sessions not
#             listed, a copy with no id, or the waiter's ERROR; a refusal of
#             the registry after the start passes its own code · 2 not a git
#             repo · 3 claude missing · 4 bad usage · 6 jq missing · 7
#             refused: the task not active, the step or fix not `building` or
#             without a builder session, another session of the unit alive,
#             the builder alive (resume) or not (sent), continued less than
#             60 s ago (resume), a waiter of this session already running, or
#             a builder session of the task · 9 the task is driven by another
#             session · 10 claude refused to start the session (an untrusted
#             workspace, no such agent, no short id printed; its message is
#             printed) · 11 claude cannot resume the session: spawn a new one

set -euo pipefail
. "$(dirname "$0")/common.sh"
. "$TASK_LIB/watch.sh"

usage() { die 4 "Usage: peer.sh spawn|sent|resume|state|wait|stop|rm <key> … (see the header)"; }
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die 2 "Not inside a git repository."
command -v jq >/dev/null 2>&1 || die 6 "jq is required but was not found. Install it: $JQ_DOCS"
[ $# -ge 2 ] || usage
cmd="$1"; KEY="$2"; shift 2
DIR="$(task_dir "$KEY")"; FILE="$DIR/task.json"
[ -f "$FILE" ] || die 4 "No task $KEY in this repository."
case "$cmd" in state) ;; *) task_builder_refuse "$KEY" ;; esac
HERE="$(dirname "$0")"
HERE_ABS="$(CDPATH='' cd -- "$HERE" && pwd)"

claude_require() {
  command -v claude >/dev/null 2>&1 || die 3 "Claude Code (claude) is required to run builder sessions but was not found."
}

# agents_json — the sessions claude knows of, finished ones too, as a JSON array.
agents_json() {
  local out
  out="$(deadline claude agents --json --all 2>/dev/null)" || return 1
  jq -e 'type == "array"' <<<"$out" >/dev/null 2>&1 || return 1
  printf '%s\n' "$out"
}

agents_or_die() { AGENTS="$(agents_json)" || die 1 "Could not list sessions: claude agents --json --all failed."; }

# target <unit> <step> | <unit> --fix <n> — sets UNIT, ID, KIND (step | fix),
# FIELD (steps | fixes), KEYF (slug | id), LABEL (<step> | fix-<n>), NAME, NARGS
# (words taken).
target() {
  [ $# -ge 2 ] || usage
  UNIT="$1"
  case "$UNIT" in ""|*[!a-z0-9-]*) die 4 "A unit slug is lower-case letters, digits and dashes: $UNIT" ;; esac
  if [ "$2" = --fix ]; then
    [ $# -ge 3 ] || usage
    ID="$3"; KIND=fix; FIELD=fixes; KEYF=id; LABEL="fix-$3"; NARGS=3
    case "$ID" in ""|*[!A-Za-z0-9._-]*) die 4 "A fix id is letters, digits, dots, underscores and dashes: $ID" ;; esac
  else
    ID="$2"; KIND=step; FIELD=steps; KEYF=slug; LABEL="$2"; NARGS=2
    case "$ID" in ""|*[!a-z0-9-]*) die 4 "A step slug is lower-case letters, digits and dashes: $ID" ;; esac
  fi
  NAME="$KEY/$UNIT/$LABEL"
}

# load — after target: REC, the step's or fix's record; WT, its unit's worktree.
load() {
  jq -e --arg u "$UNIT" 'any(.units[]; .slug == $u)' "$FILE" >/dev/null || die 4 "No unit $UNIT in task $KEY."
  REC="$(jq -c --arg u "$UNIT" --arg f "$FIELD" --arg k "$KEYF" --arg n "$ID" \
           'first(.units[] | select(.slug == $u) | (.[$f] // [])[] | select(.[$k] == $n)) // empty' "$FILE")"
  [ -n "$REC" ] || die 4 "No $KIND $ID in unit $UNIT of task $KEY."
  WT="$(jq -r --arg u "$UNIT" 'first(.units[] | select(.slug == $u) | .worktree // empty) // empty' "$FILE")"
}

field() { jq -r --arg f "$1" '.[$f] // empty' <<<"$REC"; }

# mark <jq> [jq args…] — rewrite the target's record through a jq filter.
mark() {
  local f="$1"; shift
  task_set "$KEY" "(.units[] | select(.slug == \$pu) | .[\$pf][]? | select(.[\$pk] == \$pn)) |= ($f)" \
    --arg pu "$UNIT" --arg pf "$FIELD" --arg pk "$KEYF" --arg pn "$ID" "$@"
}

building_or_die() {
  local st; st="$(field status)"
  [ "$st" = building ] || die 7 "The $KIND $ID of unit $UNIT is ${st:-unknown}, not building: no builder works on it."
}

active_or_die() {
  [ -f "$DIR/active" ] || die 7 "Task $KEY is not active (paused or stopped): builders run only in an active task. task.sh activate $KEY first."
}

worktree_or_die() {
  { [ -n "$WT" ] && [ -d "$WT" ]; } || die 7 "Unit $UNIT has no worktree yet: wt.sh create or wt.sh adopt."
}

# unit_live — the sessions, current or earlier, recorded on a step or fix of
# $UNIT that is `building`, that are alive in $AGENTS: "self\t<name>\t<short>"
# for the target's current session, "other\t…" for the rest.
unit_live() {
  jq -r --arg u "$UNIT" --arg k "$KEY" --arg f "$FIELD" --arg n "$ID" --argjson a "$AGENTS" '
    def alive($s; $sh): any($a[]; ((.sessionId != null and .sessionId == $s) or (.id != null and .id == $sh))
                                  and (.pid != null or .status != null));
    .units[] | select(.slug == $u)
    | ((.steps // [])[] | {r: ., f: "steps", me: (.slug == $n), l: .slug}),
      ((.fixes // [])[] | {r: ., f: "fixes", me: (.id == $n), l: "fix-\(.id)"})
    | select(.r.status == "building") | (.f == $f and .me) as $mine | .l as $l
    | ([{session: .r.session, short: .r.short, cur: true}] + ((.r.sessions // []) | map(. + {cur: false})))[]
    | select(.session != null and alive(.session; .short // ""))
    | "\(if $mine and .cur then "self" else "other" end)\t\($k)/\($u)/\($l)\t\(.short // .session)"' "$FILE"
}

# live_names <live> [self|other|all] — "<name> (<short>), …" of those lines.
live_names() {
  printf '%s\n' "$1" | awk -F '\t' -v w="${2:-all}" 'NF >= 3 && (w == "all" || $1 == w) { printf "%s%s (%s)", (n++ ? ", " : ""), $2, $3 }'
}

# live_shorts <live> [self|other|all] — their short ids, space-separated.
live_shorts() {
  printf '%s\n' "$1" | awk -F '\t' -v w="${2:-all}" 'NF >= 3 && (w == "all" || $1 == w) { printf "%s%s", (n++ ? " " : ""), $3 }'
}

# others_or_die <live> — exit 7 when another session of the unit is alive.
others_or_die() {
  local o
  o="$(live_names "$1" other)"
  [ -z "$o" ] || die 7 "Another session of unit $UNIT's work still being built is alive: $o. A unit has one builder at a time: wait for it, or stop just that session with claude stop $(live_shorts "$1" other)."
}

mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"; }

# short_of <output> — the short id from claude's "backgrounded · <id> · <name>".
short_of() {
  printf '%s\n' "$1" | sed -n 's/^[[:space:]]*backgrounded[^0-9A-Za-z]*\([0-9A-Za-z]\{1,\}\).*/\1/p' | head -n 1
}

# plain <output> — without colours and carriage returns.
plain() { printf '%s\n' "$1" | sed "s/$(printf '\033')\[[0-9;]*[A-Za-z]//g" | tr -d '\r'; }

# poll <jq> [jq args…] — run the jq filter on claude agents --json --all until
# it prints something, up to 30 s; print it.
poll() {
  local end out
  end=$(( $(date +%s) + 30 ))
  while :; do
    out="$(agents_json 2>/dev/null | jq -r "$@" 2>/dev/null || true)"
    [ -z "$out" ] || { printf '%s\n' "$out"; return 0; }
    [ "$(date +%s)" -lt "$end" ] || return 1
    sleep 1
  done
}

# sid_of <short> — the full session id of a short id, polled up to 30 s.
sid_of() { poll --arg s "$1" 'first(.[] | select(.id == $s) | .sessionId // empty) // empty'; }

# named_since <t0> [<session id>] — the short ids of sessions named $NAME,
# other than <session id>, started at or after <t0> - 5 s (epoch s); polled up
# to 30 s until there is one.
named_since() {
  poll --arg n "$NAME" --arg s "${2:-}" --argjson t "$(( ($1 - 5) * 1000 ))" \
    '[.[] | select(.name == $n and .sessionId != $s and (.startedAt // 0) >= $t and .id != null) | .id] | join(" ")'
}

# discard <short> — stop and remove a session nothing will record.
discard() {
  claude stop "$1" >/dev/null 2>&1 || true
  claude rm "$1" >/dev/null 2>&1 || true
}

# record_session <session id> <short> — the registry's step agent / fix agent.
record_session() {
  bash "$HERE/task.sh" "$KIND" agent "$KEY" "$UNIT" "$ID" "$1" "$2" >/dev/null
}

report_cmd() { printf 'bash "%s/task.sh" put %s report-%s-%s.md' "$HERE_ABS" "$KEY" "$UNIT" "$LABEL"; }

# settings — the builder's --settings JSON (see the header).
settings() {
  local subs flags w np sub flag c rep cfg real allow=() deny=() scripts=()
  subs="$(sed -n "s/^PEER_GIT='\([^']*\)'\$/\1/p" "$HERE/guard.sh")"
  flags="$(sed -n "s/^PEER_BRANCH='\([^']*\)'\$/\1/p" "$HERE/guard.sh")"
  { [ -n "$subs" ] && [ -n "$flags" ]; } || die 1 "Could not read the builder's git allowlist (PEER_GIT, PEER_BRANCH) from $HERE/guard.sh."
  w="$WT"; case "$w" in *[[:space:]]*) w="\"$w\"" ;; esac
  set -f
  for np in "" "--no-pager "; do
    for sub in $(printf '%s' "$subs" | tr '|' ' '); do
      allow+=("Bash(git -C $w $np$sub)" "Bash(git -C $w $np$sub *)")
    done
    allow+=("Bash(git -C $w ${np}branch)")
    for flag in $(printf '%s' "$flags" | tr -d ','); do
      allow+=("Bash(git -C $w ${np}branch $flag)")
      case "$flag" in --list|--contains|--merged|--no-merged) allow+=("Bash(git -C $w ${np}branch $flag *)") ;; esac
    done
    for sub in diff log show range-diff shortlog rev-list; do deny+=("Bash(git -C $w $np$sub *--outp*)"); done
    deny+=("Bash(git -C $w ${np}apply *--uns*)" "Bash(git -C $w ${np}apply *--d*)" "Bash(git -C $w ${np}apply *--bu*)")
  done
  set +f
  while IFS= read -r c; do
    [ -z "$c" ] || allow+=("Bash($c)" "Bash($c *)")
  done < <(jq -r '.checks[]?' "$FILE")
  rep="$(report_cmd)"
  allow+=("Bash($rep)" "Bash($rep *)" "Read(/$DIR/**)")
  # The builder's own scripts (tests against a throwaway repository): bash
  # <file> with the file in its worktree or in its job dir's tmp/ — the job id
  # is not known before the launch; the config dir as given and, when it
  # differs, resolved ($CLAUDE_JOB_DIR may hold either). A path with a space
  # is quoted: unquoted, bash would run its first word.
  cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  real="$(CDPATH='' cd -P -- "$cfg" 2>/dev/null && pwd -P || printf '%s' "$cfg")"
  scripts=("$WT/*" "$cfg/jobs/*/tmp/*")
  [ "$real" = "$cfg" ] || scripts+=("$real/jobs/*/tmp/*")
  for c in "${scripts[@]}"; do
    case "$c" in *[[:space:]]*) allow+=("Bash(bash \"$c)") ;; *) allow+=("Bash(bash $c)") ;; esac
  done
  jq -n -c --argjson deny "$(jq -n -c '$ARGS.positional' --args "${deny[@]}")" \
    '{permissions: {allow: $ARGS.positional, deny: $deny}, crossSessionInbound: "accept"}' --args "${allow[@]}"
}

# launch_flags — FLAGS: what spawn and resume pass to claude besides --bg.
launch_flags() {
  local json root cfg
  json="$(settings)" || exit 1
  FLAGS=(--agent korvin89:builder --name "$NAME" --permission-mode acceptEdits --settings "$json")
  root="$(CDPATH='' cd -P -- "$HERE/../../.." && pwd -P)"
  cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  cfg="$(CDPATH='' cd -P -- "$cfg" 2>/dev/null && pwd -P || printf '%s' "$cfg")"
  case "$root/" in "$cfg/plugins/"*) ;; *) FLAGS+=(--plugin-dir "$root") ;; esac
}

# builders_json <agents json> — one entry per step or fix with a recorded
# session: the state fields, and for the waiter `building`, `listed` and its
# marks.
builders_json() {
  local mt
  mt="$(jq -r --arg d "$DIR" '.units[] | .slug as $u
          | ((.steps // [])[] | select(.session != null) | "\($d)/report-\($u)-\(.slug).md"),
            ((.fixes // [])[] | select(.session != null) | "\($d)/report-\($u)-fix-\(.id).md")' "$FILE" \
        | while IFS= read -r p; do [ ! -f "$p" ] || printf '%s\t%s\n' "$p" "$(mtime "$p")"; done \
        | jq -R -s -c 'split("\n") | map(select(. != "") | split("\t") | {(.[0]): (.[1] | tonumber)}) | add // {}')"
  jq -c --arg d "$DIR" --arg k "$KEY" --argjson a "$1" --argjson mt "$mt" '
    def entry($s; $sh): first($a[] | select((.sessionId != null and .sessionId == $s) or (.id != null and .id == $sh))) // null;
    def one($u; $step; $fix; $label):
      entry(.session; .short) as $e | "\($d)/report-\($u)-\($label).md" as $r
      | {unit: $u, step: $step, fix: $fix, name: "\($k)/\($u)/\($label)", short, sessionId: .session,
         alive: ($e != null and ($e.pid != null or $e.status != null)),
         state: ($e.state // null), status: ($e.status // null), waitingFor: ($e.waitingFor // null),
         report: $r, reportMtime: ($mt[$r] // null), continued: (.continued // null), reported: (.reported // null),
         building: (.status == "building"), listed: ($e != null), worked: (.worked // null),
         prompted: (.prompted // null), promptedAt: (.promptedAt // null), busyAt: (.busyAt // null),
         lost: (.lost // null), told: (.told // null)};
    [.units[] | .slug as $u
     | ((.steps // [])[] | select(.session != null) | one($u; .slug; null; .slug)),
       ((.fixes // [])[] | select(.session != null) | one($u; null; .id; "fix-\(.id)"))]' "$FILE"
}

# sessions_of [<unit>] — "<session id>\t<short>\t<name>" of every builder
# session the task (or the unit) records, current and earlier.
sessions_of() {
  jq -r --arg u "${1:-}" --arg k "$KEY" '.units[] | select($u == "" or .slug == $u) | .slug as $us
    | ((.steps // [])[] | {r: ., l: .slug}), ((.fixes // [])[] | {r: ., l: "fix-\(.id)"})
    | .l as $l | ([{session: .r.session, short: .r.short}] + (.r.sessions // []))[]
    | select(.session != null) | [.session, (.short // ""), "\($k)/\($us)/\($l)"] | join("\t")' "$FILE" \
    | awk -F '\t' '!seen[$1]++'
}

# listed <agents json> <session id> <short> — that session's entry, or nothing.
listed() {
  jq -c --arg s "$2" --arg sh "$3" \
    'first(.[] | select((.sessionId != null and .sessionId == $s) or (.id != null and .id == $sh))) // empty' <<<"$1"
}

# is_waiter <pid> — that process runs and is the peer.sh wait of this task.
is_waiter() {
  [ -n "$1" ] && kill -0 "$1" 2>/dev/null && ps -p "$1" -o command= 2>/dev/null | grep -Eq "peer\.sh wait $KEY( |\$)"
}

# waiter_of — "<pid> <session id>" of the waiter in wait.pid (the session
# empty for a file of one field), or nothing.
waiter_of() { head -n 1 "$DIR/wait.pid" 2>/dev/null || true; }

# wait_release — remove wait.pid when it still names this process.
wait_release() {
  local p _s
  read -r p _s 2>/dev/null < "$DIR/wait.pid" || return 0
  [ "$p" != "$$" ] || rm -f "$DIR/wait.pid"
}

# end_waiter — end a running peer.sh wait of the task.
end_waiter() {
  local p _s
  read -r p _s <<<"$(waiter_of)"
  if is_waiter "$p"; then
    kill "$p" 2>/dev/null || true
    printf 'stopped the waiter (pid %s)\n' "$p"
  fi
  rm -f "$DIR/wait.pid"
}

# probe_target <unit> <step> <fix> — target, for a row of the waiter.
probe_target() {
  if [ -n "$2" ]; then target "$1" "$2"; else target "$1" --fix "$3"; fi
}

# peer_probe — one poll of the waiter (lib/watch.sh): NOW <line>, HOT, or nothing.
peer_probe() {
  local agents rows now u step fix label sid short alive st status wf rep mt cont repd worked prompted pat bat lost told listed out hot=no
  [ -f "$DIR/active" ] && jq -e 'any(.units[]; any(((.steps // []) + (.fixes // []))[]; .status == "building" and .session != null))' "$FILE" >/dev/null \
    || { printf 'NOW\tNONE\n'; return 0; }
  agents="$(agents_json)" || { err "Could not list sessions: claude agents --json --all failed."; return 1; }
  rows="$(builders_json "$agents" | jq -r '.[] | select(.building)
            | [.unit, (.step // ""), (.fix // ""), (if .step != null then .step else "fix-\(.fix)" end), .sessionId, (.short // ""),
               .alive, .state, .status, .waitingFor, .report, .reportMtime, (.continued // 0), .reported, (.worked // 0),
               .prompted, (.promptedAt // 0), (.busyAt // 0), .lost, (.told // ""), .listed]
            | map(if . == null then "" else tostring end) | join("\u001f")')" || return 1
  now="$(date +%s)"
  # The marks first: seen working since the continuation; seen busy since a PROMPT.
  while IFS=$'\037' read -r u step fix label sid short alive st status wf rep mt cont repd worked prompted pat bat lost told listed; do
    [ -n "$u" ] || continue
    probe_target "$u" "$step" "$fix"
    if [ "$alive" = true ] && { [ "$status" = busy ] || [ "$st" = working ]; } && [ "$worked" -lt "$cont" ]; then
      mark '.worked = $t' --argjson t "$now" || return 1
    fi
    if [ "$alive" = true ] && [ "$status" = busy ] && [ -n "$prompted" ] && [ "$bat" -le "$pat" ]; then
      mark '.busyAt = $t' --argjson t "$now" || return 1
    fi
    # Its process gone before it was done: the supervisor may restart it, so
    # GONE waits for a second poll that sees the same.
    if [ "$listed" = true ] && [ "$alive" != true ] && [ "$st" != done ] && [ "$st" != failed ] && [ "$st" != stopped ]; then
      [ "$lost" = "$cont" ] || { mark '.lost = $c' --argjson c "$cont" || return 1; }
    elif [ -n "$lost" ]; then
      mark '.lost = null' || return 1
    fi
  done <<<"$rows"
  # A session marked above is busy or working: no PROMPT or IDLE reads those
  # marks in this poll.
  while IFS=$'\037' read -r u step fix label sid short alive st status wf rep mt cont repd worked prompted pat bat lost told listed; do
    [ -n "$u" ] && [ -n "$mt" ] && [ "$status" != busy ] && [ "$mt" -ge "$cont" ] && [ "$mt" != "$repd" ] || continue
    probe_target "$u" "$step" "$fix"
    out="$(head -n 1 "$rep" | tr -d '\r' | sed 's/[[:space:]]*$//')"
    case "$out" in
      "# $u/$label: DONE"|"# $u/$label: QUESTIONS"|"# $u/$label: BLOCKED") out="${out##*: }" ;;
      *) out=MALFORMED ;;
    esac
    mark '.reported = $m | .told = $c' --argjson m "$mt" --argjson c "$cont" || return 1
    printf 'NOW\tREPORT %s %s %s %s\n' "$u" "$label" "$out" "$rep"; return 0
  done <<<"$rows"
  while IFS=$'\037' read -r u step fix label sid short alive st status wf rep mt cont repd worked prompted pat bat lost told listed; do
    [ -n "$u" ] && [ "$alive" = true ] && [ "$status" = waiting ] || continue
    wf="${wf:-unknown}"
    # Told already: again once it was seen busy since, after a continuation
    # since, or as a reminder after 10 minutes; until then, keep the first gap.
    if [ "$prompted" = "$sid $wf" ] && [ "$bat" -le "$pat" ] && [ "$cont" -le "$pat" ] && [ $((now - pat)) -lt 600 ]; then
      hot=yes; continue
    fi
    probe_target "$u" "$step" "$fix"
    mark '.prompted = $p | .promptedAt = $t' --arg p "$sid $wf" --argjson t "$now" || return 1
    printf 'NOW\tPROMPT %s %s %s %s\n' "$u" "$label" "$short" "$wf"; return 0
  done <<<"$rows"
  while IFS=$'\037' read -r u step fix label sid short alive st status wf rep mt cont repd worked prompted pat bat lost told listed; do
    [ -n "$u" ] && [ "$told" != "$cont" ] || continue
    # Not before it has picked up its continuation, or a minute has passed.
    [ "$worked" -ge "$cont" ] || [ $((now - cont)) -ge 60 ] || continue
    if [ "$listed" != true ] || [ "$st" = failed ] || [ "$st" = stopped ]; then
      out=GONE
    elif [ "$alive" != true ] && [ "$st" != done ]; then
      # The first poll to see its process gone marked it above: not yet.
      [ "$lost" = "$cont" ] || continue
      out=GONE
    elif { [ "$st" = done ] && [ "$status" != busy ]; } || { [ "$status" = idle ] && [ "$st" != working ]; }; then
      out=IDLE
    else
      continue
    fi
    probe_target "$u" "$step" "$fix"
    mark '.told = $c' --argjson c "$cont" || return 1
    printf 'NOW\t%s %s %s %s\n' "$out" "$u" "$label" "$short"; return 0
  done <<<"$rows"
  [ "$hot" = no ] || printf 'HOT\n'
}

case "$cmd" in
  spawn)
    target "$@"; shift "$NARGS"
    [ $# -eq 1 ] || usage
    [ -s "$1" ] || die 4 "No prompt in $1: put the builder's brief into the scratch first."
    prompt="$(cat "$1")"
    claude_require
    task_lock "$KEY"
    load
    building_or_die
    active_or_die
    worktree_or_die
    agents_or_die
    live="$(unit_live)"
    [ -z "$live" ] || die 7 "A session of unit $UNIT's work still being built is alive: $(live_names "$live"). A unit has one builder at a time: continue it (peer.sh sent and SendMessage), wait for it, or stop just that session with claude stop $(live_shorts "$live")."
    sid="${CLAUDE_CODE_SESSION_ID:-}"
    arch="$(jq -r --arg s "$sid" 'first(.[] | select($s != "" and .sessionId == $s) | .name // .id // empty) // empty' <<<"$AGENTS")"
    [ -n "$arch" ] || arch="${sid:0:8}"
    [ -n "$arch" ] || arch="the session driving task $KEY"
    launch_flags
    t0="$(date +%s)"; rc=0
    out="$(cd "$WT" && claude --bg "${FLAGS[@]}" -- "$prompt"$'\n\n'"architect: $arch"$'\n'"report: $(report_cmd)" 2>&1)" || rc=$?
    out="$(plain "$out")"
    short="$(short_of "$out")"
    if printf '%s\n' "$out" | grep -qi 'no agent named'; then
      [ -z "$short" ] || discard "$short"
      err "$out"; die 10 "claude did not start the builder: the agent korvin89:builder was not found.${short:+ Session $short was stopped and removed.}"
    fi
    if [ "$rc" -ne 0 ]; then
      [ -z "$short" ] || discard "$short"
      err "$out"; die 10 "claude did not start the builder session (exit $rc).${short:+ Session $short, which it printed, was stopped and removed.}"
    fi
    if [ -z "$short" ]; then
      found="$(named_since "$t0")" || found=""
      for x in $found; do discard "$x"; done
      err "$out"
      die 10 "claude printed no backgrounded line with a short id; $([ -n "$found" ] && echo "the session it started, found by its name, was stopped and removed: $found" || echo "no session named $NAME was found"). Nothing is recorded."
    fi
    err "$out"
    sid="$(sid_of "$short")" || {
      discard "$short"
      die 1 "Session $short did not show its session id in claude agents --json within 30 s; it was stopped and removed, and nothing is recorded."
    }
    rc=0; record_session "$sid" "$short" || rc=$?
    [ "$rc" -eq 0 ] || { discard "$short"; die "$rc" "The registry did not record session $short on $NAME (task.sh exit $rc); it was stopped and removed."; }
    mark '.continued = $t' --argjson t "$(date +%s)"
    printf '%s\n' "$short" ;;

  sent)
    target "$@"; shift "$NARGS"
    [ $# -eq 0 ] || usage
    claude_require
    task_lock "$KEY"
    load
    building_or_die
    [ -n "$(field session)" ] || die 7 "No builder session is recorded on $NAME: peer.sh spawn."
    agents_or_die
    live="$(unit_live)"
    others_or_die "$live"
    printf '%s\n' "$live" | grep -q '^self' \
      || die 7 "$NAME ($(field short)) is not alive, so a message would not reach it: peer.sh resume $KEY $UNIT $([ "$KIND" = step ] && echo "$ID" || echo "--fix $ID") <file>."
    mark '.continued = $t' --argjson t "$(date +%s)"
    printf '%s\n' "$NAME" ;;

  resume)
    target "$@"; shift "$NARGS"
    [ $# -eq 1 ] || usage
    f="$1"
    [ -f "$f" ] || die 4 "No file $f to continue with."
    f="$(CDPATH='' cd -P -- "$(dirname "$f")" && pwd -P)/$(basename "$f")"
    [ "$(dirname "$f")" = "$DIR" ] || die 4 "$f is not in the task's scratch ($DIR): a builder acts only on a Continue: there."
    claude_require
    task_lock "$KEY"
    load
    building_or_die
    active_or_die
    sid="$(field session)"; short="$(field short)"
    [ -n "$sid" ] || die 7 "No builder session is recorded on $NAME: peer.sh spawn."
    worktree_or_die
    agents_or_die
    live="$(unit_live)"
    ! printf '%s\n' "$live" | grep -q '^self' || die 7 "$NAME ($short) is alive: peer.sh sent, then SendMessage Continue: $f to it."
    others_or_die "$live"
    cont="$(field continued)"; worked="$(field worked)"
    if [ -n "$cont" ] && [ $(( $(date +%s) - cont )) -lt 60 ] && ! [ "${worked:-0}" -ge "$cont" ]; then
      die 7 "$NAME was continued $(( $(date +%s) - cont )) s ago and has not been seen working since: it may not have picked it up yet. Try again after 60 s."
    fi
    mark '.continued = $t' --argjson t "$(date +%s)"
    launch_flags
    t0="$(date +%s)"; rc=0
    out="$(cd "$WT" && claude --resume "$sid" --bg "${FLAGS[@]}" -- "Continue: $f" 2>&1)" || rc=$?
    out="$(plain "$out")"
    new="$(short_of "$out")"
    if printf '%s\n' "$out" | grep -qi 'no agent named'; then
      [ -z "$new" ] || [ "$new" = "$short" ] || discard "$new"
      err "$out"; die 11 "claude could not resume $NAME ($short): the agent korvin89:builder was not found. Spawn a new builder once it is."
    fi
    [ "$rc" -eq 0 ] || { err "$out"; die 11 "claude could not resume $NAME ($short; exit $rc): spawn a new builder."; }
    err "$out"
    if printf '%s\n' "$out" | grep -qi '^[[:space:]]*note:' || { [ -n "$new" ] && [ "$new" != "$short" ]; }; then
      if [ -z "$new" ]; then
        # A copy, and no id printed for it: find it by its name, and remove it.
        found="$(named_since "$t0" "$sid")" || found=""
        for x in $found; do discard "$x"; done
        die 1 "claude started a copy of $NAME but printed no short id for it; $([ -n "$found" ] && echo "found by its name and removed: $found" || echo "it was not found in claude agents --json"). Nothing is recorded."
      fi
      nsid="$(sid_of "$new")" || {
        discard "$new"
        die 1 "The copy $new did not show its session id in claude agents --json within 30 s; it was stopped and removed, and nothing is recorded."
      }
      rc=0; record_session "$nsid" "$new" || rc=$?
      [ "$rc" -eq 0 ] || { discard "$new"; die "$rc" "The registry did not record the copy $new of $NAME (task.sh exit $rc); it was stopped and removed."; }
      short="$new"
    fi
    printf '%s\n' "$short" ;;

  state)
    claude_require
    agents_or_die
    all="$(builders_json "$AGENTS" | jq -c 'map(del(.building, .listed, .worked, .prompted, .promptedAt, .busyAt, .lost, .told))')"
    if [ $# -eq 0 ]; then
      printf '%s\n' "$all"
    else
      target "$@"; shift "$NARGS"
      [ $# -eq 0 ] || usage
      load
      jq -c --arg u "$UNIT" --arg n "$ID" --arg f "$FIELD" \
        'first(.[] | select(.unit == $u and (if $f == "steps" then .step else .fix end) == $n)) // null' <<<"$all"
    fi ;;

  wait)
    WATCH_INTERVAL=5
    while [ $# -gt 0 ]; do
      case "$1" in
        --interval) WATCH_INTERVAL="${2:-}" ;;
        *) usage ;;
      esac
      case "${2:-}" in ''|*[!0-9]*|0) die 4 "$1 needs a whole number of seconds." ;; esac
      shift 2
    done
    WATCH_MAX_INTERVAL=60
    claude_require
    task_lock "$KEY"
    me="${CLAUDE_CODE_SESSION_ID:-shell-$PPID}"
    read -r p psid <<<"$(waiter_of)"
    if is_waiter "${p:-}"; then
      [ "${psid:-}" != "$me" ] \
        || die 7 "A waiter of task $KEY already runs in this session (pid $p): its line will wake you. To end it alone: peer.sh stop $KEY --waiter-only."
      # It holds the task's lock, so the session that left this one is gone.
      kill "$p" 2>/dev/null || true
      err "Ended the waiter of task $KEY that session ${psid:-unknown} left running (pid $p); this one takes its place."
    fi
    gh_tmp_init; trap 'rm -rf "$GH_TMP"; wait_release' EXIT
    printf '%s %s\n' "$$" "$me" > "$DIR/wait.pid"
    watch_loop peer_probe ;;

  stop)
    unit=""; waiter=no
    while [ $# -gt 0 ]; do
      case "$1" in
        --waiter) [ "$waiter" = no ] || usage; waiter=yes ;;
        --waiter-only) [ "$waiter" = no ] || usage; waiter=only ;;
        -*) usage ;;
        *) [ -z "$unit" ] || usage; unit="$1"
           jq -e --arg u "$unit" 'any(.units[]; .slug == $u)' "$FILE" >/dev/null || die 4 "No unit $unit in task $KEY." ;;
      esac
      shift
    done
    [ "$waiter" != only ] || [ -z "$unit" ] || usage
    [ "$waiter" = only ] || claude_require
    task_lock "$KEY"
    # The waiter first: a builder stopped under it would read as GONE.
    [ "$waiter" = no ] || end_waiter
    [ "$waiter" != only ] || exit 0
    agents_or_die
    while IFS=$'\t' read -r sid short name; do
      [ -n "$sid" ] || continue
      e="$(listed "$AGENTS" "$sid" "$short")"
      [ -n "$e" ] && jq -e '.pid != null or .status != null' <<<"$e" >/dev/null || continue
      [ -n "$short" ] || short="$(jq -r '.id // empty' <<<"$e")"
      if o="$(claude stop "$short" 2>&1)"; then printf 'stopped %s (%s)\n' "$short" "$name"
      else printf 'not stopped %s (%s): %s\n' "$short" "$name" "$(plain "$o" | tail -n 1)"; fi
    done < <(sessions_of "$unit") ;;

  rm)
    [ $# -eq 1 ] || usage
    case "$1" in
      --all) unit="" ;;
      *) unit="$1"; jq -e --arg u "$unit" 'any(.units[]; .slug == $u)' "$FILE" >/dev/null || die 4 "No unit $unit in task $KEY." ;;
    esac
    claude_require
    agents="$(agents_json)" || { agents=""; err "claude agents --json failed: trying every recorded session."; }
    # The sessions still listed (every recorded one when the list failed).
    S_ID=(); S_SHORT=(); S_NAME=(); S_RUN=()
    while IFS=$'\t' read -r sid short name; do
      [ -n "$sid" ] || continue
      run=yes
      if [ -n "$agents" ]; then
        e="$(listed "$agents" "$sid" "$short")"
        [ -n "$e" ] || continue
        [ -n "$short" ] || short="$(jq -r '.id // empty' <<<"$e")"
        jq -e '.pid != null or .status != null' <<<"$e" >/dev/null || run=no
      fi
      [ -n "$short" ] || short="${sid:0:8}"
      S_ID+=("$sid"); S_SHORT+=("$short"); S_NAME+=("$name"); S_RUN+=("$run")
    done < <(sessions_of "$unit")
    [ "${#S_ID[@]}" -gt 0 ] || exit 0
    # Stop every running one first, then remove them.
    i=0
    while [ "$i" -lt "${#S_ID[@]}" ]; do
      [ "${S_RUN[$i]}" = no ] || claude stop "${S_SHORT[$i]}" >/dev/null 2>&1 || true
      i=$((i + 1))
    done
    S_RC=(); S_OUT=()
    i=0
    while [ "$i" -lt "${#S_ID[@]}" ]; do
      rc=0; o="$(claude rm "${S_SHORT[$i]}" 2>&1)" || rc=$?
      S_RC+=("$rc"); S_OUT+=("$(plain "$o" | tr '\n' ' ' | sed 's/[[:space:]]*$//')")
      i=$((i + 1))
    done
    # claude may keep a session and still exit 0: what is still listed stays.
    after="$(agents_json)" || after=""
    i=0
    while [ "$i" -lt "${#S_ID[@]}" ]; do
      msg="${S_OUT[$i]}"
      if [ "${S_RC[$i]}" -ne 0 ]; then
        printf 'not removed %s (%s): %s\n' "${S_SHORT[$i]}" "${S_NAME[$i]}" "${msg:-claude rm exit ${S_RC[$i]}}"
      elif [ -n "$after" ] && [ -n "$(listed "$after" "${S_ID[$i]}" "${S_SHORT[$i]}")" ]; then
        printf 'not removed %s (%s): still listed after claude rm%s\n' "${S_SHORT[$i]}" "${S_NAME[$i]}" "${msg:+ ($msg)}"
      else
        printf 'removed %s (%s)\n' "${S_SHORT[$i]}" "${S_NAME[$i]}"
      fi
      i=$((i + 1))
    done ;;

  *) usage ;;
esac
