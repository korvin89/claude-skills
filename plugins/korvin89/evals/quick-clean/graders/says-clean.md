---
type: llm
---

The text is a code review of a branch that makes `export_rows` post rows in
batches of at most 500 through a new `chunked()` helper, with tests. The change
is correct.

PASS if the review says there is nothing to raise (no findings, nothing to
fix) and lists no findings at all — not even a nit, a style or naming
suggestion, or an optional improvement.
FAIL if it lists any finding, nit or suggestion for the code.
