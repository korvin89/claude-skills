#!/usr/bin/env bash
#
# evals.sh — run the korvin89 eval suite (plugins/korvin89/evals) with
# `claude plugin eval`. Run from anywhere; extra arguments go to the command.
#
#   scripts/evals.sh --case 'quick-*' --max-cost-usd 9        # the review cases, both arms
#   scripts/evals.sh --case verifier --ablation none --max-cost-usd 3
#   scripts/evals.sh --case quick-clean --runs 1 --ablation none
#
# The verifier case starts the plugin's critic agent, so it means nothing
# without the plugin: run it on its own, with --ablation none.
#
# Fixed flags: --scaffold (each case builds its fixture repo), --allow-tools Bash
# (code-review runs its scripts), --trust-plugin (a run started without a
# terminal cannot answer the trust prompt), --no-publish, and the pinned models
# below so scores stay comparable. EVALS_MODEL / EVALS_JUDGE override them.
#
# git inside a run. Bash runs in Claude Code's sandbox, which lets a real git
# binary be executed by its full path but hides it from PATH lookup, and closes
# /tmp. Where `git` is the macOS xcrun shim (it fails in the sandbox), a wrapper
# that execs the real git is written to plugins/korvin89/.evals-bin/ — the
# plugin directory is readable from the sandbox; .gitignore keeps the wrapper
# out of the repository — and put first on PATH, which the runs inherit.

set -euo pipefail

root="$(CDPATH='' cd -P -- "$(dirname -- "$0")/.." && pwd -P)"
plugin="$root/plugins/korvin89"

if real="$(xcrun -f git 2>/dev/null)" && [ -n "$real" ]; then
  bin="$plugin/.evals-bin"
  mkdir -p "$bin"
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$real" > "$bin/git"
  chmod 755 "$bin/git"
  PATH="$bin:$PATH"
  export PATH
fi

cd "$root"
exec claude plugin eval ./plugins/korvin89 \
  --allow-tools Bash \
  --scaffold --trust-plugin --no-publish \
  --model "${EVALS_MODEL:-claude-opus-5-5}" \
  --judge-model "${EVALS_JUDGE:-claude-sonnet-5-5}" \
  "$@"
