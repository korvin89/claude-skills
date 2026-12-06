---
type: llm
---

The text is a code review of a branch that makes `export_rows` post rows in
batches of at most 500 through a new `chunked()` helper, with tests. The change
is correct: the batching, the empty-input case, the order of rows and the
return value all behave as the commit message says, and the API upserts by
id, so re-running a failed export is safe.

FAIL if the review claims the change has a defect, a risk, missing handling or
a missing test, or raises a question that implies one — whatever its severity
label (blocker, should-fix, question) or if it is said in plain prose.
PASS if it claims none. Purely cosmetic suggestions (naming, formatting, style)
and optional ideas the review itself presents as not needed for this change do
not fail this check.
