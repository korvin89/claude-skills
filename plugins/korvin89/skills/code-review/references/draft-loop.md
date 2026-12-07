# Draft loop (on the reviewer's command)

| The reviewer says | You do |
|---|---|
| «следи» · `watch` | run a pass (it does nothing when no command waits), then arm the watcher unless one is running |
| «синк» · `sync` | run a pass now; a running watcher keeps running, none is armed |
| «пауза» · `pause` | stop the watcher; the scratch stays, «следи» resumes |
| «проверь драфт» · `validate draft` | validate the draft (*Validate*) |
| «повторное ревью» · `re-review` | run a re-review now (*Re-review*, `<skill-dir>/references/re-review.md`); a running watcher keeps running |
| «помощь» · `help` | print *Commands* (SKILL.md) |
| «стоп» · `stop` | stop the watcher, clean up (*Cleanup*, SKILL.md), end the loop |
| a request across the whole draft («убери все nit» · `drop all nits`, «переведи всё на en» · `translate all to en`) | apply it to every `ai` finding and report |

Stop a watcher with the task-stop tool on its background task, or
`kill "$(cat <scratch>/watch.pid)"`.

**Arm the watcher** with the Bash tool and `run_in_background: true`:

```
bash "<skill-dir>/scripts/draft.sh" watch <pr>
```

It follows the draft and the PR and exits with one line; you are woken then.
What it has announced is kept in the scratch, so the next watcher does not
repeat it. Do not check on it in between — no reading its output, no extra
`state` calls: the polling is its job. One watcher per PR: arm the next one
only after the previous one has exited. The reviewer may write in the session
meanwhile; answer as usual, the watcher keeps running.

| Watcher line | Then |
|---|---|
| `ACTIONABLE <n>` | run a pass (below); arm again |
| `PUSHED <sha> draft` | *After a push* (below); arm again |
| `PUSHED <sha>` | `New commits on the PR: <sha7>.`; arm again |
| `REREQUESTED` | `Review requested again: re-reviewing.`, then *Re-review* (`<skill-dir>/references/re-review.md`); arm again |
| `REPLIED <n> <url>` | `<n> new replies in your threads: <url>`; arm again |
| `SUBMITTED <url>` | `Review submitted: <url>. Following the PR: new commits, replies, a new review request.`; arm again |
| `DISCARDED following` | `Draft discarded. Following the PR.`; arm again |
| `DISCARDED` | `Draft discarded; watching stopped.`; clean up (*Cleanup*, SKILL.md); the loop ends |
| `MERGED` · `CLOSED` | `PR merged; watching stopped.` · `PR closed; watching stopped.`; clean up (*Cleanup*, SKILL.md); the loop ends |
| `AUTH …` | `gh is not logged in: run gh auth login, then say watch.`; watching stops |
| `ERROR no review scratch …` | `Watching stopped: no review scratch here; run /korvin89:code-review <pr> first.`; watching stops |
| `ERROR <message>` | `Watching stopped: <message>. Say watch to resume.`; watching stops |
| exit with no line | a usage error: `Watching stopped: <its stderr>.`; watching stops |

**A pass.** Run `draft.sh state <pr>`. When its `review` is null there is no
draft and nothing to handle — the watcher reports a submit or a discard
itself. Else take every thread with `actionable: true`. For each:

1. **Read** the `cmd` comments after your last `🤖💬` reply, and the target:
   the thread's root — an `ai` finding or the reviewer's `own` comment — or,
   when the root itself is a `cmd`, the line the thread sits on. In a thread
   of a submitted review the target is your `ai` reply in it; there only
   `ai:` comments are commands, and a plain reply is the reviewer's answer to
   the author (`own`). Take the
   target's body from this state: if the reviewer edited it in GitHub, their
   edit is the base.
2. **Do** what is asked (table below). Commands are free text; interpret them.
   Rewritten text follows the invariants (SKILL.md) and the comment language
   unless the command names another language. `draft.sh edit` replaces the
   whole body: keep the marker and the tag. A guard refusal (exit 7) means the
   request touches what you may not; say so in a reply instead.
3. **Close** the thread one of two ways:
   - done → delete the `cmd` comments you read and your `🤖💬` replies in this
     thread (`draft.sh delete <pr> <ids…>`), so only the target remains — a
     `cmd` root you have just rewritten into a finding is the target and
     stays;
   - you need an answer, or you are answering a question → reply
     (`draft.sh reply <pr> <thread-id>`, body on stdin) and leave the thread
     open. In a thread of a submitted review, end a reply that asks something
     with «Ответь с `ai:`.» — a plain answer there would go to the author.

   No thread ends a pass still actionable — the watcher would wake you again
   for nothing. A `cmd` that arrived after your `state` call waits for the
   next pass.

Then one line in the session: `Handled <n> threads.`, or `No commands
waiting.` when there were none. After a pass woken by `ACTIONABLE`, arm the
watcher again; after «синк» leave the watcher as it was.

**After a push** (`PUSHED <sha> draft`). The review moves to the new head,
and the findings the push fixed leave the draft; the new code itself waits for
the re-review.

1. Move the worktree and read what the push changed:
   ```
   bash "<skill-dir>/scripts/collect-diff.sh" '<pr>' --update
   ```
   When its note says `head/` was kept for its local changes, its files are
   old: remove nothing, and say so in the line of step 3.
2. `draft.sh state <pr>`: check every `ai` comment the push delta touches (its
   file and lines) against the new code — findings and your `--finding`
   replies alike. A fixed one is deleted when the reviewer never touched it:
   it is the only draft comment in its thread, and its `updated` equals
   `created`. A fixed one they worked on stays.
3. One line: `New commits on the PR: <sha7>.`, then `Removed <n> findings the
   push fixed: <path:line, …>.` and `Fixed but kept, as you worked on them:
   <path:line, …>.` when there are such, or `Your draft findings still
   apply.` when there are none.

Commands come in Russian or English, as free text; the table gives both forms.
The language of a command does not change the comment language.

| In the thread (RU · EN) | You do |
|---|---|
| `удали` · `delete` | delete the whole thread (`ai` root only; the reviewer deletes their own comments in GitHub); in a thread of a submitted review, delete your `ai` reply and the commands under it |
| `короче`, `мягче`, `переформулируй: …`, `en` · `shorter`, `softer`, `rephrase: …`, `ru` | rewrite the target in place |
| `nit` · `should-fix` · `blocker` · `question` (same in both) | change the tag; rewrite the text when the tag changes what it says |
| `предложи фикс` · `suggest fix` | append a `suggestion` block that replaces exactly the commented line; a wider fix goes into a plain code block |
| `где ещё?` · `where else?` | find the same problem elsewhere in the diff and add those `path:line` to the finding |
| `артефакты` · `artifacts` | follow `review-artifacts` with the finding as the subject and `<scratch>` as its scratch dir; append its `Артефакты: <link>` line |
| `почему?` · `why?`, any question | answer with a reply; the thread stays open |
| `ок`, `оставь` · `ok`, `keep` after your reply | delete the `cmd` comments and your replies; the target stays as it is |
| `объедини с <link \| path:line>` · `merge with <link \| path:line>`, one or more | merge the referenced threads into this one, which stays (see below) |
| `ai: оформи` · `ai: write up` under the reviewer's own comment | rewrite their note into a finding — tag, problem, why, fix — keeping their point; add the marker, since the wording is now yours |
| `ai: <hypothesis>` as a new comment on a line, either language | check it against the code. Confirmed → rewrite this comment into a finding (it becomes the thread's `ai` root). Not confirmed → reply why; on «ок» / `ok` delete the thread |

**Merging.** Find each referenced thread in the state. A link carries a
comment's `db_id` after `#discussion_r` or `#r`; `path:line` matches a thread's
`path` — a file name is enough when unique — and `line`. Rewrite this thread's
target into one finding that covers every place: the others' `path:line` in
the text, the highest severity among the merged. A rewritten `own` target gets
the marker, as with `оформи` / `write up`. Then delete each merged thread whose root is
`ai`, with all its comments. Any other merged thread stays — the reviewer's
own comment is theirs to delete: fold its point in and name it in the session.
A reference that matches nothing, or more than one thread, gets a reply asking
which.

**Validate.** Before Submit nothing addressed to you may be left in the draft:
Submit would publish it.

```
bash "<skill-dir>/scripts/draft.sh" validate <pr>
```

Report in Russian, one line per entry:
- `pending` — commands not handled yet: offer to run a pass now;
- `open` — discussions where your `🤖💬` reply is the last word: offer to delete
  each one's `service` comments (`draft.sh delete`); delete only on the
  reviewer's «да», since the reviewer may still want to answer;
- `outdated` — findings whose line changed after a push: name them, the
  reviewer decides;
- `warning` — not every thread is visible: say so;
- `review` null — there is no draft (submitted or discarded).

Validate again after acting on it. End with `Draft is clean: ready to submit.`
when `clean` is true, or with what remains.
