#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
tmp_output="$(mktemp)"
trap 'rm -f "$tmp_output"' EXIT
TZ=America/New_York "$repo_root/scripts/check-report" \
  --dir "$repo_root/scripts/tests/fixtures/check-report" \
  --now 2026-11-21T12:00:00Z > "$tmp_output"
cmp "$repo_root/scripts/tests/fixtures/check-report/expected.txt" "$tmp_output"
tmp_dir="$(mktemp -d)"
trap 'rm -f "$tmp_output"; rm -rf "$tmp_dir"' EXIT
cp "$repo_root"/scripts/tests/fixtures/check-report/*.jsonl "$tmp_dir/"
mkdir "$tmp_dir/2026-10.unreadable.jsonl"
TZ=America/New_York "$repo_root/scripts/check-report" \
  --dir "$tmp_dir" --now 2026-11-21T12:00:00Z > "$tmp_output" 2> "$tmp_dir/errors"
cmp "$repo_root/scripts/tests/fixtures/check-report/expected.txt" "$tmp_output"
[[ "$(cat "$tmp_dir/errors")" == *"2026-10.unreadable.jsonl"* ]] || exit 1
echo "check-report.sh: fixture summary passed."
