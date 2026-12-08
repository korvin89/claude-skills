# Exclusive checks

Some checks cannot run beside others and cannot hide in `push.sh`: they open
the application's window, spend money, or need a resource the user may be
using. The repository declares them under `## Exclusive checks` in AGENTS.md
of the base branch (format: the header of `excl.sh`). You run them — never a
builder — one at a time, and judge by the output and the exit code.

- **After attesting a step:** `excl.sh due <wt> <step>`; for each check not
  `passed`, `excl.sh run <wt> <name>`. Add `--away` when the user is away,
  which is when the current turn was started by a watcher line or another
  background completion, not by the user's message: only their message
  shows they are there.
  At a stop or the unit's last step they wait instead for the batch after
  the *Unit review* (SKILL.md), which a rework would otherwise invalidate.
  - Exit 0: passed; the log path is printed.
  - Exit 10: failed. Read the log: a finding for the step whose paths the
    check covers (`steps` in `due`). *Rework* (SKILL.md) with the log, then
    run it again.
  - Exit 12: the resource is busy, or another exclusive check is running on
    this machine; exit 13: it spends money and the user is away. Either way
    the check piles up, and the steps go on.
- **The batch** — after the *Unit review* (SKILL.md) at a stop, and before
  the push: `excl.sh due <wt>` for the whole unit; run every check not
  `passed`. A resource that is busy is a call (*Calling the user*, SKILL.md):
  `check:<unit>:<name>` for each such check, noted what to free, all in one
  question, not one after every step. A busy resource is freed by the user's
  word and nothing else: never close their application or kill their
  process. Once they free it, run the check and unpark it.
- **Still not run at the PR:** the PR block (SKILL.md, Step 2.9) lists it as
  not run, with the command. A check whose resource is busy stays the call
  the batch made. One that spends money, skipped because the user was away
  (exit 13), is told, not called: a skipped check is none of the five
  reasons, and the user, back, decides on the money with the command in
  hand. The PR block, excl.sh's `skipped` line in the journal and
  `exclusive` in the status show it; it gets no park.
