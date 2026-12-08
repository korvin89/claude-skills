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
#   task.sh list                 the tasks in flight in this repository, each
#                                with its driver: "driver none" (no lock),
#                                "driver gone" (its process is dead), or
#                                "driver <id8> alive", plus " drives" when
#                                `active` names it
#   task.sh show <key>           task.json
#   task.sh checks <key> <command>…
#                                the lint/test commands push.sh runs before a push
#   task.sh unit <key> <slug> [--after <slug>]
#                                add a plan unit (one PR); branch <key>-<slug>
#   task.sh unit <key> <slug> --drop
#                                remove a unit nobody has started (a changed
#                                plan): no worktree, no PR, no unit after it
#   task.sh size <key> small|medium|large
#                                the task's size on the scale ladder
#   task.sh approve <key>        the user approved the plan: needs plan.md, a
#                                size, a unit, and a step in every unit that
#                                is still to be built (one that is done or has
#                                a PR needs none)
#   task.sh step add <key> <unit> <step> [--stop]
#                                add a step to a unit, in build order; --stop:
#                                after it, show the result and wait for the
#                                user. Refused while a review of the unit is
#                                open or in rework: the plan change waits for
#                                it to close
#   task.sh step drop <key> <unit> <step>
#                                remove a step nobody has started (a changed
#                                plan)
#   task.sh step build <key> <unit> <step>
#                                a builder starts or continues the step. The
#                                first call records where the step begins
#                                (`base`: for a unit's first step the merge base
#                                with origin/<base>, else HEAD). On an attested
#                                step it reopens it: rework starts at HEAD.
#                                Every call retires the builder's report of the
#                                step to report-<unit>-<step>.<n>.md (n = 1, 2,
#                                … the first free one), so the report in
#                                `steps` is about the current pass only
#   task.sh step agent <key> <unit> <step> <id>
#                                record the builder sub-agent to continue for
#                                this step; changes nothing else
#   task.sh step diff <key> <unit> <step>
#                                write what the builder committed in this pass
#                                (`from`..HEAD; a base merge inside it shows too)
#                                to <scratch>/step-<unit>-<step>.diff and print
#                                the path
#   task.sh step attest <key> <unit> <step>
#                                the main session read the diff and vouches for
#                                it: the step is done at HEAD. It needs commits,
#                                except on a reopened step whose rework turned
#                                out to need none
#   task.sh step release <key> <unit> <step>
#                                the user saw a --stop step and let work go on;
#                                refused while the review due at it is not done
#   task.sh review start <key> <unit>
#                                begin, or begin again, the review that `next`
#                                names (review <step>); needs a clean worktree.
#                                It covers `from` — the previous review's `end`:
#                                of the last step before <step> that is a stop
#                                or has a review done (a stop released on 0.8.0
#                                has no review: its head); with none, the base
#                                of the unit's first step — to HEAD (`to`): the
#                                diff (two dots, as step diff) without lockfiles
#                                (*.lock, package-lock.json, npm-shrinkwrap.json,
#                                pnpm-lock.yaml, in any directory). Up to 1200
#                                lines it is <scratch>/review-<unit>-<step>.diff;
#                                longer, parts review-<unit>-<step>-<n>.diff
#                                (n from 1) cut between files, each at most 1200
#                                lines, except one file longer than that, which
#                                is a part of its own. The files of an earlier
#                                start of this review are removed first. Prints
#                                the path of each file, one per line; the
#                                review is `open`. Refused when no review is
#                                due, and when this one is in `rework` (its fix
#                                is in: close it, or take the blocker still
#                                open to the user)
#   task.sh review rework <key> <unit>
#                                the open review goes to `rework`, and its step
#                                is reopened as step build reopens it (the
#                                report retired too). Once per review: then
#                                exit 8
#   task.sh review done <key> <unit>
#                                close the review in `open` or `rework`: needs
#                                its step attested and the main session's
#                                triage, <scratch>/review-<unit>-<step>.md.
#                                Records `end` = HEAD: the next review of the
#                                unit starts there
#   task.sh steps <key>          JSON, one entry per unit with its steps (plus
#                                commits in the current pass, and whether the
#                                builder's report of this pass exists) and
#                                `next`, over the steps in order: "wait <unit>"
#                                (its parent has not merged), "create" (no
#                                worktree yet), "build <step>" (to build or to
#                                attest), "review <step>" (the review due at
#                                it), "stop <step>" (waits for the user); after
#                                the last step "push" (no PR yet), "follow" (a
#                                PR), "none" (a unit without steps: an adopted
#                                PR); "done". Resume reads it
#   task.sh put <key> <name>     write stdin to <scratch>/<name> and print the
#                                path: how the plan, a review's triage, findings
#                                for a builder, a PR block or a builder's report
#                                reach the scratch (the guard lets a quoted
#                                heredoc into this command through unread). Not
#                                the registry's own files (task.json, lock,
#                                active, moved, …), nor journal.log
#   task.sh decision <key> [--chosen | --ahead] [<file>]
#                                append a dated entry (the file, or stdin) to
#                                brief.md under "## Decisions — the user's";
#                                with --chosen under "## Chosen without the
#                                user"; with --ahead under "## May be decided
#                                without the user" — a choice a builder would
#                                stop on, the answer, its bounds, what still
#                                goes to the user. A heading missing from the
#                                brief is appended at its end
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
#   task.sh journal <key> [-n N] the journal's last N lines (20)
#   task.sh journal <key> --add <where> <who → whom> <what>
#                                a hand-off no script sees (a builder for a
#                                fix after the PR, a sub-agent restarted, a
#                                call to the user asked live, a severity
#                                promoted or demoted), appended as given.
#                                Neither form takes the lock
#   task.sh permissions <key>    the settings a run left alone in the
#                                background needs, as a JSON block with this
#                                repository's real paths, then two lines: the
#                                file it goes into, the repository's
#                                .claude/settings.local.json; and that such a
#                                run needs auto mode too, since in default mode
#                                compound commands and heredocs still prompt
#                                whatever the rules. Allowed: the task
#                                scripts as Bash(bash "<scripts dir>/*) and
#                                the cleanup script as Bash(bash "<plugin
#                                root>/skills/cleanup/scripts/cleanup.sh" *),
#                                with the opening quote of the path the skills
#                                call them by; Edit, Write and `git -C` in the
#                                worktrees dir, which is also an additional
#                                directory; each recorded check as an exact
#                                string; reading <real /tmp>/claude-<uid>,
#                                where background commands leave their
#                                output; `gh run list *`. A plugin under
#                                ${CLAUDE_CONFIG_DIR:-~/.claude}/plugins/cache/
#                                <marketplace>/<plugin>/<version>/ is installed:
#                                its version is printed as *, so an update
#                                keeps the rules; any other path (--plugin-dir)
#                                as it is. Reads only
#
# Journal (journal.sh): each hand-off below writes one line to
# <scratch>/journal.log — where · who → whom · what:
#   approve          - · user → architect · plan approved (<size>, <n> units)
#   step build       <unit>/<step> · architect → builder · build pass <n>, or
#                    rework pass <n> once the step has been attested
#                    (n = retired reports + 1)
#   step attest      <unit>/<step> · builder → architect · attested at <sha7>
#   step release     <unit>/<step> · user → architect · stop released
#   review start     <unit>/<step> · architect → critics ·
#                    review <from7>..<to7>[, <n> parts]
#   review rework    <unit>/<step> · critics → builder · rework round
#   review done      <unit>/<step> · critics → architect · review done at <sha7>
#   park             lift user: <where> · architect → user · <id>[: <note>];
#                    other lifts: <where> · architect → github ·
#                    <id> waits for <lift>
#   unpark           <where> · user → architect · <id> — when it was parked
#   activate         - · user → architect · task active here
#   deactivate       - · architect → user · task paused — when it was active
# A park's <where> is read from its id: the unit it names (<kind>:<unit>:…,
# or its PR URL), with the step when the id names one of its steps; else -.
# push.sh, pr.sh, follow.sh and excl.sh write their own lines, and a move
# of the task to another session writes - · session <old8> → session <new8> ·
# task moved here (<why>) — the guard's when it moves `active` (and the lock
# with it), task_lock's (common.sh) when the lock moves without the guard.
#
# Keys: an external tracker key lower-cased (abc-123), issue-<N>, pr-<N>, or
# t-<yyyymmdd>-<slug> for a task given as text. Matching of existing work is
# on exact tokens: the branch is the key or starts with "<key>-"; a body links
# the issue as "#N" or by URL, or names the tracker key as a word.
#
# Reviews: critics review a unit, not each step — before its push and at each
# stop. A review is recorded on the step it closes at, a stop or the unit's
# last step: `review: {from, to, end, status}`, status open → rework → done;
# `end` is where a done review left the unit, and the next review starts at
# the previous review's end: a later rework of that step moves its `head`, not
# the `end`. A review is due at a step that is attested, is the unit's last
# step or a stop not yet released, and whose review is not done, in a unit
# with no PR. Tasks started on 0.8.0: a step in status `review` reads as
# building, `rounds` is ignored.
#
# Exit codes: 0 ok · 1 git error · 2 not a git repo · 3 gh missing · 4 bad usage
#             · 6 jq missing · 7 a step or review command refused (the message
#             says why) · 8 the review has had its rework round · 9 the task
#             is driven by another live session, one this session does not
#             continue (task_lock in common.sh)

set -euo pipefail
. "$(dirname "$0")/common.sh"

usage() { die 4 "Usage: task.sh resolve|init|list|show|checks|unit|size|approve|step|review|steps|put|decision|park|unpark|seen|activate|deactivate|journal|permissions … (see the header)"; }
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die 2 "Not inside a git repository."
[ $# -ge 1 ] || usage
cmd="$1"; shift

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

# NEXT_JQ — jq definitions: `nxt($units)` on a unit is its `next` (see steps);
# `st` is a step's status, with 0.8.0's `review` read as building.
NEXT_JQ='
  def st: if .status == "review" then "building" else .status end;
  def due($u; $i): $u.pr == null and st == "done" and (.review.status // null) != "done"
    and ($i == ($u.steps | length) - 1 or (.stop and .released == null));
  def nxt($units): . as $u
    | if .status == "done" then "done"
      elif .worktree == null and .after != null and any($units[]; .slug == $u.after and .status != "done") then "wait \(.after)"
      elif .worktree == null then "create"
      else ((.steps // []) as $s
            | [range(0; $s | length) as $i | $s[$i]
               | if st == "planned" or st == "building" then "build \(.slug)"
                 elif due($u; $i) then "review \(.slug)"
                 elif .stop and .released == null then "stop \(.slug)"
                 else empty end] | first)
           // (if (.steps // []) | length == 0 then "none" elif .pr == null then "push" else "follow" end)
      end;'

# The step and review commands share these. They read key, dir, unit, step,
# u and s (the unit's and the step's index in task.json), st (the step's
# status) and wt.
clean() { [ -z "$(git -C "$wt" status --porcelain)" ] || die 7 "$wt has uncommitted changes: the builder commits its work first."; }

# reopen — a builder takes the step up again (step build, review rework): the
# report it wrote so far is retired to the first free
# report-<unit>-<step>.<n>.md, an attested step starts a new pass at HEAD, and
# the step is building.
reopen() {
  local r="$dir/report-$unit-$step" n=1
  if [ -e "$r.md" ]; then
    while [ -e "$r.$n.md" ]; do n=$((n + 1)); done
    mv "$r.md" "$r.$n.md"
  fi
  if [ "$st" = done ]; then
    task_set "$key" ".units[$u].steps[$s].from = \$h" --arg h "$(git -C "$wt" rev-parse HEAD)"
  fi
  task_set "$key" ".units[$u].steps[$s].status = \"building\""
}

# review_diff <from> <to> — the critics' diff of the review at the step,
# whole or in parts (see review start); prints the path of each file and sets
# PARTS to their number.
review_diff() {
  local p="$dir/review-$unit-$step" f n tmp list
  rm -f "$p.diff"
  for f in "$p"-*.diff; do
    n="${f#"$p"-}"; n="${n%.diff}"
    case "$n" in ""|*[!0-9]*) ;; *) rm -f "$f" ;; esac
  done
  tmp="$(mktemp "$p.XXXXXX")"
  if ! git -C "$wt" diff --no-ext-diff --no-color "$1" "$2" -- \
         ':(exclude,glob)**/*.lock' ':(exclude,glob)**/package-lock.json' \
         ':(exclude,glob)**/npm-shrinkwrap.json' ':(exclude,glob)**/pnpm-lock.yaml' > "$tmp"; then
    rm -f "$tmp"; die 1 "Could not diff $1..$2 in $wt."
  fi
  if [ "$(wc -l < "$tmp")" -le 1200 ]; then
    mv "$tmp" "$p.diff"; printf '%s\n' "$p.diff"; PARTS=1; return 0
  fi
  # A part takes whole files while they fit; a file that alone exceeds the
  # limit is a part of its own.
  list="$(awk -v max=1200 -v p="$p" '
    function part(  i) {
      if (len == 0) return
      if (cur > 0 && cur + len > max) { close(out); n++; cur = 0 }
      if (cur == 0) { out = p "-" n ".diff"; print out }
      for (i = 1; i <= len; i++) print buf[i] > out
      cur += len; len = 0
    }
    BEGIN { n = 1 }
    /^diff --git / { part() }
    { buf[++len] = $0 }
    END { part(); close(out) }' "$tmp")"
  rm -f "$tmp"
  printf '%s\n' "$list"
  PARTS="$(printf '%s\n' "$list" | grep -c . || true)"
}

# where_of <id> — a parked id's place in the journal: <unit>/<step> or <unit>
# when the id names a unit (as <kind>:<unit>:… or by the unit's PR URL), else -.
where_of() {
  jq -r --arg id "$1" '($id | split(":")) as $p
    | first((.units[] | select(.pr != null) | .pr as $pr
             | select(($id | endswith($pr)) or ($id | contains($pr + ":"))) | .slug),
            (.units[] | select(($p | length) > 1 and $p[1] == .slug)
             | if ($p | length) > 2 and any((.steps // [])[]; .slug == $p[2]) then "\(.slug)/\($p[2])" else .slug end),
            "-")' "$(task_dir "$key")/task.json"
}

# short <sha> — the 7-character form the journal shows.
short() { printf '%s\n' "${1:0:7}"; }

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
      d="$(task_driver "$(jq -r .key "$f")")"
      jq -r --argjson d "$d" --arg id "$(journal_session "$(jq -r '.session // ""' <<<"$d")")" '
        "\(.key)\t\(.source.kind) \(.source.ref)\t" + ([.units[] | "\(.slug)=\(.pr // "no PR")"] | join(", "))
        + "\tdriver " + (if $d == null then "none" elif ($d.alive | not) then "gone"
                         else "\($id) alive" + (if $d.drives then " drives" else "" end) end)' "$f"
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
    task_journal "$key" - "user → architect" "plan approved ($(task_get "$key" '"\(.size), \(.units | length) unit\(if (.units | length) == 1 then "" else "s" end)"'))"
    printf 'plan of %s approved\n' "$key" ;;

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
    task_lock "$key"
    case "$verb" in
      add)
        stop=false
        case "${1:-}" in --stop) stop=true ;; "") ;; *) usage ;; esac
        [ -z "$s" ] || die 4 "Step $step already exists in unit $unit."
        # An added step makes the step under review no longer the unit's last:
        # a second review could then open while this one is under way, and
        # review rework and done act on the first they find by index.
        ! jq -e ".units[$u].steps // [] | any(.[]; .review.status == \"open\" or .review.status == \"rework\")" "$file" >/dev/null \
          || die 7 "A review of $unit is open or in rework: the plan change waits for it to close (task.sh review done)."
        task_set "$key" ".units[$u].steps = ((.units[$u].steps // []) + [{slug: \$s, stop: (\$stop == \"true\"), status: \"planned\",
                          base: null, from: null, head: null, builder: null, released: null, review: null}])" \
          --arg s "$step" --arg stop "$stop" ;;
      drop)
        [ "$st" = planned ] || die 7 "Step $step is $st: only a step nobody has started is dropped."
        task_set "$key" ".units[$u].steps |= map(select(.slug != \$s))" --arg s "$step" ;;
      agent)
        [ $# -eq 1 ] && [ -n "$1" ] || usage
        task_set "$key" ".units[$u].steps[$s].builder = \$a" --arg a "$1" ;;
      build)
        [ $# -eq 0 ] || usage
        jq -e '.approved != null' "$file" >/dev/null || die 7 "The plan of $key is not approved; no code before that (task.sh approve)."
        # A step in `review` (0.8.0) is being built too.
        jq -e --arg s "$step" ".units[$u].steps | all(.[]; .slug == \$s or .status == \"planned\" or .status == \"done\")" "$file" >/dev/null \
          || die 7 "Another step of $unit is being built; a unit works one step at a time."
        jq -e ".units[$u].steps[:$s] | all(.[]; .status == \"done\" and ((.stop | not) or .released != null))" "$file" >/dev/null \
          || die 7 "A step before $step is not attested, or its stop is not released by the user."
        if [ "$st" = planned ]; then
          start="$(git -C "$wt" rev-parse HEAD)"
          if [ "$s" = 0 ]; then
            start="$(git -C "$wt" merge-base HEAD "origin/$(task_get "$key" .base)" 2>/dev/null || printf '%s' "$start")"
          fi
          task_set "$key" ".units[$u].steps[$s] |= (.base = \$b | .from = \$b)" --arg b "$start"
        fi
        reopen
        # The pass: retired reports + 1. A step attested before is reworked.
        n=1; while [ -e "$dir/report-$unit-$step.$n.md" ]; do n=$((n + 1)); done
        pass=build; [ -z "$(task_get "$key" ".units[$u].steps[$s].head // empty")" ] || pass=rework
        task_journal "$key" "$unit/$step" "architect → builder" "$pass pass $n" ;;
      diff)
        from="$(task_get "$key" ".units[$u].steps[$s].from // empty")"
        [ -n "$from" ] || die 7 "Step $step has not been started (task.sh step build)."
        git -C "$wt" diff "$from" HEAD > "$dir/step-$unit-$step.diff"
        printf '%s\n' "$dir/step-$unit-$step.diff" ;;
      attest)
        # `review`: a step of a task started on 0.8.0, read as building.
        case "$st" in building|review) ;; *) die 7 "Step $step is $st: nothing to attest." ;; esac
        clean
        from="$(task_get "$key" ".units[$u].steps[$s].from")"
        # A reopened step (it has a head) may turn out to need no change.
        [ "$(git -C "$wt" rev-list --count "$from..HEAD")" -gt 0 ] \
          || [ -n "$(task_get "$key" ".units[$u].steps[$s].head // empty")" ] \
          || die 7 "Step $step has no commits since $from: nothing to attest."
        head="$(git -C "$wt" rev-parse HEAD)"
        task_set "$key" ".units[$u].steps[$s] |= (.status = \"done\" | .head = \$h)" --arg h "$head"
        task_journal "$key" "$unit/$step" "builder → architect" "attested at $(short "$head")" ;;
      release)
        jq -e ".units[$u].steps[$s] | .status == \"done\" and .stop" "$file" >/dev/null \
          || die 7 "Step $step is not an attested stop: nothing to release."
        jq -e ".units[$u].pr != null or .units[$u].steps[$s].review.status == \"done\"" "$file" >/dev/null \
          || die 7 "The review of $unit at $step is not done: it comes before the stop is shown and released (task.sh review start, review done)."
        task_set "$key" ".units[$u].steps[$s].released = \$d" --arg d "$(date +%Y-%m-%d)"
        task_journal "$key" "$unit/$step" "user → architect" "stop released" ;;
      *) usage ;;
    esac ;;

  review)
    [ $# -eq 3 ] || usage
    verb="$1"; key="$2"; unit="$3"
    case "$unit" in ""|*[!a-z0-9-]*) die 4 "A unit slug is lower-case letters, digits and dashes: $unit" ;; esac
    dir="$(task_dir "$key")"; file="$dir/task.json"
    [ -f "$file" ] || die 4 "No task $key in this repository."
    u="$(task_get "$key" "[.units[].slug] | index(\"$unit\") // empty")"
    [ -n "$u" ] || die 4 "No unit $unit in task $key."
    wt="$(task_get "$key" ".units[$u].worktree // empty")"
    case "$verb" in start|rework|done) ;; *) usage ;; esac
    { [ -n "$wt" ] && [ -d "$wt" ]; } || die 7 "Unit $unit has no worktree yet: wt.sh create $key $unit."
    task_lock "$key"
    # The review at hand: for start the one `next` names; else the one under way
    # (a unit has at most one: a stop is released only once its review is done,
    # and no step is added while one is under way).
    case "$verb" in
      start)
        next="$(jq -r "$NEXT_JQ .units as \$units | .units[$u] | nxt(\$units)" "$file")"
        case "$next" in "review "*) ;; *) die 7 "No review is due in unit $unit: next is \"$next\"." ;; esac
        s="$(task_get "$key" "[.units[$u].steps[].slug] | index(\"${next#review }\")")" ;;
      rework)
        s="$(task_get "$key" "[(.units[$u].steps // [])[] | .review.status] | index(\"open\") // empty")"
        if [ -z "$s" ]; then
          jq -e ".units[$u].steps // [] | any(.[]; .review.status == \"rework\")" "$file" >/dev/null \
            && die 8 "The review of $unit has had its rework round: check the fix by its delta, then close the review (task.sh review done) or take the blocker still open to the user."
          die 7 "No review of $unit is open (task.sh review start)."
        fi ;;
      done)
        s="$(task_get "$key" "[(.units[$u].steps // [])[] | .review.status | . == \"open\" or . == \"rework\"] | index(true) // empty")"
        [ -n "$s" ] || die 7 "No review of $unit is under way: nothing to close (task.sh review start)." ;;
    esac
    step="$(task_get "$key" ".units[$u].steps[$s].slug")"
    st="$(task_get "$key" ".units[$u].steps[$s].status")"
    case "$verb" in
      start)
        [ "$(task_get "$key" ".units[$u].steps[$s].review.status // empty")" != rework ] \
          || die 7 "The review of $unit at $step has had its rework round and the fix is attested: close it (task.sh review done), or take the blocker still open to the user."
        clean
        # The previous review's end: of the last earlier step that is a stop or
        # has a review done (a last step after which the plan added steps). A
        # later rework of that step moves its head, not the end; a stop
        # released on 0.8.0 has no review, its head then.
        from="$(task_get "$key" ".units[$u].steps as \$t | ([\$t[:$s][] | select(.stop or .review.status == \"done\")] | last) as \$p
                               | (if \$p == null then \$t[0].base else (\$p.review.end // \$p.head) end) // empty")"
        [ -n "$from" ] || die 7 "Unit $unit has no recorded start to review from."
        to="$(git -C "$wt" rev-parse HEAD)"
        review_diff "$from" "$to"
        task_set "$key" ".units[$u].steps[$s].review = {from: \$f, to: \$t, status: \"open\"}" --arg f "$from" --arg t "$to"
        what="review $(short "$from")..$(short "$to")"; [ "$PARTS" -le 1 ] || what="$what, $PARTS parts"
        task_journal "$key" "$unit/$step" "architect → critics" "$what" ;;
      rework)
        task_set "$key" ".units[$u].steps[$s].review.status = \"rework\""
        reopen
        task_journal "$key" "$unit/$step" "critics → builder" "rework round" ;;
      done)
        [ "$st" = done ] || die 7 "Step $step is being built: attest it before the review closes (task.sh step attest)."
        [ -s "$dir/review-$unit-$step.md" ] \
          || die 7 "No triage of this review: put it into $dir/review-$unit-$step.md first (task.sh put $key review-$unit-$step.md)."
        end="$(git -C "$wt" rev-parse HEAD)"
        task_set "$key" ".units[$u].steps[$s].review |= (.status = \"done\" | .end = \$e)" --arg e "$end"
        task_journal "$key" "$unit/$step" "critics → architect" "review done at $(short "$end")" ;;
    esac ;;

  steps)
    [ $# -eq 1 ] || usage
    key="$1"; dir="$(task_dir "$key")"
    [ -f "$dir/task.json" ] || die 4 "No task $key in this repository."
    # What only git and the scratch know: commits of the current pass, the report.
    # Joined with a unit separator: tabs would fold an empty field away.
    extra="$(task_get "$key" '.units[] | . as $u | (.steps // [])[] | [$u.slug, .slug, ($u.worktree // ""), (.from // "")] | join("\u001f")' \
      | while IFS=$'\037' read -r unit step wt from; do
          n=null
          if [ -n "$wt" ] && [ -n "$from" ] && [ -d "$wt" ]; then n="$(git -C "$wt" rev-list --count "$from..HEAD" 2>/dev/null || echo null)"; fi
          r=false; [ -f "$dir/report-$unit-$step.md" ] && r=true
          jq -n -c --arg k "$unit/$step" --argjson n "$n" --argjson r "$r" '{key: $k, commits: $n, report: $r}'
        done | jq -s -c 'map({(.key): {commits, report}}) | add // {}')"
    jq --argjson x "$extra" "$NEXT_JQ"'
      .units as $units
      | {key, size: (.size // null), approved: (.approved // null),
         units: [.units[] | . as $u
                 | .steps = [(.steps // [])[] | . + ($x["\($u.slug)/\(.slug)"] // {}) | .status = st]
                 | .next = ($u | nxt($units))]}' "$dir/task.json" ;;

  put)
    [ $# -eq 2 ] || usage
    dir="$(task_dir "$1")"; name="$2"
    [ -f "$dir/task.json" ] || die 4 "No task $1 in this repository."
    case "$name" in
      ""|.*|*[!A-Za-z0-9._-]*|task.json|ledger.json|lock|active|moved|journal.log|*.pid|*.lock)
        die 4 "Not a file to put into the scratch: $name" ;;
    esac
    tmp="$(mktemp "$dir/$name.XXXXXX")"
    cat > "$tmp" && mv "$tmp" "$dir/$name"
    printf '%s\n' "$dir/$name" ;;

  decision)
    [ $# -ge 1 ] || usage
    key="$1"; shift; heading="## Decisions — the user's"
    case "${1:-}" in
      --chosen) heading="## Chosen without the user"; shift ;;
      --ahead)  heading="## May be decided without the user"; shift ;;
    esac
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
    key="$1"
    ledger_update "$key" '.parked = ([.parked[] | select(.id != $id)] + [{id: $id, lift: $lift, note: $note}])' \
      --arg id "$2" --arg lift "$3" --arg note "${4:-}"
    if [ "$3" = user ]; then
      task_journal "$key" "$(where_of "$2")" "architect → user" "$2${4:+: $4}"
    else
      task_journal "$key" "$(where_of "$2")" "architect → github" "$2 waits for $3"
    fi ;;

  unpark)
    [ $# -eq 2 ] || usage
    key="$1"; was=no
    jq -e --arg id "$2" 'any(.parked[]; .id == $id)' "$(task_dir "$key")/ledger.json" >/dev/null 2>&1 && was=yes
    ledger_update "$key" '.parked = [.parked[] | select(.id != $id)]' --arg id "$2"
    [ "$was" = no ] || task_journal "$key" "$(where_of "$2")" "user → architect" "$2" ;;

  seen)
    [ $# -ge 2 ] || usage
    key="$1"; shift
    ledger_update "$key" '.seen = (.seen + $ids | unique)' --argjson ids "$(jq -n -c '$ARGS.positional' --args "$@")" ;;

  activate)
    [ $# -eq 1 ] || usage
    task_lock "$1"
    printf '%s\n' "${CLAUDE_CODE_SESSION_ID:-shell-$PPID}" > "$(task_dir "$1")/active"
    task_journal "$1" - "user → architect" "task active here"
    printf 'task %s is active in this session\n' "$1" ;;

  deactivate)
    [ $# -eq 1 ] || usage
    if [ -e "$(task_dir "$1")/active" ]; then
      rm -f "$(task_dir "$1")/active"
      task_journal "$1" - "architect → user" "task paused"
    fi
    printf 'task %s is no longer active\n' "$1" ;;

  journal)
    [ $# -ge 1 ] || usage
    key="$1"; shift; log="$(task_dir "$key")/journal.log"
    [ -f "$(task_dir "$key")/task.json" ] || die 4 "No task $key in this repository."
    case "${1:-}" in
      --add) [ $# -eq 4 ] || usage
             task_journal "$key" "$2" "$3" "$4" ;;
      -n)    [ $# -eq 2 ] || usage
             case "$2" in ""|*[!0-9]*) die 4 "-n needs a whole number of lines: $2" ;; esac
             [ ! -f "$log" ] || tail -n "$2" "$log" ;;
      "")    [ ! -f "$log" ] || tail -n 20 "$log" ;;
      *)     usage ;;
    esac ;;

  permissions)
    [ $# -eq 1 ] || usage
    file="$(task_dir "$1")/task.json"
    [ -f "$file" ] || die 4 "No task $1 in this repository."
    # A rule matches the command as the skills write it: the path the script
    # was called by, symlinks kept, with the quote that opens it.
    root="$(CDPATH='' cd -- "$(dirname "$0")" && pwd)"; root="${root%/skills/task/scripts}"
    cache="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"; cache="${cache%/}/plugins/cache/"
    case "$root" in
      "$cache"?*)
        IFS=/ read -r market plugin version rest <<<"${root#"$cache"}"
        if [ -n "$market" ] && [ -n "$plugin" ] && [ -n "$version" ] && [ -z "$rest" ]; then
          root="$cache$market/$plugin/*"
        fi ;;
    esac
    wts="$(task_wt_dir)"
    jq -n --arg r "$root" --arg w "$wts" --arg o "$(CDPATH='' cd -P /tmp && pwd -P)/claude-$(id -u)" \
      --argjson c "$(jq -c '.checks // []' "$file")" '
      {permissions: {
         allow: (["Bash(bash \"\($r)/skills/task/scripts/*)",
                  "Bash(bash \"\($r)/skills/cleanup/scripts/cleanup.sh\" *)",
                  "Edit(/\($w)/**)", "Write(/\($w)/**)", "Bash(git -C \($w)/*)"]
                 + [$c[] | "Bash(\(.))"]
                 + ["Read(/\($o)/**)", "Bash(gh run list *)"]),
         additionalDirectories: [$w]}}'
    printf 'It goes into %s/.claude/settings.local.json, merged with what that file holds.\n' "$(task_main)"
    printf '%s\n' "A run left alone needs auto mode as well (claude --permission-mode auto, or Shift+Tab to it): in default mode compound commands and heredocs still prompt, whatever the rules, and nobody is there to answer." ;;

  *) usage ;;
esac
