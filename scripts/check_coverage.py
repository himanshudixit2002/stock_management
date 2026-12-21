#!/usr/bin/env python3
"""Fail if Flutter line coverage drops below the floor measured on main.

The floor is intentionally a few points under the current suite so ordinary
refactors do not flake the gate, while a large untested drop still fails CI.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path


def parse_lcov(path: Path) -> tuple[int, int]:
    hit = 0
    found = 0
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if raw.startswith("LH:"):
            hit += int(raw[3:])
        elif raw.startswith("LF:"):
            found += int(raw[3:])
    return hit, found


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("lcov", type=Path)
    parser.add_argument("--min-line-coverage", type=float, required=True)
    args = parser.parse_args()

    if not args.lcov.is_file():
        print(f"coverage file missing: {args.lcov}", file=sys.stderr)
        return 1

    hit, found = parse_lcov(args.lcov)
    if found <= 0:
        print(f"coverage file has no instrumented lines: {args.lcov}", file=sys.stderr)
        return 1

    pct = 100.0 * hit / found
    print(f"Flutter line coverage: {pct:.2f}% ({hit}/{found})")
    print(f"Floor: {args.min_line_coverage:.2f}%")
    if pct + 1e-9 < args.min_line_coverage:
        print("Coverage dropped below the CI floor.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
