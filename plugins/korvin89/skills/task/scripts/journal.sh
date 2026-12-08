# journal.sh — a task's journal: one line per hand-off of work, appended to
# <scratch>/journal.log. common.sh sources it. No gh and no jq, and it works
# with macOS's stock bash 3.2 under `set -u` alone, so the guard hook can
# source it too.
#
# A line has five tab-separated fields:
#   <local time YYYY-MM-DD HH:MM:SS>  <session>  <where>  <who → whom>  <what>
# e.g.
#   2026-12-08 14:02:11	9f3a1c2e	recovery/journal	architect → critics	review a1b2c3d..e4f5a6b, 2 parts
#   session   the acting session: the first 8 characters of its id, or
#             shell-<pid> for a caller outside Claude Code
#   where     <unit>/<step>, <unit>, or - for the whole task
#   who → whom, what   who hands the work to whom, and what it is, with its
#             references (shas, ids, URLs)
#
#   journal_session <session id>   its short form, as the journal writes it
#   journal_add <scratch dir> <session id> <where> <who → whom> <what>
#                                  append one line: one printf to the file,
#                                  no lock — a line this short, appended,
#                                  lands whole. Tabs and newlines inside a
#                                  field become spaces, so a line stays one
#                                  line of five fields. Writes nothing when
#                                  the dir does not exist, and never fails its
#                                  caller: the journal tells, it does not gate

journal_session() {
  case "$1" in shell-*) printf '%s\n' "$1" ;; *) printf '%s\n' "${1:0:8}" ;; esac
}

journal_add() {
  local dir="$1" session where="${3:-}" who="${4:-}" what="${5:-}" now
  [ -d "$dir" ] || return 0
  session="$(journal_session "${2:-}")"
  where="${where//$'\t'/ }"; where="${where//$'\n'/ }"
  who="${who//$'\t'/ }"; who="${who//$'\n'/ }"
  what="${what//$'\t'/ }"; what="${what//$'\n'/ }"
  now="$(date '+%Y-%m-%d %H:%M:%S')"
  { printf '%s\t%s\t%s\t%s\t%s\n' "$now" "$session" "${where:--}" "$who" "$what" >> "$dir/journal.log"; } 2>/dev/null || true
}
