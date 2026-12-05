#!/usr/bin/env bash
#
# task.sh — the task registry: what a task is, where its state lives, what is
# already in flight. See common.sh for the state layout.
#
# Usage:
#   task.sh resolve <input>      what the input is, as JSON: kind (task — a key we
#                                already track — tracker, issue, pr, text), key,
#                                url, title, and candidates — open PRs and local
#                                branches of the viewer that already match it
#   task.sh init <key> <kind> <ref> [--url <url>] [--base <branch>]
#                                start tracking a task; the brief comes on stdin
#   task.sh list                 the tasks in flight in this repository
#   task.sh show <key>           task.json
#   task.sh checks <key> <command>…
#                                the lint/test commands push.sh runs before a push
#   task.sh unit <key> <slug> [--after <slug>]
#                                add a plan unit (one PR); branch <key>-<slug>.
#                                A slug is refused when it starts with another
#                                unit's slug and a dash, or another's starts
#                                with it and a dash: report-<a>-<b-c>.md would
#                                be report-<a-b>-<c>.md
#   task.sh unit <key> <slug> --drop
#                                remove a unit nobody has started (a changed
#                                plan): no worktree, no PR, no unit after it
#   task.sh size <key> small|medium|large
#                                the task's size on the scale ladder
#   task.sh approve <key>        the user approved the plan: needs plan.md, a
#                                size, a unit, and a step in every unit that
#                                is still to be built (one that is done or has
#                                a PR needs none)
#   task.sh unlock <key>         this session stops driving the task: drop its
#                                lock when this session or this Claude process
#                                holds it, or the holder's process is dead
#                                (nothing to do without a lock); exit 9 when
#                                another live session holds it. Any session
#                                can take the task up after it
#   task.sh step add <key> <unit> <step> [--stop]
#                                add a step to a unit, in build order; --stop:
#                                after it, show the result and wait for the user.
#                                A slug starting with fix- is refused: it would
#                                share its report name with a fix
#                                (report-<unit>-fix-<n>.md)
#   task.sh step drop <key> <unit> <step>
#                                remove a step nobody has started (a changed
#                                plan)
#   task.sh step build <key> <unit> <step>
#                                a builder starts or continues the step. The
#                                first call records where the step begins
#                                (`base`: for a unit's first step the merge base
#                                with origin/<base>, else HEAD) and sets `pass`
#                                to 1. On an attested step it reopens it:
#                                rework starts at HEAD as the next pass, with a
#                                fresh count of review rounds. Exit 7 while
#                                another step of the unit is built or reviewed,
#                                or a fix of the unit is `building`: a unit
#                                works on one step or fix at a time, so two
#                                builders never write in its worktree
#   task.sh step agent <key> <unit> <step> <session-id> <short-id>
#                                record the builder session of this step
#                                (`session`, `short`): the one to continue, and
#                                the one the guard lets write while the step is
#                                `building`. An earlier session moves to
#                                `sessions`; changes nothing else. peer.sh
#                                spawn and resume run it
#   task.sh step diff <key> <unit> <step>
#                                write what the builder committed in this pass
#                                (`from`..HEAD; a base merge inside it shows too)
#                                to <scratch>/review-<unit>-<step>.diff and
#                                print the path
#   task.sh step review <key> <unit> <step>
#                                a critics' round begins: `diff`, and count the
#                                round. With two rounds spent the diff is still
#                                written, exit 8
#   task.sh step attest <key> <unit> <step>
#                                the main session read the diff and vouches for
#                                it: the step is done at HEAD. It needs commits,
#                                except on a reopened step whose rework turned
#                                out to need none
#   task.sh step release <key> <unit> <step>
#                                the user saw a --stop step and let work go on
#   task.sh fix start <key> <unit> <n>
#                                a fix outside the steps (a review comment, a
#                                failed check; <n> is its id, [A-Za-z0-9._-]+)
#                                is built on the unit: create its record, or
#                                reopen it, with status `building`. Needs the
#                                unit's worktree; works on a unit with no steps
#                                (an adopted PR). Exit 7 while a step of the
#                                unit is `building` or in `review`, or another
#                                of its fixes is `building`
#   task.sh fix agent <key> <unit> <n> <session-id> <short-id>
#                                record the builder session of the fix, as
#                                step agent does for a step
#   task.sh fix done <key> <unit> <n>
#                                the fix is pushed: status `done`; its builder
#                                writes nothing more
#   task.sh steps <key>          JSON, one entry per unit with its steps (plus
#                                commits in the current pass, and whether the
#                                builder's report exists), its fixes (plus
#                                whether their report exists) and `next`:
#                                "wait <unit>" (its parent has not merged),
#                                "create" (no worktree yet), "build <step>",
#                                "review <step>" (critics or attestation),
#                                "stop <step>" (waits for the user), "push"
#                                (every step attested, no PR), "follow" (a PR),
#                                "none" (a unit without steps: an adopted PR),
#                                "done". Resume reads it
#   task.sh put <key> <name>     write stdin to <scratch>/<name> and print the
#                                path: how the plan, findings for a builder, a
#                                PR block, a builder's report and the critics'
#                                and evaluators' reports reach the scratch (the
#                                guard lets a quoted heredoc into this command
#                                through unread). Not the registry's own files,
#                                nor journal.md
#   task.sh log <key>            append one line, read on stdin, to
#                                <scratch>/journal.md as "<UTC time> <text>":
#                                a hand-off. More than one non-empty line is
#                                refused. Takes no lock: any session may write
#                                it (the guard lets a quoted heredoc into this
#                                command through unread, for the main session)
#   task.sh decision <key> [--chosen] [<file>]
#                                append a dated entry (the file, or stdin) to
#                                brief.md under "## Decisions — the user's", or
#                                with --chosen under "## Chosen without the user"
#   task.sh park <key> <id> <lift> [<note>]
#                                park an event until <lift> changes: head:<sha>,
#                                base:<sha>, comment:<n> (threads.sh `mine`), or
#                                user — only the user's word lifts it (unpark)
#   task.sh unpark <key> <id>
#   task.sh seen <key> <comment-id>…
#                                comments read that ask for nothing
#   task.sh activate <key>       this Claude session works the task now: the
#                                guard hook confines edits to its worktrees
#   task.sh deactivate <key>     lift that (pause, stop, done)
#
# Keys: an external tracker key lower-cased (abc-123), issue-<N>, pr-<N>, or
# t-<yyyymmdd>-<slug> for a task given as text. Matching of existing work is
# on exact tokens: the branch is the key or starts with "<key>-"; a body links
# the issue as "#N" or by URL, or names the tracker key as a word.
#
# A builder session (CLAUDE_CODE_AGENT korvin89:builder) recorded on a step or
# fix of the task gets exit 7 from every subcommand that writes, but put of its
# own report (common.sh, task_builder_refuse).
#
# Exit codes: 0 ok · 2 not a git repo · 3 gh missing · 4 bad usage · 6 jq missing
#             · 7 a step command refused, or a builder session writing (the
#             message says why) · 8 no review round left · 9 the task is driven
#             by another session

set -euo pipefail
. "$(dirname "$0")/common.sh"

usage() { die 4 "Usage: task.sh resolve|init|list|show|checks|unit|size|approve|unlock|step|fix|steps|put|log|decision|park|unpark|seen|activate|deactivate … (see the header)"; }
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die 2 "Not inside a git repository."
[ $# -ge 1 ] || usage
cmd="$1"; shift

# A builder session recorded in the task writes nothing of it but its own
# report (common.sh, task_builder_refuse); the subcommands that only read pass.
case "$cmd" in
  resolve|list|show|steps) ;;
  put)      task_builder_refuse "${1:-}" "${2:-}" ;;
  step|fix) task_builder_refuse "${2:-}" ;;
  *)        task_builder_refuse "${1:-}" ;;
esac

# repo_of_cwd — "<host> <owner> <repo>" of the current repository.
repo_of_cwd() {
  gh repo view --json url --jq .url | sed -E 's#^https?://([^/]+)/([^/]+)/([^/]+).*#\1 \2 \3#'
}

# candidates <key> <token-jq> — open PRs by the viewer and local branches that
# match the key; <token-jq> is a jq expression testing .title / .body.
candidates() {
  local key="$1" test="$2"
  {
    gh pr list --author @me --state open --limit 100 --json url,headRefName,title,body 2>/dev/null \
      | jq -c --arg k "$key" "
          .[] | select((.headRefName | ascii_downcase) as \$b | \$b == \$k or (\$b | startswith(\$k + \"-\")) or ($test))
          | {kind: \"pr\", url, branch: .headRefName, title}" || true
    git for-each-ref refs/heads --format='%(refname:short)' \
      | jq -R -c --arg k "$key" '(. | ascii_downcase) as $b
          | select($b == $k or ($b | startswith($k + "-"))) | {kind: "branch", branch: .}' || true
  } | jq -s -c 'unique_by(.url // .branch)'
}

# A builder session recorded on a step or a fix: the current one, the earlier
# ones kept for removal (peer sessions are removed after the unit's push).
SESSION_JQ='def record($i; $sh):
  (if .session != null and .session != $i then .sessions = ((.sessions // []) + [{session, short}]) else . end)
  | .session = $i | .short = $sh;'

# session_ids <session-id> <short-id> — exit 4 unless both look like ids.
session_ids() {
  [ $# -eq 2 ] || usage
  case "$1" in ""|*[!A-Za-z0-9._-]*) die 4 "Not a session id: $1" ;; esac
  case "$2" in ""|*[!A-Za-z0-9._-]*) die 4 "Not a short session id: $2" ;; esac
}

case "$cmd" in
  resolve)
    [ $# -eq 1 ] || usage
    gh_require; gh_tmp_init; trap 'rm -rf "$GH_TMP"' EXIT
    input="$1"; root="$(task_root)"
    # A task we already track wins: by its key (any case), or by one of its PRs.
    lc="$(printf '%s' "${input#\#}" | tr '[:upper:]' '[:lower:]')"
    for f in "$root/task-$lc/task.json" "$root"/task-*/task.json; do
      [ -f "$f" ] || continue
      if [ "$f" = "$root/task-$lc/task.json" ] \
         || jq -e --arg i "$input" 'any(.units[]; .pr != null and (.pr == $i or .pr == ($i | sub("/$"; ""))))' "$f" >/dev/null; then
        jq -c '{kind: "task", key, url: .source.url, title: .source.title, candidates: []}' "$f"
        exit 0
      fi
    done
    read -r PR_HOST owner repo <<<"$(repo_of_cwd)"
    num=""; url=""
    case "$input" in
      http*://*/issues/[0-9]*) num="${input##*/issues/}"; num="${num%%[!0-9]*}" ;;
      http*://*/pull/[0-9]*)   num="${input##*/pull/}";   num="${num%%[!0-9]*}" ;;
      \#[0-9]*|[0-9]*)         num="${input#\#}"; case "$num" in *[!0-9]*) num="" ;; esac ;;
    esac
    if [ -n "$num" ]; then
      case "$input" in http*) owner="$(sed -E 's#^https?://[^/]+/([^/]+)/.*#\1#' <<<"$input")"
                              repo="$(sed -E 's#^https?://[^/]+/[^/]+/([^/]+)/.*#\1#' <<<"$input")" ;; esac
      info="$(gql 'query($o: String!, $r: String!, $n: Int!) { repository(owner: $o, name: $r) {
          issueOrPullRequest(number: $n) { __typename
            ... on Issue { url title }
            ... on PullRequest { url title headRefName isDraft state isCrossRepository viewerDidAuthor } } } }' \
        "$(jq -n --arg o "$owner" --arg r "$repo" --argjson n "$num" '{o: $o, r: $r, n: $n}')")" || exit 1
      jq -e '.data.repository.issueOrPullRequest != null' <<<"$info" >/dev/null || die 4 "#$num is neither an issue nor a PR in $owner/$repo."
      if jq -e '.data.repository.issueOrPullRequest.__typename == "PullRequest"' <<<"$info" >/dev/null; then
        jq -c --arg k "pr-$num" '.data.repository.issueOrPullRequest
          | {kind: "pr", key: $k, url, title, branch: .headRefName, isDraft, state, isCrossRepository, viewerDidAuthor, candidates: []}' <<<"$info"
      else
        url="$(jq -r '.data.repository.issueOrPullRequest.url' <<<"$info")"
        jq -c --arg k "issue-$num" --argjson c "$(candidates "issue-$num" \
            "((.body // \"\") | test(\"(^|[^0-9A-Za-z])#$num([^0-9]|\$)\")) or ((.body // \"\") | contains(\"$url\"))")" \
          '.data.repository.issueOrPullRequest | {kind: "issue", key: $k, url, title, candidates: $c}' <<<"$info"
      fi
      exit 0
    fi
    if printf '%s' "$input" | grep -Eq '^[A-Za-z][A-Za-z0-9]*-[0-9]+$'; then
      key="$(printf '%s' "$input" | tr '[:upper:]' '[:lower:]')"
      jq -n -c --arg k "$key" --arg ref "$input" --argjson c "$(candidates "$key" \
          "((.title + \" \" + (.body // \"\")) | ascii_downcase | test(\"(^|[^a-z0-9])$key([^0-9]|\$)\"))")" \
        '{kind: "tracker", key: $k, ref: $ref, url: null, title: null, candidates: $c}'
      exit 0
    fi
    jq -n -c --arg k "t-$(date +%Y%m%d)" '{kind: "text", key: null, key_prefix: $k, candidates: []}' ;;

  init)
    [ $# -ge 3 ] || usage
    key="$1"; kind="$2"; ref="$3"; shift 3; url=""; base=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --url)  url="${2:-}"; shift 2 ;;
        --base) base="${2:-}"; shift 2 ;;
        *)      usage ;;
      esac
    done
    case "$key" in ""|*[!a-z0-9-]*) die 4 "A key is lower-case letters, digits and dashes: $key" ;; esac
    dir="$(task_dir "$key")"
    [ ! -e "$dir/task.json" ] || die 4 "Task $key already exists: resume it instead."
    if [ -z "$base" ]; then
      base="$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || echo origin/main)"
      base="${base#origin/}"
    fi
    mkdir -p "$dir"
    task_lock "$key"
    jq -n --arg k "$key" --arg kind "$kind" --arg ref "$ref" --arg url "$url" --arg base "$base" \
      --arg remote "$(git remote get-url origin 2>/dev/null || true)" \
      '{key: $k, source: {kind: $kind, ref: $ref, url: (if $url == "" then null else $url end)},
        base: $base, origin: $remote, size: null, approved: null, checks: [], units: []}' > "$dir/task.json"
    echo '{"parked": [], "seen": []}' > "$dir/ledger.json"
    cat > "$dir/brief.md"
    printf '%s\n' "$dir" ;;

  list)
    [ $# -eq 0 ] || usage
    found=0
    for f in "$(task_root)"/task-*/task.json; do
      [ -f "$f" ] || continue
      found=1
      jq -r '"\(.key)\t\(.source.kind) \(.source.ref)\t" + ([.units[] | "\(.slug)=\(.pr // "no PR")"] | join(", "))' "$f"
    done
    [ "$found" = 1 ] || echo "no tasks in flight in this repository" ;;

  show)
    [ $# -eq 1 ] || usage
    cat "$(task_dir "$1")/task.json" ;;

  checks)
    [ $# -ge 2 ] || usage
    key="$1"; shift
    task_set "$key" '.checks = $c' --argjson c "$(jq -n -c '$ARGS.positional' --args "$@")" ;;

  unit)
    [ $# -ge 2 ] || usage
    key="$1"; slug="$2"; shift 2; after=""; drop=no
    case "${1:-}" in --after) after="${2:-}"; [ -n "$after" ] || usage ;; --drop) drop=yes ;; "") ;; *) usage ;; esac
    case "$slug" in ""|*[!a-z0-9-]*) die 4 "A slug is lower-case letters, digits and dashes: $slug" ;; esac
    task_lock "$key"
    if [ "$drop" = yes ]; then
      jq -e --arg s "$slug" 'any(.units[]; .slug == $s and .worktree == null and .pr == null and .status == "planned")
                             and (any(.units[]; .after == $s) | not)' "$(task_dir "$key")/task.json" >/dev/null \
        || die 7 "Unit $slug is not dropped: it does not exist, it has been started, or another unit comes after it."
      task_set "$key" '.units |= map(select(.slug != $s))' --arg s "$slug"
      exit 0
    fi
    jq -e --arg s "$slug" 'any(.units[]; .slug == $s) | not' "$(task_dir "$key")/task.json" >/dev/null \
      || die 4 "Unit $slug already exists in $key."
    # report-<a>-<b-c>.md is report-<a-b>-<c>.md: no slug is another's plus "-…".
    clash="$(jq -r --arg s "$slug" 'first(.units[].slug | select(. as $u | ($u | startswith($s + "-")) or ($s | startswith($u + "-")))) // empty' \
               "$(task_dir "$key")/task.json")"
    [ -z "$clash" ] || die 4 "Unit $slug clashes with unit $clash: one slug followed by a dash starts the other, so their report names (report-<unit>-<step>.md) could collide. Pick another slug."
    task_set "$key" '.units += [{slug: $s, branch: ($k + "-" + $s), after: (if $a == "" then null else $a end),
                                 worktree: null, pr: null, remote: "origin", detached: false, status: "planned"}]' \
      --arg s "$slug" --arg k "$key" --arg a "$after"
    printf '%s-%s\n' "$key" "$slug" ;;

  size)
    [ $# -eq 2 ] || usage
    case "$2" in small|medium|large) ;; *) die 4 "A size is small, medium or large: $2" ;; esac
    task_set "$1" '.size = $s' --arg s "$2" ;;

  approve)
    [ $# -eq 1 ] || usage
    key="$1"; dir="$(task_dir "$key")"
    [ -s "$dir/plan.md" ] || die 4 "No plan to approve: write $dir/plan.md first."
    jq -e '.size != null' "$dir/task.json" >/dev/null || die 4 "Set the size first: task.sh size $key small|medium|large"
    jq -e '(.units | length) > 0 and all(.units[]; .status == "done" or .pr != null or ((.steps // []) | length > 0))' "$dir/task.json" >/dev/null \
      || die 4 "Every unit still to be built needs at least one step (task.sh unit, task.sh step add)."
    task_lock "$key"
    task_set "$key" '.approved = $d' --arg d "$(date +%Y-%m-%d)"
    printf 'plan of %s approved\n' "$key" ;;

  unlock)
    [ $# -eq 1 ] || usage
    [ -f "$(task_dir "$1")/task.json" ] || die 4 "No task $1 in this repository."
    task_unlock "$1"
    printf 'task %s is not held by this session: any session can drive it\n' "$1" ;;

  step)
    [ $# -ge 4 ] || usage
    verb="$1"; key="$2"; unit="$3"; step="$4"; shift 4
    case "$unit$step" in ""|*[!a-z0-9-]*) die 4 "Unit and step slugs are lower-case letters, digits and dashes: $unit $step" ;; esac
    dir="$(task_dir "$key")"; file="$dir/task.json"
    [ -f "$file" ] || die 4 "No task $key in this repository."
    u="$(task_get "$key" "[.units[].slug] | index(\"$unit\") // empty")"
    [ -n "$u" ] || die 4 "No unit $unit in task $key."
    s="$(task_get "$key" "[(.units[$u].steps // [])[].slug] | index(\"$step\") // empty")"
    wt="$(task_get "$key" ".units[$u].worktree // empty")"
    if [ "$verb" != add ]; then
      [ -n "$s" ] || die 4 "No step $step in unit $unit; add it with task.sh step add."
      st="$(task_get "$key" ".units[$u].steps[$s].status")"
      case "$verb" in drop|agent) ;; *) { [ -n "$wt" ] && [ -d "$wt" ]; } || die 7 "Unit $unit has no worktree yet: wt.sh create $key $unit." ;; esac
    fi
    clean() { [ -z "$(git -C "$wt" status --porcelain)" ] || die 7 "$wt has uncommitted changes: the builder commits its work first."; }
    write_diff() {
      local from; from="$(task_get "$key" ".units[$u].steps[$s].from // empty")"
      [ -n "$from" ] || die 7 "Step $step has not been started (task.sh step build)."
      git -C "$wt" diff "$from" HEAD > "$dir/review-$unit-$step.diff"
      printf '%s\n' "$dir/review-$unit-$step.diff"
    }
    task_lock "$key"
    case "$verb" in
      add)
        stop=false
        case "${1:-}" in --stop) stop=true ;; "") ;; *) usage ;; esac
        case "$step" in fix-*) die 4 "A step slug does not start with fix-: report-$unit-fix-<n>.md and $unit/fix-<n> name a fix outside the steps." ;; esac
        [ -z "$s" ] || die 4 "Step $step already exists in unit $unit."
        task_set "$key" ".units[$u].steps = ((.units[$u].steps // []) + [{slug: \$s, stop: (\$stop == \"true\"), status: \"planned\",
                          base: null, from: null, head: null, pass: 0, rounds: 0, session: null, short: null, sessions: [],
                          released: null}])" \
          --arg s "$step" --arg stop "$stop" ;;
      drop)
        [ "$st" = planned ] || die 7 "Step $step is $st: only a step nobody has started is dropped."
        task_set "$key" ".units[$u].steps |= map(select(.slug != \$s))" --arg s "$step" ;;
      agent)
        session_ids "$@"
        task_set "$key" "$SESSION_JQ .units[$u].steps[$s] |= record(\$i; \$sh)" --arg i "$1" --arg sh "$2" ;;
      build)
        [ $# -eq 0 ] || usage
        jq -e '.approved != null' "$file" >/dev/null || die 7 "The plan of $key is not approved; no code before that (task.sh approve)."
        jq -e --arg s "$step" ".units[$u].steps | all(.[]; .slug == \$s or .status == \"planned\" or .status == \"done\")" "$file" >/dev/null \
          || die 7 "Another step of $unit is being built or reviewed; a unit works one step at a time."
        jq -e ".units[$u] | all((.fixes // [])[]; .status != \"building\")" "$file" >/dev/null \
          || die 7 "A fix of $unit is being built (task.sh fix start); a unit works on one step or fix at a time, so two builders never write in its worktree. Finish the fix first (task.sh fix done)."
        jq -e ".units[$u].steps[:$s] | all(.[]; .status == \"done\" and ((.stop | not) or .released != null))" "$file" >/dev/null \
          || die 7 "A step before $step is not attested, or its stop is not released by the user."
        head="$(git -C "$wt" rev-parse HEAD)"
        case "$st" in
          planned)
            start="$head"
            if [ "$s" = 0 ]; then
              start="$(git -C "$wt" merge-base HEAD "origin/$(task_get "$key" .base)" 2>/dev/null || printf '%s' "$head")"
            fi
            task_set "$key" ".units[$u].steps[$s] |= (.base = \$b | .from = \$b | .pass = 1)" --arg b "$start" ;;
          done)
            # A done step was built at least once, even one recorded without a pass.
            task_set "$key" ".units[$u].steps[$s] |= (.from = \$h | .pass = ((.pass // 1) + 1) | .rounds = 0)" --arg h "$head" ;;
        esac
        task_set "$key" ".units[$u].steps[$s].status = \"building\"" ;;
      diff)
        write_diff ;;
      review)
        case "$st" in building|review) ;; *) die 7 "Step $step is $st: nothing to review (task.sh step build first)." ;; esac
        clean
        write_diff
        [ "$(task_get "$key" ".units[$u].steps[$s].rounds")" -lt 2 ] \
          || die 8 "Step $step has had its two review rounds: attest it, and keep what is left for the report."
        task_set "$key" ".units[$u].steps[$s] |= (.status = \"review\" | .rounds += 1)" ;;
      attest)
        case "$st" in building|review) ;; *) die 7 "Step $step is $st: nothing to attest." ;; esac
        clean
        from="$(task_get "$key" ".units[$u].steps[$s].from")"
        # A reopened step (it has a head) may turn out to need no change.
        [ "$(git -C "$wt" rev-list --count "$from..HEAD")" -gt 0 ] \
          || [ -n "$(task_get "$key" ".units[$u].steps[$s].head // empty")" ] \
          || die 7 "Step $step has no commits since $from: nothing to attest."
        task_set "$key" ".units[$u].steps[$s] |= (.status = \"done\" | .head = \$h)" --arg h "$(git -C "$wt" rev-parse HEAD)" ;;
      release)
        jq -e ".units[$u].steps[$s] | .status == \"done\" and .stop" "$file" >/dev/null \
          || die 7 "Step $step is not an attested stop: nothing to release."
        task_set "$key" ".units[$u].steps[$s].released = \$d" --arg d "$(date +%Y-%m-%d)" ;;
      *) usage ;;
    esac ;;

  fix)
    [ $# -ge 4 ] || usage
    verb="$1"; key="$2"; unit="$3"; n="$4"; shift 4
    case "$verb" in start|agent|done) ;; *) usage ;; esac
    case "$unit" in ""|*[!a-z0-9-]*) die 4 "A unit slug is lower-case letters, digits and dashes: $unit" ;; esac
    case "$n" in ""|*[!A-Za-z0-9._-]*) die 4 "A fix id is letters, digits, dots, underscores and dashes: $n" ;; esac
    file="$(task_dir "$key")/task.json"
    [ -f "$file" ] || die 4 "No task $key in this repository."
    u="$(task_get "$key" "[.units[].slug] | index(\"$unit\") // empty")"
    [ -n "$u" ] || die 4 "No unit $unit in task $key."
    known="$(jq -r --arg n "$n" "any((.units[$u].fixes // [])[]; .id == \$n)" "$file")"
    case "$verb" in start) ;; *) [ "$known" = true ] || die 4 "No fix $n in unit $unit; start it with task.sh fix start." ;; esac
    task_lock "$key"
    case "$verb" in
      start)
        [ $# -eq 0 ] || usage
        wt="$(task_get "$key" ".units[$u].worktree // empty")"
        { [ -n "$wt" ] && [ -d "$wt" ]; } || die 7 "Unit $unit has no worktree yet: wt.sh create or wt.sh adopt."
        busy="$(jq -r --arg n "$n" ".units[$u] | [((.steps // [])[] | select(.status == \"building\" or .status == \"review\") | \"step \\(.slug) (\\(.status))\"),
                                                  ((.fixes // [])[] | select(.status == \"building\" and .id != \$n) | \"fix \\(.id)\")] | join(\", \")" "$file")"
        [ -z "$busy" ] || die 7 "Unit $unit is busy with $busy; a unit works on one step or fix at a time, so two builders never write in its worktree. Attest the step, or finish the fix (task.sh fix done), first."
        task_set "$key" ".units[$u].fixes = ((.units[$u].fixes // []) as \$f
          | if any(\$f[]; .id == \$n) then \$f | map(if .id == \$n then .status = \"building\" else . end)
            else \$f + [{id: \$n, status: \"building\", session: null, short: null, sessions: []}] end)" --arg n "$n" ;;
      agent)
        session_ids "$@"
        task_set "$key" "$SESSION_JQ .units[$u].fixes |= map(if .id == \$n then record(\$i; \$sh) else . end)" \
          --arg n "$n" --arg i "$1" --arg sh "$2" ;;
      done)
        [ $# -eq 0 ] || usage
        task_set "$key" ".units[$u].fixes |= map(if .id == \$n then .status = \"done\" else . end)" --arg n "$n" ;;
    esac ;;

  steps)
    [ $# -eq 1 ] || usage
    key="$1"; dir="$(task_dir "$key")"
    [ -f "$dir/task.json" ] || die 4 "No task $key in this repository."
    # What only git and the scratch know: commits of the current pass, the report
    # (of a step, or of a fix as fix-<n>). Joined with a unit separator: tabs
    # would fold an empty field away.
    extra="$(task_get "$key" '.units[] | . as $u
               | ((.steps // [])[] | [$u.slug, .slug, ($u.worktree // ""), (.from // "")]),
                 ((.fixes // [])[] | [$u.slug, "fix-\(.id)", "", ""])
               | join("\u001f")' \
      | while IFS=$'\037' read -r unit step wt from; do
          n=null
          if [ -n "$wt" ] && [ -n "$from" ] && [ -d "$wt" ]; then n="$(git -C "$wt" rev-list --count "$from..HEAD" 2>/dev/null || echo null)"; fi
          r=false; [ -f "$dir/report-$unit-$step.md" ] && r=true
          jq -n -c --arg k "$unit/$step" --argjson n "$n" --argjson r "$r" '{key: $k, commits: $n, report: $r}'
        done | jq -s -c 'map({(.key): {commits, report}}) | add // {}')"
    jq --argjson x "$extra" '
      def nxt($units): . as $u
        | if .status == "done" then "done"
          elif .worktree == null and .after != null and any($units[]; .slug == $u.after and .status != "done") then "wait \(.after)"
          elif .worktree == null then "create"
          else ([(.steps // [])[]
                 | if .status == "planned" or .status == "building" then "build \(.slug)"
                   elif .status == "review" then "review \(.slug)"
                   elif .stop and .released == null then "stop \(.slug)"
                   else empty end] | first)
               // (if (.steps // []) | length == 0 then "none" elif .pr == null then "push" else "follow" end)
          end;
      .units as $units
      | {key, size: (.size // null), approved: (.approved // null),
         units: [.units[] | . as $u
                 | .steps = [(.steps // [])[] | . + ($x["\($u.slug)/\(.slug)"] // {})
                             # A step recorded without a pass: 1 once started, else 0.
                             | .pass = (.pass // (if .from != null then 1 else 0 end))
                             # Recorded by 0.8.0: a sub-agent id, no session.
                             | del(.builder) | .session = (.session // null) | .short = (.short // null)
                             | .sessions = (.sessions // [])]
                 | .fixes = [(.fixes // [])[] | . + {report: ($x["\($u.slug)/fix-\(.id)"].report // false)}]
                 | .next = ($u | nxt($units))]}' "$dir/task.json" ;;

  put)
    [ $# -eq 2 ] || usage
    dir="$(task_dir "$1")"; name="$2"
    [ -f "$dir/task.json" ] || die 4 "No task $1 in this repository."
    case "$name" in
      ""|.*|*[!A-Za-z0-9._-]*|task.json|ledger.json|journal.md|lock|active|*.pid|*.lock)
        die 4 "Not a file to put into the scratch: $name" ;;
    esac
    tmp="$(mktemp "$dir/$name.XXXXXX")"
    cat > "$tmp" && mv "$tmp" "$dir/$name"
    printf '%s\n' "$dir/$name" ;;

  log)
    [ $# -eq 1 ] || usage
    dir="$(task_dir "$1")"
    [ -f "$dir/task.json" ] || die 4 "No task $1 in this repository."
    text="$(grep -v '^[[:space:]]*$' || true)"
    [ -n "$text" ] || die 4 "Nothing to log: give one line on stdin."
    case "$text" in *$'\n'*) die 4 "A journal entry is one line; got more." ;; esac
    printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$text" >> "$dir/journal.md" ;;

  decision)
    [ $# -ge 1 ] || usage
    key="$1"; shift; heading="## Decisions — the user's"
    case "${1:-}" in --chosen) heading="## Chosen without the user"; shift ;; esac
    [ $# -le 1 ] || usage
    brief="$(task_dir "$key")/brief.md"
    [ -f "$brief" ] || die 4 "No task $key in this repository."
    if [ $# -eq 1 ]; then text="$(cat "$1")"; else text="$(cat)"; fi
    [ -n "$text" ] || die 4 "Nothing to record: give the decision as a file or on stdin."
    entry="- $(date +%Y-%m-%d): $(printf '%s' "$text" | sed '2,$s/^/  /')"
    tmp="$(mktemp "$brief.XXXXXX")"
    if grep -Fxq -- "$heading" "$brief"; then
      # After the section's last line, before the blank lines that close it.
      H="$heading" E="$entry" awk '
        function flush() { while (held > 0) { print ""; held-- } }
        on && /^## / { print ENVIRON["E"]; on = 0 }
        on && /^[[:space:]]*$/ { held++; next }
        { flush(); print }
        $0 == ENVIRON["H"] { on = 1 }
        END { if (on) print ENVIRON["E"]; flush() }' "$brief" > "$tmp"
    else
      { cat "$brief"; printf '\n%s\n\n%s\n' "$heading" "$entry"; } > "$tmp"
    fi
    mv "$tmp" "$brief" ;;

  park)
    [ $# -eq 3 ] || [ $# -eq 4 ] || usage
    case "$3" in head:?*|base:?*|comment:[0-9]*|user) ;; *) die 4 "A lift is head:<sha>, base:<sha>, comment:<n> or user: $3" ;; esac
    ledger_update "$1" '.parked = ([.parked[] | select(.id != $id)] + [{id: $id, lift: $lift, note: $note}])' \
      --arg id "$2" --arg lift "$3" --arg note "${4:-}" ;;

  unpark)
    [ $# -eq 2 ] || usage
    ledger_update "$1" '.parked = [.parked[] | select(.id != $id)]' --arg id "$2" ;;

  seen)
    [ $# -ge 2 ] || usage
    key="$1"; shift
    ledger_update "$key" '.seen = (.seen + $ids | unique)' --argjson ids "$(jq -n -c '$ARGS.positional' --args "$@")" ;;

  activate)
    [ $# -eq 1 ] || usage
    task_lock "$1"
    printf '%s\n' "${CLAUDE_CODE_SESSION_ID:-shell-$PPID}" > "$(task_dir "$1")/active"
    printf 'task %s is active in this session\n' "$1" ;;

  deactivate)
    [ $# -eq 1 ] || usage
    rm -f "$(task_dir "$1")/active"
    printf 'task %s is no longer active\n' "$1" ;;

  *) usage ;;
esac
