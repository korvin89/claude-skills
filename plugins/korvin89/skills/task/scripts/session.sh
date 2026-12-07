# session.sh — whether one Claude Code session continues another: the proof
# that lets a task follow a session that moved to the background. common.sh
# and guard.sh source it. No gh and no jq, and it works with macOS's stock
# bash 3.2 under `set -u` alone, so the guard hook can source it too.
#
# When a session moves to the background (/bg, or ← on an empty prompt), the
# work goes on in a new session with a new id, and Claude Code writes into the
# OLD session's transcript one record
#   {"type":"continued-in","timestamp":…,"sessionId":"<old>","continuedInSessionId":"<new>"}
# /fork writes none: a fork is a new session, not this one. A session moved
# more than once leaves a chain of such records. Transcripts are
# <config>/projects/<project>/<session>.jsonl, <config> being
# ${CLAUDE_CONFIG_DIR:-$HOME/.claude}.
#
# Only a line that starts with {"type":"continued-in" counts: a message that
# quotes the record is JSON-escaped inside its line and cannot start one that
# way. Only the transcript's last 256 KiB are read — the record is written at
# the move, and little follows it in the old transcript.
#
#   session_continues <session id> <holder id> [<transcript path>]
#        status 0 when continued-in records lead from the holder to the
#        session, at most 5 hops (repeated moves). <transcript path> is a
#        hook's transcript_path: the holder is looked for first in its project
#        dir (for <project>/<session>/subagents/…, the dir above <session>),
#        then by session_transcript's glob. A shell caller's id (shell-<pid>)
#        continues nothing
#   session_transcript <session id> [<project dir>]
#        set SESSION_TRANSCRIPT to the session's transcript:
#        <project dir>/<id>.jsonl when it exists, else the first
#        <config>/projects/*/<id>.jsonl; status 1 when there is none

session_transcript() {
  local f
  SESSION_TRANSCRIPT=""
  if [ -n "${2:-}" ] && [ -f "$2/$1.jsonl" ]; then SESSION_TRANSCRIPT="$2/$1.jsonl"; return 0; fi
  for f in "${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}"/projects/*/"$1.jsonl"; do
    [ -f "$f" ] && { SESSION_TRANSCRIPT="$f"; return 0; }
  done
  return 1
}

session_continues() {
  local me="${1:-}" cur="${2:-}" t="${3:-}" proj="" hop=0 ids
  # Ids go into a glob and a pattern: only the characters a session id has.
  case "$me" in ""|shell-*|*[!A-Za-z0-9_-]*) return 1 ;; esac
  case "$t" in */subagents/*) t="${t%/subagents/*}" ;; esac
  case "$t" in */*) proj="${t%/*}" ;; esac
  [ -n "$proj" ] && [ -d "$proj" ] || proj=""
  while [ "$hop" -lt 5 ]; do
    case "$cur" in ""|shell-*|*[!A-Za-z0-9_-]*) return 1 ;; esac
    session_transcript "$cur" "$proj" || return 1
    ids="$(tail -c 262144 "$SESSION_TRANSCRIPT" 2>/dev/null \
           | sed -n 's/^{"type":"continued-in".*"continuedInSessionId":"\([A-Za-z0-9_-]*\)".*/\1/p')" || ids=""
    [ -n "$ids" ] || return 1
    case "
$ids
" in *"
$me
"*) return 0 ;; esac
    # Moved on to another session: follow the last record.
    cur="${ids##*$'\n'}"
    hop=$((hop + 1))
  done
  return 1
}
