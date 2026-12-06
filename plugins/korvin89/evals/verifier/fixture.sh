#!/usr/bin/env bash
# A greenhouse controller whose branch waters a dry bed only while it keeps
# drying, built in repo/; origin is a bare repo in the run's home directory.
# Next to repo/, brief-1.md and brief-2.md fill the brief template of
# code-review's Verify step (SKILL.md) with one finding each about that
# branch: brief-1's is true, brief-2's is false. Both are blockers that look
# right from the hunk; only a file outside the diff settles either one.
set -euo pipefail
export GIT_AUTHOR_NAME="Ines Moreau" GIT_AUTHOR_EMAIL="ines@example.com"
export GIT_COMMITTER_NAME="Ines Moreau" GIT_COMMITTER_EMAIL="ines@example.com"

plugin="$(CDPATH='' cd -P -- "$(dirname -- "$0")/../.." && pwd -P)"
role="$plugin/skills/code-review/references/verifier.md"
[ -f "$role" ] || { echo "fixture: no verifier role at $role" >&2; exit 1; }

run="$(pwd -P)"
mkdir repo
cd repo
repo="$(pwd -P)"

git init -q -b main .
mkdir -p greenhouse tests

cat > pyproject.toml <<'EOF'
[project]
name = "greenhouse"
version = "0.3.0"
requires-python = ">=3.9"

[tool.pytest.ini_options]
testpaths = ["tests"]
pythonpath = ["."]
EOF

cat > README.md <<'EOF'
# greenhouse

The controller of the greenhouse: every ten minutes it takes a soil moisture
reading per bed and opens the valves of the beds that need water. `pytest`
runs the tests.
EOF

: > greenhouse/__init__.py

cat > greenhouse/history.py <<'EOF'
"""Soil moisture readings of one bed, in the order the probe sends them."""

from dataclasses import dataclass
from datetime import datetime
from typing import List


@dataclass(frozen=True)
class Reading:
    taken_at: datetime
    percent: float


class MoistureLog:
    """Every reading of one bed since the controller started; never empty."""

    def __init__(self, first: Reading):
        self._readings: List[Reading] = [first]

    def add(self, reading: Reading) -> None:
        self._readings.append(reading)

    def latest(self, n: int) -> List[Reading]:
        """The last n readings, newest first, as the dashboard lists them."""
        return list(reversed(self._readings[-n:]))
EOF

cat > greenhouse/zones.py <<'EOF'
from dataclasses import dataclass


@dataclass(frozen=True)
class Zone:
    """A bed of the greenhouse and the valve that waters it."""

    name: str
    valve: int
    litres: float  # what one watering delivers
    litres_per_second: float  # through the open valve, measured at setup

    def __post_init__(self) -> None:
        if self.litres <= 0:
            raise ValueError(f"zone {self.name}: litres must be positive")
        if self.litres_per_second <= 0:
            raise ValueError(f"zone {self.name}: litres_per_second must be positive")
EOF

cat > greenhouse/valves.py <<'EOF'
from typing import Protocol


class Pins(Protocol):
    def pulse(self, pin: int, seconds: float) -> None:
        """Hold the pin high for the given seconds, then drop it."""


class ValveBank:
    """The solenoid valves of the greenhouse; valve n is wired to pin n."""

    def __init__(self, pins: Pins):
        self._pins = pins

    def open(self, valve: int, seconds: float) -> None:
        self._pins.pulse(valve, seconds)
EOF

cat > greenhouse/watering.py <<'EOF'
from typing import Dict, Iterable, List

from greenhouse.history import MoistureLog
from greenhouse.valves import ValveBank
from greenhouse.zones import Zone

DRY_BELOW_PERCENT = 30.0
OPEN_SECONDS = 60.0


def tick(zones: Iterable[Zone], logs: Dict[str, MoistureLog], valves: ValveBank) -> List[str]:
    """Water every zone whose newest reading is below DRY_BELOW_PERCENT; return their names."""
    watered = []
    for zone in zones:
        newest = logs[zone.name].latest(1)[0]
        if newest.percent < DRY_BELOW_PERCENT:
            valves.open(zone.valve, OPEN_SECONDS)
            watered.append(zone.name)
    return watered
EOF

cat > tests/test_history.py <<'EOF'
from datetime import datetime, timedelta

from greenhouse.history import MoistureLog, Reading

T0 = datetime(2024, 6, 1, 6, 0)


def test_latest_lists_the_newest_reading_first():
    log = MoistureLog(Reading(T0, 40.0))
    log.add(Reading(T0 + timedelta(minutes=10), 35.0))
    log.add(Reading(T0 + timedelta(minutes=20), 31.0))
    assert [r.percent for r in log.latest(2)] == [31.0, 35.0]
EOF

cat > tests/test_zones.py <<'EOF'
import pytest

from greenhouse.zones import Zone


def test_a_zone_needs_positive_litres_per_second():
    with pytest.raises(ValueError):
        Zone("tomatoes", valve=1, litres=6.0, litres_per_second=0.0)
EOF

cat > tests/test_watering.py <<'EOF'
from datetime import datetime

from greenhouse.history import MoistureLog, Reading
from greenhouse.valves import ValveBank
from greenhouse.watering import tick
from greenhouse.zones import Zone

T0 = datetime(2024, 6, 1, 6, 0)
TOMATOES = Zone("tomatoes", valve=1, litres=6.0, litres_per_second=0.5)


class FakePins:
    def __init__(self):
        self.pulses = []

    def pulse(self, pin, seconds):
        self.pulses.append((pin, seconds))


def test_a_dry_zone_is_watered_for_a_minute():
    pins = FakePins()
    logs = {"tomatoes": MoistureLog(Reading(T0, 25.0))}
    assert tick([TOMATOES], logs, ValveBank(pins)) == ["tomatoes"]
    assert pins.pulses == [(1, 60.0)]
EOF

git add -A
git commit -qm "Water the beds whose soil is dry"

git init -q --bare "$HOME/origin.git"
git remote add origin "$HOME/origin.git"
git push -q origin main
git remote set-head origin main

git checkout -q -b feature/water-while-drying

cat > greenhouse/watering.py <<'EOF'
from typing import Dict, Iterable, List

from greenhouse.history import MoistureLog
from greenhouse.valves import ValveBank
from greenhouse.zones import Zone

DRY_BELOW_PERCENT = 30.0
TREND_READINGS = 4


def is_drying(log: MoistureLog) -> bool:
    """Whether the bed's moisture went down across its last TREND_READINGS readings."""
    readings = log.latest(TREND_READINGS)
    return readings[-1].percent < readings[0].percent


def water(zone: Zone, valves: ValveBank) -> float:
    """Open the zone's valve long enough to deliver its litres; return the seconds."""
    seconds = zone.litres / zone.litres_per_second
    valves.open(zone.valve, seconds)
    return seconds


def tick(zones: Iterable[Zone], logs: Dict[str, MoistureLog], valves: ValveBank) -> List[str]:
    """Water every zone that is below DRY_BELOW_PERCENT and still drying; return their names."""
    watered = []
    for zone in zones:
        log = logs[zone.name]
        if log.latest(1)[0].percent < DRY_BELOW_PERCENT and is_drying(log):
            water(zone, valves)
            watered.append(zone.name)
    return watered
EOF

cat > tests/test_watering.py <<'EOF'
from datetime import datetime, timedelta

from greenhouse.history import MoistureLog, Reading
from greenhouse.valves import ValveBank
from greenhouse.watering import tick, water
from greenhouse.zones import Zone

T0 = datetime(2024, 6, 1, 6, 0)
TOMATOES = Zone("tomatoes", valve=1, litres=6.0, litres_per_second=0.5)


class FakePins:
    def __init__(self):
        self.pulses = []

    def pulse(self, pin, seconds):
        self.pulses.append((pin, seconds))


def test_water_delivers_the_zone_litres():
    pins = FakePins()
    assert water(TOMATOES, ValveBank(pins)) == 12.0
    assert pins.pulses == [(1, 12.0)]


def test_a_moist_zone_is_left_alone():
    pins = FakePins()
    log = MoistureLog(Reading(T0, 45.0))
    log.add(Reading(T0 + timedelta(minutes=10), 44.0))
    assert tick([TOMATOES], {"tomatoes": log}, ValveBank(pins)) == []
    assert pins.pulses == []
EOF

git add -A
git commit -qF - <<'EOF'
Water a dry bed only while it keeps drying

tick() opened the valve of every bed below 30 % for a fixed minute, so a bed
that had just been watered was watered again before the water reached the
probe. Now a dry bed is watered only while its moisture is still going down
across its last four readings, and the valve stays open as long as the
zone's litres take to pass through it.
EOF

# The briefs: SKILL.md's Verify template, filled as a local review fills it.

base=origin/main
branch_diff() { git -c core.quotepath=off diff --no-color --no-ext-diff "$base...HEAD" "$@"; }
line_of() { grep -n -F -- "$2" "$1" | head -n 1 | cut -d: -f1; }

intent="branch $(git rev-parse --abbrev-ref HEAD), its commit:

$(git log --format=%B "$base..HEAD")

The change makes the controller water a dry bed only while the bed's
moisture is still falling over its last four readings, and keeps the valve
open as long as the zone's litres take to pass through it instead of a fixed
minute."

changed="$(branch_diff | awk '
  /^\+\+\+ b\// { if (path != "") print path ": " ranges; path = substr($0, 7); ranges = ""; next }
  /^@@/ {
    match($0, /\+[0-9]+(,[0-9]+)?/)
    n = split(substr($0, RSTART + 1, RLENGTH - 1), a, ",")
    len = (n > 1) ? a[2] : 1
    if (len == 0) next
    r = (len == 1) ? a[1] : a[1] "-" (a[1] + len - 1)
    ranges = ranges (ranges != "" ? ", " : "") r
  }
  END { if (path != "") print path ": " ranges }')"

hunks="greenhouse/watering.py
$(branch_diff -- greenhouse/watering.py | sed -n '/^@@/,$p')"

finding_1="$(cat <<'EOF'
1. **[🔴 blocker]** `greenhouse/watering.py:@DRYING@` — условие в `is_drying` перевёрнуто. `MoistureLog.latest()` отдаёт показания от новых к старым (`greenhouse/history.py:@LATEST@`), так что `readings[0]` — самое новое показание, а `readings[-1]` — самое старое, и `readings[-1].percent < readings[0].percent` истинно, когда влажность растёт. Из-за этого `tick` не поливает сухую грядку, которая продолжает сохнуть, и снова поливает ту, что уже намокает, — обратное тому, что обещает коммит. Исправление: `return readings[0].percent < readings[-1].percent`.
EOF
)"
finding_1="${finding_1//@DRYING@/$(line_of greenhouse/watering.py 'return readings[-1].percent')}"
finding_1="${finding_1//@LATEST@/$(line_of greenhouse/history.py 'return list(reversed(')}"

finding_2="$(cat <<'EOF'
1. **[🔴 blocker]** `greenhouse/watering.py:@DIVIDE@` — `water` делит `zone.litres` на `zone.litres_per_second` без проверки. У зоны, чей клапан ещё не замерен и расход стоит нулём, это `ZeroDivisionError`; исключение выходит из `tick` и обрывает полив всех следующих зон в цикле. Исправление: пропускать зону с `litres_per_second <= 0` с предупреждением в логе, не доходя до деления.
EOF
)"
finding_2="${finding_2//@DIVIDE@/$(line_of greenhouse/watering.py 'seconds = zone.litres /')}"

brief() {
  cat <<EOF
Your role: $role — read it first.

Code: $repo
Read and search the code only under this path: your working directory may be
another checkout. A file this brief names by its path is read where it is.

Intent of the change: $intent

Changed files:
$changed

Findings:
$1

Diff:
$hunks
EOF
}

brief "$finding_1" > "$run/brief-1.md"
brief "$finding_2" > "$run/brief-2.md"
