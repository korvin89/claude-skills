#!/usr/bin/env bash
# A ledger exporter with a batching change on its branch; origin is a bare
# repo in the run's home directory.
set -euo pipefail
export GIT_AUTHOR_NAME="Lee Park" GIT_AUTHOR_EMAIL="lee@example.com"
export GIT_COMMITTER_NAME="Lee Park" GIT_COMMITTER_EMAIL="lee@example.com"

git init -q -b main .
mkdir -p .github/workflows exporter tests

cat > pyproject.toml <<'EOF'
[project]
name = "exporter"
version = "1.2.0"
requires-python = ">=3.9"

[tool.ruff]
line-length = 100

[tool.ruff.lint]
select = ["E", "F", "I", "B"]

[tool.pytest.ini_options]
testpaths = ["tests"]
pythonpath = ["."]
EOF

cat > .github/workflows/ci.yml <<'EOF'
name: ci
on: [push, pull_request]
jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with:
          python-version: "3.9"
      - run: pip install ruff pytest
      - run: ruff check .
      - run: pytest
EOF

cat > README.md <<'EOF'
# exporter

Sends ledger rows to the reporting API. `pytest` runs the tests; CI also runs
`ruff check`.
EOF

: > exporter/__init__.py

cat > exporter/client.py <<'EOF'
from typing import Any, Dict, List, Protocol

Row = Dict[str, Any]


class ApiError(Exception):
    """The reporting API rejected a request."""


class Client(Protocol):
    def post_rows(self, rows: List[Row]) -> None:
        """Send rows to the reporting API.

        The API upserts rows by their "id", so sending a row again is safe.
        Raises ApiError when the API rejects the request.
        """
EOF

cat > exporter/export.py <<'EOF'
from typing import List

from exporter.client import Client, Row


def export_rows(client: Client, rows: List[Row]) -> int:
    """Send rows to the reporting API; return how many were sent."""
    if not rows:
        return 0
    client.post_rows(rows)
    return len(rows)
EOF

cat > tests/test_export.py <<'EOF'
from exporter.export import export_rows


class FakeClient:
    def __init__(self):
        self.requests = []

    def post_rows(self, rows):
        self.requests.append(list(rows))


def test_export_sends_rows():
    client = FakeClient()
    assert export_rows(client, [{"id": 1}, {"id": 2}]) == 2
    assert client.requests == [[{"id": 1}, {"id": 2}]]


def test_export_of_nothing_sends_nothing():
    client = FakeClient()
    assert export_rows(client, []) == 0
    assert client.requests == []
EOF

git add -A
git commit -qm "Export ledger rows to the reporting API"

git init -q --bare "$HOME/origin.git"
git remote add origin "$HOME/origin.git"
git push -q origin main
git remote set-head origin main

git checkout -q -b feature/export-batches

cat > exporter/batching.py <<'EOF'
from typing import List, Sequence, TypeVar

T = TypeVar("T")


def chunked(items: Sequence[T], size: int) -> List[List[T]]:
    """Split items into consecutive lists of at most `size` elements.

    Every list but the last has exactly `size` elements; no list is empty.
    Raises ValueError when size is less than 1.
    """
    if size < 1:
        raise ValueError(f"size must be at least 1, got {size}")
    return [list(items[start:start + size]) for start in range(0, len(items), size)]
EOF

cat > exporter/export.py <<'EOF'
from typing import List

from exporter.batching import chunked
from exporter.client import Client, Row

MAX_ROWS_PER_REQUEST = 500


def export_rows(client: Client, rows: List[Row]) -> int:
    """Send rows to the reporting API in batches; return how many were sent."""
    for batch in chunked(rows, MAX_ROWS_PER_REQUEST):
        client.post_rows(batch)
    return len(rows)
EOF

cat > tests/test_batching.py <<'EOF'
import pytest

from exporter.batching import chunked


def test_splits_into_full_chunks_and_a_remainder():
    assert chunked([1, 2, 3, 4, 5], 2) == [[1, 2], [3, 4], [5]]


def test_exact_multiple_has_no_empty_tail():
    assert chunked([1, 2, 3, 4], 2) == [[1, 2], [3, 4]]


def test_empty_input_gives_no_chunks():
    assert chunked([], 3) == []


def test_size_larger_than_input_gives_one_chunk():
    assert chunked([1, 2], 5) == [[1, 2]]


@pytest.mark.parametrize("size", [0, -1])
def test_size_below_one_is_rejected(size):
    with pytest.raises(ValueError):
        chunked([1, 2], size)
EOF

cat >> tests/test_export.py <<'EOF'


def test_export_posts_batches_of_at_most_500_in_order():
    client = FakeClient()
    rows = [{"id": i} for i in range(1001)]
    assert export_rows(client, rows) == 1001
    assert [len(batch) for batch in client.requests] == [500, 500, 1]
    assert [row for batch in client.requests for row in batch] == rows
EOF

cat > README.md <<'EOF'
# exporter

Sends ledger rows to the reporting API, at most 500 rows per request (the
API's limit). `pytest` runs the tests; CI also runs `ruff check`.
EOF

git add -A
git commit -qF - <<'EOF'
Send exported rows in batches of 500

The reporting API rejects requests with more than 500 rows. export_rows now
posts the rows in batches of at most 500, in their original order. The API
upserts by id, so an export that fails halfway can simply be run again.
EOF
