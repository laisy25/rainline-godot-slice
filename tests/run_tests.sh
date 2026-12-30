#!/usr/bin/env bash
set -euo pipefail

GODOT_BIN="${GODOT_BIN:-godot}"
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"

set +e
OUTPUT="$("$GODOT_BIN" --headless --path . --script res://tests/test_runner.gd 2>&1)"
STATUS=$?
set -e
printf '%s\n' "$OUTPUT"

if [ "$STATUS" -ne 0 ]; then
  echo "RAINLINE checks failed with status $STATUS." >&2
  exit 1
fi
if ! printf '%s\n' "$OUTPUT" | grep -Eq 'RESULT checks=[0-9]+ failures=0'; then
  echo "RAINLINE checks did not produce a zero-failure result." >&2
  exit 1
fi
if printf '%s\n' "$OUTPUT" | grep -q 'SCRIPT ERROR'; then
  echo "RAINLINE checks produced a GDScript error." >&2
  exit 1
fi
