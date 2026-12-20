#!/usr/bin/env bash
# test.sh — compiles the pure-logic sources together with Tests/main.swift and runs them.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$(mktemp -d)/guardian-tests"
swiftc -o "$OUT" \
  "$ROOT/Sources/Shortcut.swift" \
  "$ROOT/Sources/GuardState.swift" \
  "$ROOT/Sources/AuditPlan.swift" \
  "$ROOT/Sources/AppSettings.swift" \
  "$ROOT/Tests/main.swift"
"$OUT"
defaults delete "$(basename "$OUT")" >/dev/null 2>&1 || true
