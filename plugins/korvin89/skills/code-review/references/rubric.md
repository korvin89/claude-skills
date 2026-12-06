# Review rubric

The base rules for every review this skill runs. Pass 1 applies them directly;
the second-pass sub-agent reads this file and applies them independently. A
project conventions layer (`.claude/skills/code-review-conventions/SKILL.md` in
the reviewed repo) adds to and overrides these rules; on a direct conflict the
project layer wins.

## What counts as a finding

A finding names the file, the new-side line, the concrete problem, why it
matters, and (when you know it) the fix. One finding = one located, actionable
point.

**Evidence.** A claim about how code behaves rests on a `file:line` you read,
and the finding cites it. A function's name tells what its author meant, and
what such code usually does is a guess; a finding built on either leaves the
author to disprove it. The citation is enough: quoting the line only makes the
finding longer.

Default to skepticism: a risk with no mechanism traced in code you read is not
raised at all (*What not to raise*, 4); a traced mechanism you are still unsure
of is a `question`.

## What not to raise

Leave these out at every severity, `question` included, and do not mention
them in passing either, not even to say they were left out: a note that
something was skipped still sends the author to look at it.

1. **Problems that existed before the change.** The change's problems sit in
   the lines the diff adds or changes, or in behaviour the change newly makes
   reachable (old code now given input it never got before). Anything else the
   author did not write and need not fix here; raising it, even as an aside
   that it lies outside the change, moves the review off the change and
   dilutes what the change itself got wrong. There is no tag for it.
2. **What the repository's linters, type checkers and CI already check.** Their
   configuration and the CI workflows in the repository decide what that is:
   look at them before raising something a tool could flag. The tool reports
   it to the author on its own; a comment only repeats it.
3. **Rules silenced in code.** A suppression comment (`noqa`, `eslint-disable`,
   `@ts-ignore`, …) is the author's decision about that rule at that line. What
   the rule would say is not raised; a defect on that line with a mechanism of
   its own still is.
4. **Speculation** — a risk without its mechanism traced in code you read. The
   mechanism is a concrete input that reaches the line and the concrete wrong
   result it then produces; without both the author can neither reproduce the
   risk nor rule it out, and answering it costs more than it can save. This
   holds for a `question` too.
5. **Pure style** — another way to write the same behaviour (an idiom, a naming
   taste, formatting, the order of things) that no convention of the
   repository backs. Without one it is a preference set against the author's,
   and the code does the same either way. A rule in the conventions layer is
   such a convention, and so is a rule written in a repository document; a
   remark that follows one is a nit (pass 6).

## Noise: what to skip

Skip generated and vendored content unless the change is about it: lockfiles,
snapshots, minified bundles, `dist/` and `build/` output, generated clients,
tool-written migrations. On a large change (roughly 30+ files) read the
risk-bearing files in full first — logic, data, auth, public API — and the rest
around their hunks.

## Ordered passes

Work them in this order. Minor things come last so they never crowd out
substance.

1. **Intent** — what the change is trying to do, restated from the PR
   description, linked issue, or commits. Flag where the implementation does
   not match the stated intent, or where the intent itself is questionable.
2. **Correctness** — logic errors, wrong conditions, off-by-one, edge cases
   (empty / null / overflow / concurrency), unhandled errors, broken
   invariants, resource leaks, security-sensitive mistakes. Most blockers live
   here.
3. **Architecture & fit** — does it follow the patterns the codebase already
   uses? Misplaced responsibility, leaky abstractions, duplication of something
   that exists, coupling that will hurt later, public API / contract changes.
4. **Tests** — are the changed behaviors covered, and do the tests assert real
   behavior rather than tautologies? Missing edge-case tests, missing
   regression test for a fixed bug, brittle or over-mocked tests.
5. **Readability** — what makes a reader believe the code does something it
   does not: a name that says other than what the code does, a comment that
   contradicts it. The next change built on that belief goes wrong, so these
   are raised for what the reader would get wrong, not as nits. Where the code
   does the same and reads as clearly as your own version would, style begins
   (*What not to raise*, 5).
6. **Nits** — where the change departs from a repository convention. The nit
   names it: the `path:line` of a rule in the conventions layer or in a
   repository document. A tool's configuration is not such a convention: what
   a tool is configured to check, the tool reports (*What not to raise*, 2).
   Without a convention nothing is a nit, typos and formatting included. At
   most five per review, the ones that matter most: more bury the findings
   that matter. Always last, always `nit`.

**Focus areas** named by the reviewer are elevated priority: scrutinize them
hard and report what you found there explicitly, including «замечаний нет» when that is
the truth. Elevated priority raises attention; the other
passes still run in full, and a focus area with nothing wrong yields no finding.

## Frontend layer (when the change touches FE)

Apply inside the passes above.

- **React** — Rules of Hooks; missing or wrong `useEffect` dependencies; effects
  that should be derived state or event handlers; avoidable re-renders
  (unstable props/objects, `memo` / `useMemo` / `useCallback` where it actually
  matters); list `key` correctness (no array index when items reorder).
- **TypeScript** — `any` leaking into shared or public surfaces; weak typing of
  a public API (exported functions, props, return types); unsafe casts; missing
  discriminants on unions.
- **Accessibility** — semantic elements over `div` soup, labels for inputs,
  keyboard operability, focus management, ARIA misuse, color-only signaling.
- **Bundle / performance** — heavy or unnecessary imports, work that belongs
  behind memoization or outside render, large dependencies pulled in for a
  small need — only where it is relevant to the change.

## Severity and confidence (two axes)

Every finding carries both.

**Severity** — how much it blocks. Emoji, then the English term, everywhere the
tag appears:

- `🔴 blocker` — must be fixed before merge (correctness / security / data loss).
- `🟠 should-fix` — real problem; fix before or right after merge.
- `🔵 nit` — departs from a repository convention it names (pass 6); author's
  discretion.
- `❓ question` — information is needed to judge; not an assertion of a defect.

**Confidence** — how sure you are: `high` / `medium` / `low`. A `low` finding
whose mechanism you traced in code you read is posted as a `question`, whatever
its severity would be: a shaky claim posted as a blocker costs the author a fix
that may not be needed. Low confidence because no mechanism is traced means no
finding (*What not to raise*, 4). Confidence is a triage signal: it appears in
the Russian dump and drives sort order, and it is left out of posted comments.

**Order:** `blocker` → `should-fix` → `question` → `nit`; within a severity,
higher confidence first.

## Finding format (Russian dump)

```
N. **[<emoji> <severity> · conf:<high|medium|low>]** `path/to/file.ext:LINE` —
<проблема>. <почему это важно>. <как чинить, если знаешь>. [✓✓ подтверждено обоими проходами | только проход 1 | только проход 2]
```

`LINE` is the new-side line. Use a fenced code block for proposed code where it
helps. The `[✓✓ … | только проход N]` tail exists only after a second pass.
