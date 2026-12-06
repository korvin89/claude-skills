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

## What not to raise

Leave these out at every severity, `question` included. Do not mention them
anywhere in what you write either — before, between or after the findings —
not even to say they were left out: such a note sends whoever reads the review
to look at them.

1. **Problems that existed before the change** — defects in code the change
   neither touches (the lines the diff adds or changes) nor newly makes
   reachable (old code the change now runs, or now feeds inputs or results it
   never got before). The author did not write them and need not fix them
   here; raising one, even as an aside that it lies outside the change, moves
   the review off the change and dilutes what the change itself got wrong.
   What the change leaves undone is still its own: a stated intent not met
   (pass 1), new behaviour with no test (pass 4).
2. **What the repository's linters, type checkers and CI already check.** Their
   configuration and the CI workflows in the repository decide what that is:
   look at them before raising something a tool could flag. What the tool's
   own message would say is left out — the tool reports it to the author, and
   a comment only repeats it. A wrong result the line produces is still raised
   on its mechanism: a tool that flags the symptom does not report the
   consequence.
3. **Rules silenced in code.** A suppression comment (`noqa`, `eslint-disable`,
   `@ts-ignore`, …) is the author's decision about that rule at that line. What
   the rule would say is not raised; a defect on that line with a mechanism of
   its own still is.
4. **Speculation** — a claim, or a suspicion, that the code produces a wrong
   result, without its mechanism traced in code you read. The mechanism is a
   concrete input that reaches the line and the concrete wrong result it then
   produces; without both the author can neither reproduce the risk nor rule
   it out, and answering it costs more than it can save. This holds for a
   `question` too (*Severity and confidence*). Findings of other kinds — a
   misleading name, dead code, new behaviour with no test — rest on the lines
   they cite (*Evidence*).
5. **Pure style** — another way to write the same behaviour (an idiom, a naming
   taste, formatting, the order of things) that no convention of the
   repository backs. Without one it is a preference set against the author's,
   and the code does the same either way. A rule in the conventions layer is
   such a convention, and so is a rule written in a repository document; a
   remark that follows one is a nit (pass 6).

These rules govern what the review raises on its own. A command of the
reviewer's in the draft — write up their own note, check a hypothesis, retag a
finding as a nit — is their call: these rules do not refuse it, and a nit they
ask for needs no convention. A focus area only raises attention (*Focus
areas*), and these rules hold inside it; what the focus itself names comes
back — old code in a module, say, or naming.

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
   contradicts it, dead code the change adds that no tool reports (a new
   branch the code before it already rules out, a new helper nothing calls; a
   branch that a value the types allow can reach is not dead). The next change
   built on that belief goes wrong, so these are raised for what the reader
   would get wrong, not as nits. Where the code does the same and makes no
   reader believe anything false, another way to write it is style (*What not
   to raise*, 5).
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

**Confidence** — how sure you are: `high` / `medium` / `low`. A `blocker` or
`should-fix` you rate `low`, with its mechanism traced in code you read,
becomes a `question`: a shaky claim tagged as a defect costs the author a fix
that may not be needed. A claim or a suspicion of a wrong result with no
traced mechanism is not raised at all (*What not to raise*, 4). A `low` nit
stays a nit — as a question it would slip past the cap of pass 6. Confidence
is a triage signal: it appears in the Russian dump and drives sort order, and
it is left out of posted comments.

**Order:** `blocker` → `should-fix` → `question` → `nit`; within a severity,
higher confidence first.

## Finding format (Russian dump)

```
N. **[<emoji> <severity> · conf:<high|medium|low>]** `path/to/file.ext:LINE` —
<проблема>. <почему это важно>. <как чинить, если знаешь>. [✓✓ подтверждено обоими проходами | только проход 1 | только проход 2]
```

`LINE` is the new-side line. Use a fenced code block for proposed code where it
helps. The `[✓✓ … | только проход N]` tail exists only after a second pass.
