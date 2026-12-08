---
name: code-review
description: >-
  Curation-first code review of a pull request or of local changes: collects
  the diff, reads full file context, reviews in ordered
  passes with severity and confidence, optionally adds an independent second
  pass. On a PR the findings go into the reviewer's GitHub draft review, where
  the reviewer curates them with `ai:` comments and submits it themselves;
  after the submit it follows the PR and re-reviews what changed. Use when
  asked to review or re-review a PR, review changes or a diff, or check code
  before merge.
argument-hint: "[pr-number | pr-url] [--quick]"
allowed-tools: Read, Grep, Glob, Bash, Agent, AskUserQuestion, Artifact
---

# Code review

You run a **workflow**: collect the diff, build real context around it, review
it against the rubric. On a PR the findings then go into the reviewer's draft
review on GitHub, and you keep editing that draft on the reviewer's `ai:`
comments until they submit it; then you follow the PR and re-review what
changed when the author asks again. Every finding is located (`file:line`) and
concrete.

Files bundled with this plugin:

- `${CLAUDE_SKILL_DIR}/references/rubric.md` — what counts as a finding and
  what is not raised, the ordered passes, the frontend layer, severity and
  confidence, the finding format. Read before pass 1.
- `${CLAUDE_SKILL_DIR}/references/draft-loop.md` — the draft loop: the session
  commands, the watcher and its lines, a pass over the draft commands, after a
  push, merging threads, *Validate*. Read it before you handle a session
  command (`watch`, `sync`, `pause`, `validate draft`, `re-review`, `stop`, a
  request across the whole draft — in English or Russian) or a watcher line,
  whenever its text is not in front of you: the loop runs for hours, and an
  earlier read may be gone from the context.
- `${CLAUDE_SKILL_DIR}/references/re-review.md` — *Re-review*: how a re-review
  differs from a first review. Read when Step 1 prints `### SINCE:`, on
  `REREQUESTED` or on `re-review`.
- `${CLAUDE_SKILL_DIR}/references/verifier.md` — the role of the critics that
  check findings in Step 6. You pass its path; the critics read it.
- `${CLAUDE_SKILL_DIR}/scripts/collect-diff.sh` — collects the diff (Step 1).
- `${CLAUDE_SKILL_DIR}/scripts/draft.sh` — reads and edits the reviewer's draft
  review and follows the PR (Steps 3, 8, the draft loop, *Re-review*). Its
  header documents the subcommands, the comment kinds, the guards and the
  watcher's lines.
- `${CLAUDE_PLUGIN_ROOT}/skills/cleanup/scripts/cleanup.sh` — removes the
  review's scratch at the end (*Cleanup*).
- `${CLAUDE_PLUGIN_ROOT}/skills/review-artifacts/SKILL.md` — screenshot pairs
  and configs on an artifact page, for a thread that asks for artifacts
  (the draft loop). Read only then.

`<skill-dir>` in `references/` is `${CLAUDE_SKILL_DIR}`: the path is filled in
only in this file and is not in the Bash environment, so where a file in
`references/` writes `<skill-dir>`, put the path in. `<pr>` below and in
`references/` is the PR URL from `### TARGET:` — always the URL, never a bare
number, which would resolve against whatever repository the current directory
is in. `<scratch>` is the `### SCRATCH:` dir, `<head-sha>` the commit in
`### WORKTREE:`. `ai:` stands for any
command prefix `draft.sh` accepts: `ai:`, `ии:`, and both typed in the other
keyboard layout (`фш:`, `bb:`, `фшЖ`, `bb^`); `draft.sh state` marks all of
them `cmd`.

## Invariants

- **Working language is Russian.** Everything you tell the reviewer in your own
  words — in the conversation and in your `🤖💬` replies in the draft — is
  Russian. The skill's fixed lines are English and printed word for word, only
  the `<…>` filled in: *The closing message*, *Commands*, the
  `Dropped on verification:` list (Step 6), and in
  `${CLAUDE_SKILL_DIR}/references/draft-loop.md` the pass report, the event
  lines and the last line of *Validate*.
- **On a PR the session stays short.** The findings live in the draft; the
  session gets the fixed lines, errors, answers to the reviewer's questions,
  the findings that cannot go into the draft (files outside the diff), and the
  findings Verify dropped (Step 6).
- **Comment language** is the language of the findings in the draft only.
  Resolved in Step 2.
- **Style, everywhere** — the dump, the questions, the findings, the replies:
  dry and businesslike, no slang, only the matter at hand. The code under review
  is neither praised nor graded; a finding states the problem, why it matters,
  and the fix.
- **Severity tags** are `🔴 blocker` · `🟠 should-fix` · `🔵 nit` · `❓ question`:
  emoji, then the English term, unchanged in the dump and in the draft,
  whatever the comment language.
- **Draft only.** You write into the reviewer's pending review and never submit
  it; the reviewer submits in GitHub and writes the summary there. A draft they
  already started is joined, not replaced. Submitted comments are never touched;
  a reply to one goes into the draft too.
- **Markers.** `🤖 **AI generated**` opens every finding in the draft
  (`draft.sh add` prepends it when missing; write it anyway). `🤖💬` opens every
  reply you write in a thread; replies are temporary and go once the thread is
  resolved.
- **The reviewer's own comments** (`own` in `draft.sh state`) are their review:
  you never delete one and rewrite one only on an `ai:` command in its thread.

## Arguments (`$ARGUMENTS`)

| Argument | Effect |
|---|---|
| `<number>` / `#<number>` / `<pr-url>` | PR mode (needs `gh`): findings go into the reviewer's draft (Step 8 and the draft loop). Omitted → local mode: everything not yet in `origin/<default>` — the branch's commits, uncommitted changes and untracked files. |
| `--quick` | Single pass, dump the findings, stop: no prompts, no second pass, no Verify, no draft. |

`--quick` is on only when the flag is in `$ARGUMENTS`. Nothing else turns it
on, and nothing else skips the Step 2 prompt: not the environment, not a guess
that the reviewer cannot answer. Without the flag the run is the full flow
(Steps 2–8 and the draft loop), and the prompt is asked and waited for.

## Step 1 — Collect

The invocation's arguments are `$ARGUMENTS`. Pass each of them to the
collector in single quotes — an unquoted `#123` would start a shell comment and
silently turn the run into a local review:

```
bash "${CLAUDE_SKILL_DIR}/scripts/collect-diff.sh" '<argument>' …
```

The script skips the skill's own flags, detects the mode (`### MODE:` header)
and, in PR mode, prints the title, body, and every comment already on the PR.
Its exit codes:

- `3` — `gh` is missing. Stop the workflow and tell the reviewer exactly this,
  nothing more:
  > GitHub CLI (`gh`) is required to review a pull request but was not found.
  > Install it: https://cli.github.com/
- `1` / `2` / `4` / `5` — `gh` failed (no such PR, not logged in) / not a git
  repository / bad argument, or the PR's scratch belongs to another PR /
  nothing to review. Relay the script's message in Russian and stop.

`### SCRATCH:` is the one place for this review's files — the batch, artifact
pages' screenshots and worktrees; write nothing for the review to `/tmp`. In PR
mode, `### WORKTREE:` is a checkout of the PR head made for this review.
For the whole run — passes, second pass, draft loop — read and grep the PR's
files there, never in the current checkout: it may be on another branch.

`### NOTE:` lines: the head could not be checked out → review from the diff
alone and say so in one Russian line; `head/` was kept because it has local
changes → its files may be older than the PR, say so; the scratch of other
reviews → mention it once, in Step 2's message.

`### SINCE:` means the reviewer has already reviewed the code of this PR (a
bare thread reply does not count): the run is a re-review; read
`${CLAUDE_SKILL_DIR}/references/re-review.md`.

## Step 2 — Configuration (one prompt)

Skip under `--quick` (no second pass, no focus areas), and in a re-review
started by the watcher or by `re-review`
(`${CLAUDE_SKILL_DIR}/references/re-review.md`).

Show the reviewer, in Russian, the mode and target, the changed files (count and
the notable ones), the PR title or branch name, and the other reviews' scratch
if a note named it. Then ask **three questions
in a single `AskUserQuestion` call**:

1. **Второй проход** — `да` / `нет`, default `нет` (Step 5).
2. **Язык комментариев** — `Русский` / `English` / other via the free-text
   field. Default: the `comment-language:` line of the conventions layer
   (Step 3), else English. Pre-select it.
3. **На что смотреть особенно** — `Нет` (default), `Корректность`, `Тесты`, or
   the reviewer types their own focus in the free-text field (a file, a module,
   a risk: «права доступа в admin/»). Whatever they type is the focus areas.

Restate the resolved values in one Russian line and continue.

## Step 3 — Context

A hunk is not enough to judge a change.

- **Read every changed file in full** (`Read`; in PR mode under
  `### WORKTREE:`), and every path under
  `### UNTRACKED FILES`. Apply the noise rules from the rubric.
- **Follow the change outward:** `Grep` / `Glob` for callers of changed
  functions, the types involved, sibling modules, existing tests.
- **Write the intent statement** — two or three sentences on what the change is
  for, from `### PR TITLE` / `### PR BODY` in PR mode, or from the branch name
  and `git log` locally. It anchors pass 1 and briefs the second pass and the
  verifiers.
- **`### EXISTING COMMENTS`** is what is already raised on the PR. A point made
  there is not a new finding; mention it only when you add something to it.
- **The reviewer's draft** (PR mode). The reviewer may be reviewing in
  parallel, and their draft comments are context too:
  ```
  bash "${CLAUDE_SKILL_DIR}/scripts/draft.sh" state <pr>
  ```
  A point one of their `own` comments already makes is not a new finding. When
  `state` has a `warning` (more than 100 threads), relay it in one line:
  commands in older threads will not be seen.
- **Project conventions layer.** A repo may add its own rules at
  `.claude/skills/code-review-conventions/SKILL.md`; the rubric is the base,
  the layer adds to and overrides it, and wins on any direct conflict. A
  `comment-language: <value>` line in it sets the repo's default for Step 2.
  ```!
  cat .claude/skills/code-review-conventions/SKILL.md 2>/dev/null || echo "(no project conventions layer)"
  ```

## Step 4 — Pass 1

Read `${CLAUDE_SKILL_DIR}/references/rubric.md` and work its passes in order
over the context from Step 3, focus areas at elevated priority. Hold the
findings until Step 7, or Step 8 on a PR.

## Step 5 — Second pass (only if chosen in Step 2)

An independent opinion, unanchored by pass 1. Spawn one sub-agent with the
`Agent` tool. Its brief contains:

- the absolute paths of `rubric.md` and of the conventions layer (if any) — it
  reads them itself;
- what to read: in PR mode the worktree path and `gh pr diff <pr>` for the
  diff — it must not run the collector, which would move the worktree under
  you; in local mode the exact collector command from Step 1. Either way it
  reads the changed files in full;
- the intent statement and the focus areas (as elevated priorities to
  scrutinize, not as findings to confirm);
- the return format: the rubric's finding format, numbered, in Russian.

The brief carries none of pass 1's findings — an uncontaminated look is the
whole point.

**Merge** the two lists into one:

- **Corroborated** (same file, ~same line, same root cause): keep one entry,
  confidence `high`, append `✓✓ подтверждено обоими проходами`.
- **Singletons**: keep, mark «только проход 1» / «только проход 2», and judge on
  the merits — a singleton is a signal, not a verdict.
- **Nits**: at most five in the merged list, the ones that matter most. The
  rubric's cap is for the review, and two passes can bring five each.
- **In a re-review**: keep second-pass findings only on the delta when Step 1
  prints one, and none of its nits, as for pass 1
  (`${CLAUDE_SKILL_DIR}/references/re-review.md`). The second pass gets the
  whole diff and does not read re-review.md.

## Step 6 — Verify (full flow)

Skip under `--quick`, and in PR mode without `### WORKTREE:` or with a note
that `head/` was kept for its local changes: there the critics would read
files that may not be the PR's, so the findings stay as they are.

A `blocker` or `should-fix` that does not hold costs the author a fix that
changes nothing and the review the reviewer's trust; a true one survives an
attempt to refute it. So every `blocker` and `should-fix` of the list, `✓✓`
included — two passes can share a misreading — goes to a `korvin89:critic`
sub-agent that tries to refute it from the code. Questions and nits are not
verified.

Start one critic per finding, all in one message, so they run side by side.
Beyond 8 findings, the findings of one file share a critic; while there are
more than 8 such groups, merge the two smallest. Each finding still gets its
own verdict.

Each brief is this template with every `<…>` filled in. Nothing else of the
review goes into it — no other findings, no notes from the passes, no
confidence, which carries their agreement: the critic judges the finding
against the code alone. The intent goes in from its source as well as in your
words: the critic cannot read the PR or the commits, and an intent you misread
would test a finding against the same misreading.

```
Your role: ${CLAUDE_SKILL_DIR}/references/verifier.md — read it first.

Code: <absolute path — ### WORKTREE: in PR mode, the repository root locally>
Read and search the code only under this path: your working directory may be
another checkout. A file this brief names by its path is read where it is.

Intent of the change: <### PR TITLE and ### PR BODY in PR mode, the branch name and commit messages locally; then the intent statement from Step 3>

Asked for by the reviewer: <N: the focus area that names the old code finding N is about, or the conventions-layer rule that brings such problems back; one line per such finding, and no line at all when no finding rests on such a request>

Conventions layer: <its absolute path; this line only when a finding rests on a rule in it>

Changed files:
<each changed file with the new-side line ranges of its hunks, from the "@@ … +c,d @@" headers of ### DIFF — of ### DELTA in a re-review that prints one; then each path under ### UNTRACKED FILES marked "untracked, new">

Findings:
<N. the finding as written — tag, path:line, problem, why, fix — without its confidence and without the ✓✓ or «только проход» tail; one per finding given to this critic, numbered from 1>

Diff:
<for each changed file the findings name: its path, then its hunks copied from ### DIFF — from ### DELTA in a re-review that prints one; for an untracked file, "untracked: the whole file is new">
```

Each verdict changes the list:

- `confirmed` — the finding stays; a detail the critic names as off (the
  line, the example, the form of the failure) is corrected.
- `refuted` — the finding is dropped and listed below.
- `unclear` — the finding becomes a `❓ question` that asks for what the
  critic said would settle it.

An `unclear` whose only open point is whether the change reaches the line is
yours to settle from Step 1's diff (`### DELTA` in a re-review that prints
one), not a question to the author, who would be asked what the diff already
shows: it reaches — the finding stays as it was; it does not — the finding is
dropped and listed below, with that reason.

A critic that fails, or gives a finding no verdict, leaves that finding as it
was. A `refuted` that cites no line counts as no verdict: the reviewer could
not check it.

Refuted findings are shown in the session, never in the draft: in local mode
after the dump (Step 7), on a PR after *The closing message*. One line each,
and nothing at all when none was refuted:

```
Dropped on verification:
<path:line> — <why it does not hold, in Russian, with the path:line the critic cited>
```

rubric.md's rule against mentioning what was left out covers the findings and
the review's text, not this list: it is the check's own report, so the
reviewer sees what the check removed and can catch a wrong refutation.

## Step 7 — Dump (`--quick` and local mode)

On a PR without `--quick` skip this step: the findings go into the draft, not
into the session.

Present **all** findings in one batch, numbered from 1, in the rubric's finding
format and order. Open with `🤖 **AI generated**`.

Style per the invariants: each finding states what is wrong, why it matters,
and the fix. Uncertainty is expressed through `question` and the confidence
axis, not through softened wording. When a real review found nothing worth
raising, say so in one line. When Verify (Step 6) refuted a finding, the
`Dropped on verification:` list follows.

Under `--quick`, or outside PR mode, stop here (a `--quick` PR run removes its
worktree first — see *Cleanup*).

## Step 8 — Into the draft (PR mode)

No approval step: the draft is visible only to the reviewer until they submit
it, and curation happens there.

1. **Re-read the draft** (`draft.sh state <pr>`): the reviewer may have added
   comments while you reviewed, and an earlier run may have left findings
   there. Leave out a finding that an `own` comment or an `ai` finding already
   makes (same place, same point).
2. **Render** each remaining finding in the comment language, style per the
   invariants: marker, severity tag, problem, why, fix; confidence and `✓✓`
   removed. One finding is one thread.
3. **Add** them in one call:

   ```json
   { "comments": [ { "path": "src/x.ts", "line": 42, "body": "🤖 **AI generated**\n\n🔴 **blocker** — …" } ] }
   ```

   ```
   bash "${CLAUDE_SKILL_DIR}/scripts/draft.sh" add <pr> <scratch>/batch.json --head <head-sha>
   ```

   `line` is the new-side line. A line outside the diff becomes a file-level
   thread; a finding in a file outside the diff is skipped — it goes into
   *The closing message* in full, for the summary the reviewer writes at
   submit. Leave out
   `--head` only when there is no `### WORKTREE:`. Exit codes:
   - `8` — the PR head moved since Step 1 and nothing was added. Tell the
     reviewer, run Step 1 again (the worktree moves to the new head), check
     every finding's line and text against the new code, then add. Step 6
     does not run again: the findings were verified, and this check catches
     what the push changed.
   - `1` after some `added` lines — part of the batch went in. Run `state` and
     add only the findings that are not there; never re-run the whole batch.
   - `5` — nothing to add.
4. **Close** with *The closing message*.

Then wait: nothing polls GitHub until the reviewer says `watch`. The draft
loop (`${CLAUDE_SKILL_DIR}/references/draft-loop.md`) is driven by the
session commands below, also when no finding went in — the reviewer can
still call you with `ai:` from their own comments.

### The closing message

After a review, exactly this — no findings, no counts — and after it only the
two lists at the end of this section; `<Commands>` is the block from
*Commands*:

```
Review is in your draft: <pr>/files — submit it yourself.
Watching is off: say `watch` and I will act on your commands in the draft.

<Commands>
```

When nothing went into the draft, the first line is
`Review found nothing to add: <pr>/files`. A re-review the reviewer started
with the skill closes the same way, with `Re-review` for `Review`. A re-review
started by the watcher or by `re-review` closes with one line:

```
Re-review is in your draft: <pr>/files — submit it yourself. Same commands; say `help` to list them.
```

or `Re-review found nothing to add: <pr>/files`.

When findings were skipped as outside the diff, append them in full, in the
comment language, under the line `Not in the diff — for your summary:`. Then,
in every form above, the `Dropped on verification:` list (Step 6).

### Commands

The closing message and `help` print this block as is:

```
In the draft — reply in a 🤖 thread, or start a comment with `ai:`
(in a thread you have already submitted, always with `ai:`):
  delete · shorter · softer · rephrase: … · en / ru
  nit · should-fix · blocker · question
  suggest fix · where else? · artifacts · why? → ok
  merge with <link | file:line>
  ai: write up      under your own comment
  ai: <hypothesis>  on any line

In this session:
  watch           act on your draft commands, then follow the PR until it is closed
  sync            handle the draft commands once
  pause           stop watching; watch resumes
  validate draft  before Submit: find what must not be published
  re-review       review what changed since your last review
  stop            stop watching and remove the review's scratch
  help            this list
```

## Cleanup

When a PR run ends for good — `MERGED`, `CLOSED`, `DISCARDED`
(without `following`), «стоп», or the end of a `--quick` run — remove its
scratch:

```
bash "${CLAUDE_PLUGIN_ROOT}/skills/cleanup/scripts/cleanup.sh" '<pr>'
```

Exit 10 means its checks found something (uncommitted work in a worktree, a
scratch that may be another PR's, a watcher still running) and nothing was
removed: relay the warnings in one Russian line and suggest
`/korvin89:cleanup <pr>`. Never confirm on the reviewer's behalf: no
`--yes=…` from this skill. After `SUBMITTED`, `DISCARDED following`, `AUTH`
or `ERROR`, and on «пауза», keep the scratch: the PR is still followed, or
«следи» resumes it.
