#!/usr/bin/env bash
#
# guard.sh — the task skill's PreToolUse hook, registered for the whole plugin
# in hooks/hooks.json: only plugin hooks fire inside sub-agents, a hook in a
# skill's frontmatter does not. It holds the skill's "never" rules in code
# while a task is active in this session (task.sh activate), for the main
# session and for every sub-agent it starts (they share its session id):
#   - Edit / Write / MultiEdit / NotebookEdit, by who calls:
#     · the builder (a sub-agent of type korvin89:builder) — inside the active
#       tasks' worktrees and temp dirs;
#     · the main session and any other sub-agent — the review scratch
#       (<git-common-dir>/code-review) and temp dirs: they write no code.
#     Never the user's own checkout. Only these tools are held here: a file
#     written through Bash is not seen, except that a builder's Bash is held
#     to its worktree (below);
#   - Bash:
#     · no raw `git push` (push.sh does it), no history rewrites or discards
#       (rebase, reset --hard, stash, clean, commit --amend), no branch or
#       worktree deletion, no switch, no checkout other than resolving a
#       conflict (--theirs / --ours / -- <path>);
#     · git writes (add, commit, merge, restore, reset, …) only when the
#       command addresses a task worktree (`git -C <worktree>` or
#       `cd <worktree>`): never in the user's checkout;
#     · no GitHub writes outside the task scripts: gh pr / issue writes,
#       gh run rerun/cancel, gh api mutations, -X/--method other than GET, or
#       fields / --input on a REST call (an implicit POST).
#     · a sub-agent never runs the installed task scripts (the directory this
#       file is in): pushes, PRs, threads and the registry are the main
#       session's. Copies of them inside a worktree are ordinary files. Two
#       calls are let through: a sub-agent's report put (below), and the
#       builder's run of the task's checks —
#         bash "<scripts>/checks.sh" run <worktree>
#       exactly that and alone, whitespace around it allowed: the script's
#       path as the report put names it, quoted or not; <worktree> quoted or
#       not, with nothing in it the shell would expand, and, resolved from the
#       hook's cwd, a task worktree of this session itself, not a dir below
#       one. It passes before the builder's start rule below: no leading cd,
#       its path names the worktree. Any other builder call that names the
#       installed checks.sh (a leading cd or assignment, a pipe, a
#       redirection, another statement, `state`, another path) is refused
#       with that form in the reason, the worktree single-quoted so that a
#       path with a space in it stays one word; any other sub-agent's, as a
#       task script;
#     · a builder's call starts in a task worktree and names no path in the
#       user's checkout: each Bash call of a sub-agent starts in the session's
#       working directory — usually the user's checkout, but a worktree once
#       the main session's own cd has gone there — and a relative path, or a
#       file an interpreter or a redirection writes, lands where it starts.
#       After leading whitespace and variable assignments, a call that opens
#       with `cd <dir>` starts in a worktree when it is followed by &&, ;, ||,
#       a newline or its end and <dir>, quoted or not, is an existing task
#       worktree or a dir below one; one that opens with `git -C <dir>` when
#       <dir>, quoted or not, is a task worktree; any other call when the
#       hook's cwd is a task worktree or a dir below one. Dirs are resolved,
#       so `..` and symlinks count where they lead, and a sibling under
#       <main>.worktrees/ that is no task's does not count. (Claude Code drops
#       a leading `cd` into the cwd itself before the hook sees the call.) A
#       call names the checkout when it holds the main worktree's path — as
#       git spells it, or as the session's cwd does — followed by /,
#       whitespace, a quote, a shell operator or its end; <main>/.git/ (git's
#       dir: the scratch, the evidence) does not count unless the path climbs
#       out with `..`. The report put below and the builder's checks call
#       (above) are not held to it; other rules above still apply. What stays
#       open: a script, or a later statement, that changes into the checkout
#       by itself (`cd ..`, a path through a variable), and a statement after
#       `git -C <worktree> …`, which runs where the call started;
#     · one command is data, not commands, and is not searched: a quoted
#       heredoc piped into the installed task.sh put / decision, as the only
#       statement —
#         bash "<scripts>/task.sh" put <key> <name> <<'TAG' … TAG
#       That is how files reach the scratch (plan, findings, PR block): their
#       text may name any command. A sub-agent may use it only to put its
#       own report-*.md; besides it, the builder's checks call (above) is the
#       only task script a sub-agent runs.
#   Quotes count as command separators, so `bash -c 'git push'` is caught; a
#   message that merely mentions such a command is not.
# A move. A session that goes to the background (/bg, or by accident) goes on
# under a new session id, and `active` still names the old one. When no
# `active` names this session but another session's task is active in this
# repository, and this session continues that one (continued-in records in
# the transcripts, session.sh), the guard moves `active` here (temp file +
# mv), writes a journal line and enforces as for the active task. The lock
# moves with it: "<session> <CLAUDE_PID> <epoch>", the pid of the session's
# Claude process, which is the hook's parent and in its environment. So a
# third session finds a live driver and gets exit 9, where a lock still
# naming the old holder would read as gone or not driving and let it take
# the task; this session's task scripts find the lock theirs (task_lock).
# Without CLAUDE_PID only `active` moves, and the lock follows on the next
# task script. The main session is told, once: as additionalContext on an
# allowed call, appended to the reason on a denied one — the task moved here
# from <old>, whether the lock moved too, and, when a watcher was armed
# (watch-task.pid), that it belongs to the old session and is re-armed with
# follow.sh watch <key>. A sub-agent's call that makes the move leaves
# <scratch>/moved with the old id instead, and the main session's next call
# here gets the notice and removes the file. The old session continues
# nothing, so it gets no opinion.
#
# With no active task for this session, and none it continues, it says
# nothing and every call goes through as usual; a repository with no active
# task costs it nothing more than that. Another session's active task costs
# one transcript read (tail + sed) per task per call; a builder's Bash call, a
# git worktree list and a few path resolutions. It never fails a call by
# crashing: errors allow.
#
# Input: the hook JSON on stdin (session_id, transcript_path, cwd, tool_name,
# tool_input, and inside a sub-agent agent_id, agent_type).
# Output: nothing (no opinion), a PreToolUse deny decision, or the move's
# notice as additionalContext.

set -u
input="$(cat)"
notice=""
# deny <reason> / allow — the decision; the move's notice rides on either.
deny() {
  local r="$1"
  [ -z "$notice" ] || r="$r
$notice"
  jq -n --arg r "$r" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  exit 0
}
allow() {
  [ -z "$notice" ] || jq -n --arg c "$notice" '{hookSpecificOutput: {hookEventName: "PreToolUse", additionalContext: $c}}'
  exit 0
}
# tell <task dir> <old session id> — add the move's notice for the main session.
tell() {
  local key="${1##*/task-}" n lh=""
  [ ! -f "$1/lock" ] || read -r lh _ < "$1/lock" || true
  n="Task $key moved to this session from ${2:0:8} (the session went to the background or was continued): the guard holds its rules here now"
  if [ "$lh" = "$session" ]; then n="$n, and the task's lock is this session's."
  else n="$n, and the lock follows on the next task script."; fi
  [ ! -f "$1/watch-task.pid" ] \
    || n="$n The watcher armed before the move belongs to the old session: re-arm it now with follow.sh watch $key, which replaces it."
  notice="${notice:+$notice }$n"
}

command -v jq >/dev/null 2>&1 || exit 0
# One jq for the fields every call needs: this runs in every session.
{ IFS= read -r session; IFS= read -r cwd; IFS= read -r tool; IFS= read -r agent; IFS= read -r agent_type
  IFS= read -r transcript; } < <(
  jq -r '.session_id // "", .cwd // "", .tool_name // "", .agent_id // "", .agent_type // "", .transcript_path // ""' \
    <<<"$input" 2>/dev/null)
builder=no
[ -n "$agent" ] && [ "$agent_type" = "korvin89:builder" ] && builder=yes
[ -n "$session" ] && [ -n "$cwd" ] || exit 0
common="$(cd "$cwd" 2>/dev/null && git rev-parse --git-common-dir 2>/dev/null)" || exit 0
root="$(cd "$cwd" && CDPATH='' cd -P -- "$common" && pwd -P)/code-review" || exit 0

# The tasks active in this repository, read in the shell: the dirs of this
# session's (mine) and the `active` files of other sessions' (others).
mine=""; others=""
for f in "$root"/task-*/active; do
  [ -f "$f" ] || continue
  a=""; IFS= read -r a < "$f" || true
  [ -n "$a" ] || continue
  if [ "$a" = "$session" ]; then mine="$mine${f%/active}"$'\n'; else others="$others$f"$'\n'; fi
done
# None here, but this session may continue the one another task is active in:
# then the task moves here (see "A move"). Otherwise no opinion.
if [ -z "$mine" ]; then
  [ -n "$others" ] || exit 0
  here="$(dirname "$0")"; . "$here/session.sh" && . "$here/journal.sh" || exit 0
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    holder=""; IFS= read -r holder < "$f" || true
    session_continues "$session" "$holder" "$transcript" || continue
    d="${f%/active}"; mine="$mine$d"$'\n'
    # One call moves it and tells: parallel calls of this session (builders)
    # find the claim taken, or `active` moved already, and only enforce.
    mkdir "$d/active.lock" 2>/dev/null || continue
    now=""; IFS= read -r now < "$f" || true
    if [ "$now" = "$holder" ] && printf '%s\n' "$session" > "$f.$$" && mv -f "$f.$$" "$f"; then
      # The lock comes along, with this session's Claude process (the hook's
      # parent, CLAUDE_PID). Left to the next task script, it would name the
      # old holder for as long as a builder runs, and a third session would
      # find that holder gone or not driving and take the task over. The same
      # holder keeps its epoch, as in task_lock.
      case "${CLAUDE_PID:-}" in
        ""|*[!0-9]*) ;;
        *) lh=""; le=""
           [ ! -f "$d/lock" ] || read -r lh _ le _ < "$d/lock" || true
           [ "$lh" = "$session" ] && [ -n "$le" ] || le="$(date +%s)"
           printf '%s %s %s\n' "$session" "$CLAUDE_PID" "$le" > "$d/lock.$$" && mv -f "$d/lock.$$" "$d/lock" ;;
      esac
      journal_add "$d" "$session" - "session $(journal_session "$holder") → session $(journal_session "$session")" \
        "task moved here (continued)"
      if [ -n "$agent" ]; then printf '%s\n' "$holder" > "$d/moved"; else tell "$d" "$holder"; fi
    fi
    rm -f "$f.$$" "$d/lock.$$"; rmdir "$d/active.lock" 2>/dev/null
  done <<<"$others"
  [ -n "$mine" ] || exit 0
fi
# A sub-agent's call moved a task here: the main session hears of it now.
if [ -z "$agent" ]; then
  while IFS= read -r d; do
    [ -n "$d" ] && [ -f "$d/moved" ] || continue
    old=""; IFS= read -r old < "$d/moved" || true
    rm -f "$d/moved"
    tell "$d" "$old"
  done <<<"$mine"
fi

# The worktrees of the tasks this session drives, one per line.
active="$(while IFS= read -r d; do
            [ -n "$d" ] && jq -r '.units[].worktree // empty' "$d/task.json"
          done <<<"$mine" 2>/dev/null)"
list="$(printf '%s' "$active" | tr '\n' ',' | sed 's/,$//')"

case "$tool" in
  Edit|Write|MultiEdit|NotebookEdit)
    path="$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$input")"
    [ -n "$path" ] || allow
    case "$path" in /*) ;; *) path="$cwd/$path" ;; esac
    dir="$(dirname "$path")"
    while [ ! -d "$dir" ] && [ "$dir" != / ]; do dir="$(dirname "$dir")"; done
    real="$(cd "$dir" && pwd -P)/"
    inside() { local r; r="$(cd "$1" 2>/dev/null && pwd -P)" || return 1; case "$real" in "$r"/*) return 0 ;; esac; return 1; }
    # What the caller may write first; then never the user's checkout, wherever
    # it lives; then temp dirs.
    if [ "$builder" = yes ]; then
      while IFS= read -r ok; do [ -n "$ok" ] && inside "$ok" && allow; done <<<"$active"
    else
      inside "$root" && allow
      while IFS= read -r ok; do
        [ -n "$ok" ] && inside "$ok" \
          && deny "A task is active in this session and you write no code: $path is in a task worktree, where only the korvin89:builder sub-agent edits. Give the change to a builder."
      done <<<"$active"
    fi
    main="$(cd "$cwd" && git worktree list --porcelain 2>/dev/null | awk '/^worktree / { print substr($0, 10); exit }')"
    if [ -n "$main" ] && ! inside "$main"; then
      for ok in "${TMPDIR:-/tmp}" /tmp /private/tmp /private/var/folders; do inside "$ok" && allow; done
    fi
    [ "$builder" = no ] \
      || deny "You edit only inside the task's worktrees ($list). $path is outside them; your report goes through the command your brief gives."
    deny "A task is active in this session: files you write go only into the scratch dir; code goes into the task's worktrees ($list) through the korvin89:builder sub-agent. $path is outside them — for the user's own checkout, say «пауза» / pause (task.sh deactivate) first." ;;

  Bash)
    raw="$(jq -r '.tool_input.command // empty' <<<"$input")"
    c="$(printf '%s' "$raw" | tr "'\"" ';;')"
    has() { printf '%s' "$c" | grep -Eq "$1"; }
    lead='(^|[;&|(`]|\$\()[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*'
    git="${lead}git([[:space:]]+(-C[[:space:]]+[^[:space:]]+|-c[[:space:]]+[^[:space:]]+|--[a-z-]+(=[^[:space:]]+)?))*[[:space:]]+"
    end='([[:space:]]|;|$)'

    here="$(dirname "$0")"; here_real="$(CDPATH='' cd -P -- "$here" 2>/dev/null && pwd -P)" || here_real="$here"
    # A quoted heredoc into task.sh put / decision, and nothing else: its body
    # is a file's text. Sets $put to "<verb> <args…>".
    put=""
    while [ "${raw%$'\n'}" != "$raw" ]; do raw="${raw%$'\n'}"; done
    first="${raw%%$'\n'*}"
    for p in "bash \"$here/task.sh\" " "bash $here/task.sh " "bash \"$here_real/task.sh\" " "bash $here_real/task.sh "; do
      case "$first" in "$p"*) put="${first#"$p"}"; break ;; esac
    done
    if [ -n "$put" ] && [ "$first" != "$raw" ] \
       && printf '%s' "$put" | grep -Eq "^(put|decision)( +[A-Za-z0-9._-]+)+ +<<'[A-Za-z_]+'$"; then
      tag="${put##*<<\'}"; tag="${tag%\'}"; put="${put%% <<*}"
      body="${raw#*$'\n'}"
      if [ "${raw##*$'\n'}" = "$tag" ] && [ "$body" != "$tag" ] && ! printf '%s\n' "${body%$'\n'*}" | grep -Fxq -- "$tag"; then
        [ -z "$agent" ] && allow
        printf '%s' "$put" | grep -Eq '^put +[A-Za-z0-9._-]+ +report-[A-Za-z0-9._-]+\.md$' && allow
        deny "A sub-agent puts only its own report into the task's scratch: task.sh put <key> report-….md."
      fi
    fi

    # lead_path <text> — the path <text> opens with, quoted or not, in $p, and
    # what follows it in $rest.
    lead_path() {
      case "$1" in
        \"*) p="${1#\"}"; case "$p" in *\"*) ;; *) return 1 ;; esac; rest="${p#*\"}"; p="${p%%\"*}" ;;
        \'*) p="${1#\'}"; case "$p" in *\'*) ;; *) return 1 ;; esac; rest="${p#*\'}"; p="${p%%\'*}" ;;
        *) p="${1%%[[:space:]\"\'\;\&\|\<\>\(\)\`\$\\]*}"; rest="${1#"$p"}" ;;
      esac
      [ -n "$p" ]
    }
    # worktree_dir <path> [exact] — <path>, taken from the hook's cwd, is an
    # existing dir: a task worktree, or (unless exact) a dir below one.
    worktree_dir() {
      local r w wt
      case "$1" in -*) return 1 ;; esac
      r="$(cd "$cwd" 2>/dev/null && CDPATH='' cd -P -- "$1" 2>/dev/null && pwd -P)" || return 1
      while IFS= read -r wt; do
        [ -n "$wt" ] || continue
        w="$(CDPATH='' cd -P -- "$wt" 2>/dev/null && pwd -P)" || continue
        case "$r" in "$w") return 0 ;; "$w"/*) [ -n "${2:-}" ] || return 0 ;; esac
      done <<<"$active"
      return 1
    }

    # The builder's one call to the task scripts: checks.sh run on a task
    # worktree, exactly and alone (see the header). It passes before the rules
    # below; any other builder call that names checks.sh hears that form.
    if [ "$builder" = yes ]; then
      case "$raw" in *"$here/checks.sh"*|*"$here_real/checks.sh"*)
        # checks_call — the call, without the whitespace around it, is
        # bash "<scripts>/checks.sh" run <worktree>: the script's path as the
        # report put names it, <worktree> quoted or not, nothing the shell
        # would expand in it, and itself a task worktree.
        checks_call() {
          local call form arg
          call="${raw#"${raw%%[![:space:]]*}"}"; call="${call%"${call##*[![:space:]]}"}"
          for form in "bash \"$here/checks.sh\" run " "bash $here/checks.sh run " \
                      "bash \"$here_real/checks.sh\" run " "bash $here_real/checks.sh run "; do
            case "$call" in "$form"*) arg="${call#"$form"}" ;; *) continue ;; esac
            lead_path "$arg" && [ -z "$rest" ] || continue
            case "$arg" in
              \"*) case "$p" in *[\$\`\\]*) continue ;; esac ;;
              \'*) ;;
              *) case "$p" in *[][*?{~]*) continue ;; esac ;;
            esac
            worktree_dir "$p" exact && return 0
          done
          return 1
        }
        checks_call && allow
        # The form to quote: with the worktree the call names, or the only one.
        w=""
        while IFS= read -r x; do
          [ -n "$x" ] || continue
          case "$raw" in *"$x"*) [ "${#x}" -le "${#w}" ] || w="$x" ;; esac
        done <<<"$active"
        [ -n "$w" ] || [ "$(printf '%s\n' "$active" | grep -c .)" != 1 ] || w="$active"
        deny "Run the task's checks with exactly this Bash call, alone: bash \"$here/checks.sh\" run '${w:-<worktree>}' — nothing before it (no cd, no variable assignment), nothing after it (no pipe, redirection, ; or &&), no other subcommand; the worktree is a task worktree itself, not a dir below it (the task's worktrees: $list). It runs the recorded checks and records the result for the session." ;;
      esac
    fi

    if [ -n "$agent" ]; then
      case "$raw" in *"$here"*|*"$here_real"*)
        deny "The task scripts are the main session's: a sub-agent does not push, open or edit the PR, answer threads or change the task registry. Commit in the worktree and report back." ;;
      esac
    fi

    has "${git}push${end}" \
      && deny "Raw git push is blocked while a task is active: push with the task's push.sh, which merges a moved branch, runs the checks and never forces."
    if has "${git}(rebase|stash|clean|switch)${end}" || has "${git}reset[[:space:]]+(.*[[:space:]])?--hard" \
       || has "${git}commit[[:space:]].*--amend" || has "${git}branch[[:space:]]+(.*[[:space:]])?(-[dD]|--delete)" \
       || has "${git}worktree[[:space:]]+(remove|prune)" \
       || { has "${git}checkout${end}" && ! has "${git}checkout[[:space:]]+(--theirs|--ours|--)[[:space:]]"; }; then
      deny "This git command rewrites history, discards changes, switches branches or deletes a branch/worktree; the task never does that. Use the task scripts (base.sh, wt.sh finish), resolve a conflict with checkout --theirs/--ours -- <path>, or ask the user."
    fi
    if has "${git}(add|commit|merge|pull|restore|reset|rm|mv|apply|am|cherry-pick|revert|tag|checkout)${end}"; then
      targeted=no
      while IFS= read -r wt; do
        [ -n "$wt" ] || continue
        case "$raw" in *"-C $wt"*|*"-C \"$wt\""*|*"-C '$wt'"*|*"cd $wt"*|*"cd \"$wt\""*|*"cd '$wt'"*) targeted=yes ;; esac
      done <<<"$active"
      [ "$targeted" = yes ] \
        || deny "git writes while a task is active go only into a task worktree: run them as git -C <worktree> … (or cd <worktree> && …). Worktrees: $list. Never in the user's own checkout."
    fi
    if has "${lead}gh[[:space:]]+pr[[:space:]]+(ready|merge|close|reopen|review|create|edit|comment)${end}" \
       || has "${lead}gh[[:space:]]+issue[[:space:]]+(comment|create|edit|close|reopen|delete|transfer|pin|unpin|lock|unlock)${end}" \
       || has "${lead}gh[[:space:]]+run[[:space:]]+(rerun|cancel|delete)${end}"; then
      deny "gh writes are blocked while a task is active: the PR is created and edited by pr.sh, reruns go through ci.sh; draft/ready, merge, reviews and issues belong to the user."
    fi
    if has "${lead}gh[[:space:]]+api[[:space:]]"; then
      if has "${lead}gh[[:space:]]+api[[:space:]]+(.*[[:space:]])?graphql${end}"; then
        if printf '%s' "$c" | grep -Eqi 'mutation' || has '[[:space:]]--input([[:space:]=]|$)'; then
          deny "GitHub GraphQL writes are blocked while a task is active: use the task scripts (threads.sh, ci.sh, pr.sh)."
        fi
      elif printf '%s' "$c" | grep -Eqi '(-X|--method)[[:space:]=]*(POST|PUT|PATCH|DELETE)' \
           || has '[[:space:]](-f|-F|--field|--raw-field|--input)([[:space:]=]|$)'; then
        deny "GitHub REST writes are blocked while a task is active (fields or --input make gh api POST): use the task scripts."
      fi
    fi

    # The builder's call starts in a task worktree and names no path in the
    # user's checkout (see the header).
    [ "$builder" = yes ] || allow
    # names <dir> — the call holds <dir> followed by /, whitespace, a quote, a
    # shell operator or its end; <dir>/.git/… only when it climbs out with `..`.
    names() {
      local s="$raw" w
      [ -n "$1" ] || return 1
      while :; do
        case "$s" in *"$1"*) s="${s#*"$1"}" ;; *) return 1 ;; esac
        case "$s" in
          /.git/*) w="${s%%[[:space:]\"\'\;\&\|\<\>\(\)\`]*}"; case "$w/" in */../*) return 0 ;; esac ;;
          ''|/*|[[:space:]\"\'\;\&\|\<\>\(\)\`]*) return 0 ;;
        esac
      done
    }
    how="Start the call in your worktree: cd <worktree> && … (or git -C <worktree> …); the task's worktrees: $list."
    main="$(cd "$cwd" && git worktree list --porcelain 2>/dev/null | awk '/^worktree / { print substr($0, 10); exit }')"
    real=""; [ -z "$main" ] || real="$(CDPATH='' cd -P -- "$main" 2>/dev/null && pwd -P)"
    at="$(CDPATH='' cd -P -- "$cwd" 2>/dev/null && pwd -P)"
    # Where the call starts: where its leading cd goes, the worktree its
    # leading git -C names, or, with neither, the hook's cwd — the session's
    # working directory, which the main session's own cd may have left in a
    # worktree (Claude Code then drops a builder's `cd <that worktree> &&`).
    s="${raw#"${raw%%[![:space:]]*}"}"
    assign="^[A-Za-z_][A-Za-z0-9_]*=(\"[^\"]*\"|'[^']*'|[^[:space:]\"'])*[[:blank:]]+"
    while [[ "$s" =~ $assign ]]; do s="${s:${#BASH_REMATCH[0]}}"; done
    is_cd='^cd($|[^A-Za-z0-9_./=-])'; is_gc='^git[[:blank:]]+-C($|[[:space:]])'
    start=no; off=""
    if [[ "$s" =~ $is_cd ]]; then
      off="its leading cd does not take the call into a task worktree"
      if [[ "$s" =~ ^cd[[:blank:]]+ ]] && lead_path "${s:${#BASH_REMATCH[0]}}"; then
        rest="${rest#"${rest%%[![:blank:]]*}"}"
        case "$rest" in ''|'&&'*|';'*|'||'*|$'\n'*) worktree_dir "$p" && start=yes ;; esac
      fi
    elif [[ "$s" =~ $is_gc ]]; then
      off="its leading git -C does not name a task worktree"
      if [[ "$s" =~ ^git[[:blank:]]+-C[[:blank:]]+ ]] && lead_path "${s:${#BASH_REMATCH[0]}}"; then
        case "$rest" in ''|[[:space:]]*) worktree_dir "$p" exact && start=yes ;; esac
      fi
    else
      worktree_dir . && start=yes
    fi
    if [ "$start" != yes ]; then
      worktree_dir . \
        && deny "This call starts in a task worktree ($cwd), but $off: a relative path, or a file a command writes, would land outside your worktree. Run the command from where it starts, or cd <worktree> && …; the task's worktrees: $list."
      where="not a task worktree"
      [ -z "$real" ] || case "$at" in "$real"|"$real"/*) where="the user's checkout, not a task worktree" ;; esac
      deny "This call starts in $cwd, the session's working directory, which is $where: a relative path, or a file a command writes, would land there${off:+; $off}. $how"
    fi
    [ -n "$main" ] || allow
    # The checkout as git spells it, and as the session's cwd does when that
    # is the same dir under another name (/tmp and /private/tmp).
    as_cwd=""; [ "$at" != "$real" ] || as_cwd="$cwd"
    for m in "$main" "$real" "$as_cwd"; do
      names "$m" \
        && deny "This call names the user's checkout ($m): it is not yours — its files are not your worktree's, and a command there may write into them. Use the same path inside your worktree. $how"
    done ;;
esac
allow
