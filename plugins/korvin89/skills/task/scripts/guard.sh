#!/usr/bin/env bash
#
# guard.sh — the task skill's PreToolUse hook, registered for the whole plugin
# in hooks/hooks.json: only plugin hooks fire inside sub-agents and in sessions
# started with --agent, a hook in a skill's frontmatter does not. It holds the
# skill's "never" rules in code. Who calls decides the rules:
#   - the architect — the session a task is active in (task.sh activate) — and
#     every sub-agent it starts (critics, evaluators; they share its session
#     id). With no active task for the session, and no builder recorded under
#     its id, the guard says nothing and every call goes through as usual;
#   - a builder session: started with --agent korvin89:builder (hook input
#     agent_type korvin89:builder, no agent_id), or any session whose id a
#     step or fix records as its current builder (one that reaches the hook
#     without its agent type). It is recorded when that step or fix is
#     `building` in a task whose `active` file exists (task.sh step agent /
#     fix agent). Otherwise it is unassigned and writes nothing: no Edit /
#     Write / MultiEdit / NotebookEdit, no git but the reads of $PEER_GIT,
#     no task script, no GitHub write. The reason tells it what to do: not recorded yet, its work
#     attested or done, its task paused — try again in a moment (the launcher
#     records it a few seconds after start); its cwd not in a git repository —
#     work from its worktree;
#   - a korvin89:builder sub-agent (with an agent_id) writes nothing either:
#     builders run as their own sessions.
# The rules:
#   - Edit / Write / MultiEdit / NotebookEdit, for every role: no path with a
#     `.` or `..` segment, and a symlink is judged by where it points. Then:
#     · the architect and its sub-agents — the review scratch
#       (<git-common-dir>/code-review) and temp dirs: they write no code;
#     · a recorded builder — its unit's worktree (not its .git file), its
#       job dir's tmp/ ($CLAUDE_JOB_DIR, or ~/.claude/jobs/<short id> when
#       the hook has no such variable; tmp/ need not exist yet) and temp dirs;
#       never the scratch, nor another worktree of the repository, even in a
#       temp dir.
#     Never the user's own checkout. Only these tools are held: a file written
#     through a Bash redirection is not seen;
#   - Bash, for every role:
#     · no raw `git push` (push.sh does it), no history rewrites or discards
#       (rebase, reset --hard, stash, clean, commit --amend), no worktree
#       deletion, no switch, no checkout other than resolving a conflict
#       (--theirs / --ours / -- <path>);
#     · no raw ref moves, wherever they point: git branch -f/-m/-M/-C/-d/-D
#       (and --force, --move, --delete), update-ref, symbolic-ref, tag -f/-d,
#       worktree add -B/-f, and fetch / pull with a refspec whose destination
#       is not under refs/remotes/. Refs are shared by every worktree; the
#       task's branches stay with wt.sh and push.sh;
#     · no git aliases or config from the environment on the command line
#       (-c alias.*, --config-env): they hide the subcommand;
#     · git writes (add, commit, merge, restore, reset, …) only when the
#       command addresses a task worktree (`git -C <worktree>` or
#       `cd <worktree>`). Never in the user's checkout;
#     · no GitHub writes outside the task scripts: gh pr / issue writes,
#       gh run rerun/cancel, gh api mutations, -X/--method other than GET, or
#       fields / --input on a REST call (an implicit POST);
#     · only the architect runs the installed task scripts (the directory this
#       file is in): pushes, PRs, threads, the journal and the registry are
#       its. Copies of them inside a worktree are ordinary files;
#     · one command is data, not commands, and is not searched: a quoted
#       heredoc piped into the installed task.sh put / decision / log, as the
#       only statement —
#         bash "<scripts>/task.sh" put <key> <name> <<'TAG' … TAG
#       That is how files reach the scratch (plan, findings, PR block, reports)
#       and lines reach the journal: their text may name any command. A
#       sub-agent of the architect may use it only to put a report-*.md; a
#       recorded builder only to put its own report, report-<unit>-<step>.md
#       or report-<unit>-fix-<n>.md, into its own task.
#   - Bash, for a builder, also:
#     · every git on its command line has one form: git -C <its worktree>
#       [--no-pager] <subcommand>, the subcommand one of $PEER_GIT below, or
#       branch in its read forms ($PEER_BRANCH, no name to create) — no other
#       option before the subcommand, no GIT_* variable, no cd to address git.
#       Every separate word git counts — after a separator, a space (if, !,
#       nice, env, …), a brace, a backquote or a slash (/usr/bin/git), with
#       backslashes dropped. A command that is exactly one of the task's check
#       commands is exempt; git against a throwaway repository (tests) goes
#       into a script it runs with bash;
#     · an unassigned builder's git, found the same way, is a read of
#       $PEER_GIT (not $PEER_WRITE) or it is refused;
#     · in a command that runs git, no option that writes a file or runs a
#       command: --output (any subcommand), grep -O / --open-files-in-pager,
#       apply --unsafe-paths / --directory / --build-fake-ancestor (quotes and
#       backslashes dropped, abbreviations counted; the subcommand found as
#       above; for a recorded builder an exact check command is exempt). The
#       reason says how to do without: a commit message through -F <file>,
#       text searched with the Grep tool, a command without git in a call of
#       its own;
#     · any …/skills/task/scripts/*.sh is a task script — whichever copy, but
#       one inside its own worktree: a path relative to its cwd (lexically,
#       ./ dropped, a <rev>: prefix stripped), or absolute or ~/ inside it,
#       with no .. and no $ — and its report goes through any copy of
#       task.sh;
#     · a command that names the scratch is refused, whether the builder is
#       recorded or not.
#   Quotes count as command separators, so `bash -c 'git push'` is caught; a
#   message that merely mentions such a command is not. For a builder every
#   word git in a command is a git command, so a commit message that contains
#   it goes through -F <file>.
# It never fails a call by crashing: errors allow.
#
# Input: the hook JSON on stdin (session_id, cwd, tool_name, tool_input, and
# inside a sub-agent or an --agent session agent_type; inside a sub-agent
# agent_id).
# Output: nothing (no opinion), or a PreToolUse deny decision.

set -u
input="$(cat)"
deny() {
  jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  exit 0
}

command -v jq >/dev/null 2>&1 || exit 0
# One jq for the fields every call needs: this runs in every session.
{ IFS= read -r session; IFS= read -r cwd; IFS= read -r tool; IFS= read -r agent; IFS= read -r agent_type; } < <(
  jq -r '.session_id // "", .cwd // "", .tool_name // "", .agent_id // "", .agent_type // ""' <<<"$input" 2>/dev/null)
root=""; active=""; my_key=""; my_wt=""; my_report=""; why=""
PEER_GIT='status|log|diff|show|rev-parse|rev-list|ls-files|ls-tree|cat-file|grep|blame|merge-base|describe|shortlog|check-ignore|for-each-ref|show-ref|name-rev|range-diff|add|commit|rm|mv|restore|revert|apply'
PEER_BRANCH='--show-current, --list, -a, -r, -v, -vv, --contains, --merged, --no-merged'
PEER_WRITE='add|commit|rm|mv|restore|revert|apply'
R_REPO="This builder session's working directory ($cwd) is in a git repository with no task, so the guard cannot match it to its step, and it writes nothing. Go back to the <wt> of your brief and work from there; git against a throwaway repository goes into a script you run with bash <file>."
R_RETRY="This builder session is not assigned to a step or fix being built — not recorded yet, its work attested or done, or its task paused — so it writes nothing: no edits, no git writes, no task scripts, no report. The architect records a new builder a few seconds after it starts: try again in a moment. If it is still refused, stop, and make your last message: BLOCKED unassigned"
R_CWD="This builder session's working directory ($cwd) is not in a git repository, so the guard cannot match it to its step, and it writes nothing. Work from your worktree, the <wt> of your brief: cd back to it, and run git as git -C <wt> …"
R_SUB="korvin89:builder runs as its own background session that the task skill launches, not as a sub-agent: as a sub-agent it writes nothing. Do not retry; say so in your last message."

# find_root — $root, the review scratch of the repository $cwd is in.
find_root() {
  local common
  common="$(cd "$cwd" 2>/dev/null && git rev-parse --git-common-dir 2>/dev/null)" || return 1
  root="$(cd "$cwd" && CDPATH='' cd -P -- "$common" && pwd -P)/code-review" || return 1
}

# builder_lookup — when a step or fix records $session as its current builder:
# role=peer with my_key / my_wt / my_report if it is `building` in an active
# task, else role=idle. Status 1 when no step or fix records it.
builder_lookup() {
  local hit pri
  hit="$(for f in "$root"/task-*/task.json; do
           [ -f "$f" ] || continue
           a=no; [ -f "${f%/task.json}/active" ] && a=yes
           jq -r --arg s "$session" --arg a "$a" '.key as $k | .units[] | (.worktree // "") as $w | .slug as $u
             | ((.steps // [])[] | select(.session == $s) | [.status, "report-\($u)-\(.slug).md"]),
               ((.fixes // [])[] | select(.session == $s) | [.status, "report-\($u)-fix-\(.id).md"])
             | [(if .[0] == "building" and $a == "yes" then "0" else "1" end), $k, $w, .[1]] | join("\u001f")' "$f"
         done 2>/dev/null | sort | head -n 1)"
  [ -n "$hit" ] || return 1
  IFS=$'\037' read -r pri my_key my_wt my_report <<<"$hit"
  if [ "$pri" = 0 ] && [ -z "$agent" ]; then
    role=peer; active="$my_wt"
  else
    role=idle; my_key=""; my_wt=""; my_report=""
    [ -n "$agent" ] && why="$R_SUB" || why="$R_RETRY"
  fi
}

if [ "$agent_type" = "korvin89:builder" ]; then
  role=idle; why="$R_RETRY"
  if [ -n "$agent" ]; then
    why="$R_SUB"
  elif [ -z "$session" ] || [ -z "$cwd" ] || ! find_root; then
    why="$R_CWD"
  elif ! builder_lookup; then
    # Not recorded here: a repository with no task at all is the wrong one.
    tasks=no
    for f in "$root"/task-*/task.json; do [ -f "$f" ] && tasks=yes && break; done
    [ "$tasks" = yes ] || why="$R_REPO"
  fi
else
  [ -n "$session" ] && [ -n "$cwd" ] || exit 0
  find_root || exit 0
  if grep -lx "$session" "$root"/task-*/active >/dev/null 2>&1; then
    [ -n "$agent" ] && role=sub || role=main
    # The worktrees of the tasks this session drives, one per line.
    active="$(for f in "$root"/task-*/active; do
                [ -f "$f" ] && [ "$(cat "$f")" = "$session" ] && jq -r '.units[].worktree // empty' "${f%/active}/task.json"
              done 2>/dev/null)"
  elif grep -lF -- "\"$session\"" "$root"/task-*/task.json >/dev/null 2>&1 && builder_lookup; then
    : # A recorded builder session that reached the hook without its agent type.
  else
    exit 0
  fi
fi
list="$(printf '%s' "$active" | tr '\n' ',' | sed 's/,$//')"

case "$tool" in
  Edit|Write|MultiEdit|NotebookEdit)
    [ "$role" != idle ] || deny "$why"
    path="$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$input")"
    [ -n "$path" ] || exit 0
    case "$path" in /*) ;; *) path="$cwd/$path" ;; esac
    dots="$path has a . or .. segment; give the file's path without them."
    case "/$path/" in */./*|*/../*) deny "$dots" ;; esac
    # A symlink writes where it points.
    n=0
    while [ -L "$path" ]; do
      n=$((n + 1)); [ "$n" -le 20 ] || deny "$path is a chain of symlinks; edit the file it ends in."
      t="$(readlink "$path")"
      case "$t" in /*) ;; *) t="$(dirname "$path")/$t" ;; esac
      d="$(cd "$(dirname "$t")" 2>/dev/null && pwd -P)" || deny "$path is a symlink to $t, which does not resolve."
      path="$d/$(basename "$t")"
      case "/$path/" in */./*|*/../*) deny "$dots" ;; esac
    done
    dir="$(dirname "$path")"
    while [ ! -d "$dir" ] && [ "$dir" != / ]; do dir="$(dirname "$dir")"; done
    real="$(cd "$dir" && pwd -P)/"
    full="${real%/}${path#"$dir"}"
    inside() { local r; r="$(cd "$1" 2>/dev/null && pwd -P)" || return 1; case "$real" in "$r"/*) return 0 ;; esac; return 1; }
    # What the caller may write first; then never the user's checkout, wherever
    # it lives; then temp dirs.
    if [ "$role" = peer ]; then
      [ -z "$root" ] || ! inside "$root" \
        || deny "$path is in the task's scratch: its registry, plan and reports are the architect's. Your report goes through the command your brief gives."
      case "$full" in "$my_wt/.git"|"$my_wt/.git/"*)
        deny "$path is your worktree's .git: it ties the worktree to its branch, and you never edit it." ;;
      esac
      [ -n "$my_wt" ] && inside "$my_wt" && exit 0
      # The session's job dir, from the hook's environment or derived from the
      # short id; its tmp/ need not exist yet.
      job="${CLAUDE_JOB_DIR:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/jobs/${session:0:8}}"
      if jr="$(cd "$job" 2>/dev/null && pwd -P)"; then
        case "$full/" in "$jr/tmp/"?*) exit 0 ;; esac
      fi
    else
      inside "$root" && exit 0
      while IFS= read -r ok; do
        [ -n "$ok" ] && inside "$ok" \
          && deny "A task is active in this session and you write no code: $path is in a task worktree, where only the task's builder sessions edit. Give the change to a builder."
      done <<<"$active"
    fi
    # Not in the user's checkout — for a builder, in no worktree of the
    # repository but its own (allowed above) — even when it lives in a temp dir.
    others="$(cd "$cwd" && git worktree list --porcelain 2>/dev/null | awk '/^worktree / { print substr($0, 10) }')"
    [ "$role" = peer ] || others="$(printf '%s\n' "$others" | head -n 1)"
    temp=no
    if [ -n "$others" ]; then
      temp=yes
      while IFS= read -r w; do [ -n "$w" ] && inside "$w" && temp=no; done <<<"$others"
    fi
    if [ "$temp" = yes ]; then
      for ok in "${TMPDIR:-/tmp}" /tmp /private/tmp /private/var/folders; do inside "$ok" && exit 0; done
    fi
    [ "$role" != peer ] \
      || deny "You edit only inside your worktree ($my_wt), \$CLAUDE_JOB_DIR/tmp and temp dirs. $path is outside them; your report goes through the command your brief gives."
    deny "A task is active in this session: files you write go only into the scratch dir; code goes into the task's worktrees ($list) through a builder session (korvin89:builder). $path is outside them — for the user's own checkout, say «пауза» / pause (task.sh deactivate) first." ;;

  Bash)
    raw="$(jq -r '.tool_input.command // empty' <<<"$input")"
    c="$(printf '%s' "$raw" | tr "'\"" ';;')"
    has() { printf '%s' "$c" | grep -Eq "$1"; }
    lead='(^|[;&|(`]|\$\()[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*'
    # git's global options: -C / -c with a value (a word, quoted parts
    # included), -p / -P, the long options that take a value after = or a
    # space, and any other long option, with a value only after =: a bare word
    # after --no-pager is the subcommand, not its value.
    val='([^[:space:];]|;[^;]*;)+'
    opts="([[:space:]]+(-[Cc][[:space:]]+${val}|-[pP]|--(git-dir|work-tree|namespace|super-prefix|config-env|attr-source)(=|[[:space:]]+)${val}|--[a-z-]+(=${val})?))*"
    git="${lead}git${opts}[[:space:]]+"
    end='([[:space:]]|;|$)'

    here="$(dirname "$0")"; here_real="$(CDPATH='' cd -P -- "$here" 2>/dev/null && pwd -P)" || here_real="$here"
    # foreign <path> — for a builder: a task script of some copy of the plugin,
    # which is any copy but one inside its own worktree. A <rev>: prefix is
    # stripped, ~/ is $HOME, a relative path is taken lexically against $cwd
    # (it need not exist) with ./ segments dropped; a .. segment, a $ or a
    # backquote (expanded at run time) and a path with a space that is not
    # wholly inside the worktree stay foreign.
    foreign() {
      local p="$1"
      case "$p" in *'$'*|*'`'*) return 0 ;; esac
      case "$p" in *:*) p="${p##*:}" ;; esac
      case "$p" in
        '~/'*) p="$HOME/${p#'~/'}" ;;
        /*) ;;
        *[[:space:]]*) return 0 ;;
        *) p="$cwd/$p" ;;
      esac
      case "/$p/" in */../*) return 0 ;; esac
      while :; do case "$p" in */./*) p="${p%%/./*}/${p#*/./}" ;; *) break ;; esac; done
      [ -n "$my_wt" ] || return 0
      case "$p" in "$my_wt"/*) ;; *) return 0 ;; esac
      case "${p#"$my_wt"/}" in *[[:space:]]*) return 0 ;; esac
      return 1
    }
    # A quoted heredoc into task.sh put / decision / log, and nothing else: its
    # body is a file's text. Sets $put to "<verb> <args…>". The architect and
    # its sub-agents use this copy's task.sh; a builder any copy's.
    put=""
    while [ "${raw%$'\n'}" != "$raw" ]; do raw="${raw%$'\n'}"; done
    first="${raw%%$'\n'*}"
    case "$role" in
      peer|idle)
        re='^bash[[:space:]]+("([^"]*)"|([^[:space:]"'"'"']+))[[:space:]]+(.*)$'
        if [[ $first =~ $re ]]; then
          p="${BASH_REMATCH[2]}${BASH_REMATCH[3]}"
          case "$p" in */skills/task/scripts/task.sh) foreign "$p" && put="${BASH_REMATCH[4]}" ;; esac
        fi ;;
      *)
        for p in "bash \"$here/task.sh\" " "bash $here/task.sh " "bash \"$here_real/task.sh\" " "bash $here_real/task.sh "; do
          case "$first" in "$p"*) put="${first#"$p"}"; break ;; esac
        done ;;
    esac
    if [ -n "$put" ] && [ "$first" != "$raw" ] \
       && printf '%s' "$put" | grep -Eq "^(put|decision|log)( +[A-Za-z0-9._-]+)+ +<<'[A-Za-z_]+'$"; then
      tag="${put##*<<\'}"; tag="${tag%\'}"; put="${put%% <<*}"
      body="${raw#*$'\n'}"
      if [ "${raw##*$'\n'}" = "$tag" ] && [ "$body" != "$tag" ] && ! printf '%s\n' "${body%$'\n'*}" | grep -Fxq -- "$tag"; then
        case "$role" in
          main) exit 0 ;;
          sub)
            printf '%s' "$put" | grep -Eq '^put +[A-Za-z0-9._-]+ +report-[A-Za-z0-9._-]+\.md$' && exit 0
            deny "A sub-agent puts only its own report into the task's scratch: task.sh put <key> report-….md." ;;
          peer)
            [ "$(printf '%s' "$put" | tr -s ' ')" = "put $my_key $my_report" ] && exit 0
            deny "Through task.sh you put only your own report: task.sh put $my_key $my_report, as the command your brief gives. Decisions, the journal, the registry and other reports are the architect's." ;;
          *) deny "$why" ;;
        esac
      fi
    fi

    case "$role" in
      sub)
        case "$raw" in *"$here"*|*"$here_real"*)
          deny "The task scripts are the main session's: a sub-agent does not push, open or edit the PR, answer threads or change the task registry. Commit in the worktree and report back." ;;
        esac ;;
      peer|idle)
        scripts="The task scripts are the architect's: a builder does not push, open or edit the PR, answer threads, write the journal or change the task registry. Commit in your worktree and put your report with the command your brief gives."
        [ "$role" = peer ] || scripts="$why"
        # A quoted string is one path: a space inside it does not split it.
        sc='/skills/task/scripts/[A-Za-z0-9._-]+\.sh'
        while IFS= read -r p; do
          case "$p" in \"*\"|\'*\') p="${p:1:${#p}-2}" ;; esac
          [ -n "$p" ] && foreign "$p" && deny "$scripts"
        done < <(printf '%s' "$raw" | grep -Eo "\"[^\"]*${sc}[^\"]*\"|'[^']*${sc}[^']*'|[^[:space:]'\"=;&|()<>\`]*${sc}")
        ;;
    esac

    # For a builder: the scratch; then, unless the command is exactly one of
    # the task's checks (a recorded builder's only), every word git in it.
    is_check=no
    if [ "$role" = peer ] || [ "$role" = idle ]; then
      scratch="This command names the task's scratch: its registry, plan, journal and reports are the architect's. Read brief, plan and findings with the Read tool; your report goes through the command your brief gives."
      case "$raw" in *code-review/task-*) deny "$scratch" ;; esac
      [ -z "$root" ] || case "$raw" in *"$root"*) deny "$scratch" ;; esac
      if [ "$role" = peer ] && jq -e --arg c "$raw" 'any(.checks[]?; . == $c)' "$root/task-$my_key/task.json" >/dev/null 2>&1; then
        is_check=yes
      fi
    fi
    if [ "$is_check" = no ] && { [ "$role" = peer ] || [ "$role" = idle ]; }; then
      # The command with quotes as separators, backslashes and newlines gone.
      # The subcommand after every separate word git — after a separator, a
      # space (if, !, nice, env, …), a brace, a backquote or a slash — its
      # global options skipped; empty when none can be read.
      s=" $(printf '%s' "$raw" | tr -d '\\' | tr "'\"\n" ';;;') "
      gw='[[:space:];&|(){}!`/]git[[:space:];&|()]'
      gsub="^git${opts}[[:space:]]+"
      subs=""; t="$s"; any=no
      while [[ $t =~ $gw ]]; do
        any=yes
        m="${BASH_REMATCH[0]}"
        t="${t#*"$m"}"
        u="git${m:4:1}$t"
        sub=""
        if [[ $u =~ $gsub ]]; then sub="${u:${#BASH_REMATCH[0]}}"; sub="${sub%%[!A-Za-z0-9-]*}"; fi
        subs="$subs$sub"$'\n'
        t="${m:4:1}$t"
      done
      if [ "$any" = yes ]; then
        # An unassigned builder reads with git, and nothing else.
        if [ "$role" = idle ]; then
          while IFS= read -r sub; do
            case "|$PEER_GIT|" in *"|$sub|"*) ;; *) deny "$why" ;; esac
            case "|$PEER_WRITE|" in *"|$sub|"*) deny "$why" ;; esac
          done <<<"${subs%$'\n'}"
        fi
        # git options that write a file or run a command, wherever they stand
        # in a command that runs git: --output (any subcommand), grep -O /
        # --open-files-in-pager, apply --unsafe-paths / --directory /
        # --build-fake-ancestor. Quotes and backslashes are dropped first;
        # abbreviations count.
        d=" $(printf '%s' "$raw" | tr -d "'\"\\\\" | tr '\n' ' ') "
        b='(^|[[:space:];&|()<>=])'
        gitopt="This git option writes a file or runs a command, so a builder does not use it: --output (diff, log, show, range-diff, shortlog, rev-list, …), -O or --open-files-in-pager (grep), --unsafe-paths, --directory or --build-fake-ancestor (apply). It is refused wherever it stands in a command that runs git: a commit message that names such an option goes through -F <file in \$CLAUDE_JOB_DIR/tmp>; text that names one is searched for with the Grep tool; a command without git that takes such an option runs as a Bash call of its own. Read git's output as it prints; a file you need goes into your worktree or \$CLAUDE_JOB_DIR/tmp through the Write tool."
        { printf '%s' "$d" | grep -Eo -- "${b}--outp[^[:space:];&|()<>]*" | grep -vq -- '--output-indicator-'; } && deny "$gitopt"
        { printf '%s\n' "$subs" | grep -qx grep && printf '%s' "$d" | grep -Eq -- "${b}(-[A-Za-z0-9]*O|--op)"; } && deny "$gitopt"
        { printf '%s\n' "$subs" | grep -qx apply && printf '%s' "$d" | grep -Eq -- "${b}--(uns|d|bu)"; } && deny "$gitopt"
      fi
    fi
    if [ "$role" = peer ] && [ "$is_check" = no ]; then
      # Every git in the command — wherever it stands — is git -C <wt>
      # [--no-pager] <allowed subcommand>.
      form="Your git commands have one form on the command line: git -C $my_wt [--no-pager] <subcommand>, with the subcommand one of ${PEER_GIT//|/, }, or branch in its read forms ($PEER_BRANCH; no name to create) — no other option before the subcommand (-C, -c, --git-dir, --work-tree, …), no GIT_* variable, no cd to address git. Every separate word git counts, a path ending in /git too, so a commit message that contains it goes through -F <file in \$CLAUDE_JOB_DIR/tmp>. Git against a throwaway repository (tests) goes into a script you write in your worktree or \$CLAUDE_JOB_DIR/tmp and run with bash <file>."
      re='(^|[^A-Za-z0-9_])GIT_[A-Za-z0-9_]*='
      [[ $s =~ $re ]] && deny "$form"
      wre="$(printf '%s' "$my_wt" | sed 's/[][\.*^$+?(){}|\/]/\\&/g')"
      ok="^git[[:space:]]+-C[[:space:]]+(${wre}|;${wre};)([[:space:]]+--no-pager)?[[:space:]]+(${PEER_GIT}|branch)[[:space:];&|()]"
      re='[[:space:];&|(){}!`\/]git[[:space:];&|()]'
      while [[ $s =~ $re ]]; do
        m="${BASH_REMATCH[0]}"
        s="${s#*"$m"}"
        t="git${m:4:1}$s"
        [[ $t =~ $ok ]] || deny "$form"
        s="${m:4:1}$s"
      done
      # branch only lists: its words, quotes removed, up to the end of its
      # command are read-form options, and a word that is no option only
      # after --list or as the commit of --contains / --merged / --no-merged.
      q=" $(printf '%s' "$raw" | tr -d "'\"" | tr '\n' ';') "
      re="git[[:space:]]+-C[[:space:]]+${wre}([[:space:]]+--no-pager)?[[:space:]]+branch(([[:space:]]+[^;&|()[:space:]]+)*)"
      while [[ $q =~ $re ]]; do
        m="${BASH_REMATCH[0]}"; args="${BASH_REMATCH[2]}"
        q="${q#*"$m"}"
        listing=no; value=no
        set -f
        for a in $args; do
          if [ "$value" = yes ]; then value=no; case "$a" in -*) ;; *) continue ;; esac; fi
          case "$a" in
            --show-current|--all|--remotes|--verbose) ;;
            --list) listing=yes ;;
            --contains|--merged|--no-merged) value=yes ;;
            --contains=*|--merged=*|--no-merged=*) ;;
            --*) set +f; deny "$form" ;;
            -*) case "${a#-}" in ""|*[!arv]*) set +f; deny "$form" ;; esac ;;
            *) [ "$listing" = yes ] || { set +f; deny "$form"; } ;;
          esac
        done
        set +f
      done
    fi

    has "${git}push${end}" \
      && deny "Raw git push is blocked while a task is active: push with the task's push.sh, which merges a moved branch, runs the checks and never forces."
    has "${lead}git${opts}[[:space:]]+(-c[[:space:]]+;?[Aa][Ll][Ii][Aa][Ss]\.|--config-env)" \
      && deny "git aliases and --config-env on the command line are blocked while a task is active: they hide which git command runs. Run the git command itself."
    # A refspec of git fetch / pull whose destination is a ref outside
    # refs/remotes/ moves that ref (fetch origin +main:main, fetch . HEAD:x).
    fetch_moves() {
      local args w repo dst
      while IFS= read -r args; do
        args="$(printf '%s' "$args" | sed -E 's/.*[[:space:]](fetch|pull)([[:space:]]|$)/ /')"
        repo=""
        set -f
        for w in $args; do
          case "$w" in -*) continue ;; esac
          [ -n "$repo" ] || { repo="$w"; continue; }
          case "$w" in *://*|*@*:*|*:) continue ;; *:*) ;; *) continue ;; esac
          dst="${w#*:}"
          case "$dst" in refs/remotes/*) ;; *) set +f; return 0 ;; esac
        done
        set +f
      done < <(printf '%s' "$1" | grep -Eo "${git}(fetch|pull)([[:space:]]+[^[:space:];&|]+)*")
      return 1
    }
    # A deletion flag anywhere after `git branch`, as before; the other flags
    # (bundled short ones, long ones and their abbreviations) within the same
    # command, so `git branch --show-current; git commit -m …` stays allowed.
    if has "${git}(update-ref|symbolic-ref)${end}" \
       || has "${git}branch[[:space:]]+(.*[[:space:]])?(-[dD]|--delete)" \
       || has "${git}branch[[:space:]]+([^;&|]*[[:space:]])?(-[A-Za-z]*[fmMCdD]|--(forc|mo|d)[a-z]*${end})" \
       || has "${git}tag[[:space:]]+([^;&|]*[[:space:]])?(-[A-Za-z]*[fd]|--(forc|d)[a-z]*${end})" \
       || has "${git}worktree[[:space:]]+add[[:space:]]+([^;&|]*[[:space:]])?(-[A-Za-z]*[Bf]|--f[a-z]*${end})" \
       || fetch_moves "$c" || fetch_moves "$(printf '%s' "$raw" | tr -d "'\"")"; then
      deny "Raw ref moves (git branch -f/-m/-M/-C/-d/-D, update-ref, symbolic-ref, tag -f/-d, worktree add -B/-f, fetch or pull into a ref outside refs/remotes/) are blocked while a task is active: refs are shared by every worktree, so they can move or delete the user's branches. The task's branches are made and removed by wt.sh and push.sh; to read a ref, use git rev-parse or git branch --show-current."
    fi
    if has "${git}(rebase|stash|clean|switch)${end}" || has "${git}reset[[:space:]]+(.*[[:space:]])?--hard" \
       || has "${git}commit[[:space:]].*--amend" || has "${git}worktree[[:space:]]+(remove|prune)" \
       || { has "${git}checkout${end}" && ! has "${git}checkout[[:space:]]+(--theirs|--ours|--)[[:space:]]"; }; then
      deny "This git command rewrites history, discards changes, switches branches or deletes a worktree; the task never does that. Use the task scripts (base.sh, wt.sh finish), resolve a conflict with checkout --theirs/--ours -- <path>, or ask the user."
    fi
    # A peer's git commands were held to their one form above.
    if [ "$role" != peer ] && has "${git}(add|commit|merge|pull|restore|reset|rm|mv|apply|am|cherry-pick|revert|tag|checkout)${end}"; then
      [ "$role" != idle ] || deny "$why"
      # -C <wt> / cd <wt>, plain or quoted, and the path ends there or goes on
      # into it: <wt>2, a sibling worktree, is not <wt>.
      b='[[:space:]/;&|)]'; dq='["/]'; sq="['/]"
      targeted=no
      while IFS= read -r wt; do
        [ -n "$wt" ] || continue
        case "$raw " in
          *"-C $wt"$b*|*"-C \"$wt"$dq*|*"-C '$wt"$sq*|*"cd $wt"$b*|*"cd \"$wt"$dq*|*"cd '$wt"$sq*) targeted=yes ;;
        esac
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
    fi ;;
esac
exit 0
