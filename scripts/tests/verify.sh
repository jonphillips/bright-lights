#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
cd "$fixture"
git init -q
git config user.name Fixture
git config user.email fixture@example.com
mkdir -p scripts BrightLights BrightLightsUITests
cp "$root/scripts/verify" "$root/scripts/app-tests" scripts/
echo base > base
git add .
git commit -qm base
git update-ref refs/remotes/origin/main HEAD
check() {
  actual="$(scripts/verify "$@")"
  if [[ "$actual" != "$expected" ]]; then
    printf 'expected:\n%s\nactual:\n%s\n' "$expected" "$actual" >&2
    exit 1
  fi
}
expected='scripts/check-drift.sh'
echo docs > notes.md
check --list
echo app > BrightLights/App.swift
expected=$'scripts/check-drift.sh\nscripts/app-tests'
check --list
rm BrightLights/App.swift
echo test > BrightLightsUITests/SettingsUITests.swift
git add BrightLightsUITests/SettingsUITests.swift
echo test > BrightLightsUITests/StaysUITests.swift
expected=$'scripts/check-drift.sh\nscripts/app-tests SettingsUITests StaysUITests'
check --list
echo helper > BrightLightsUITests/BrightLightsUITestCase.swift
expected=$'scripts/check-drift.sh\nscripts/app-tests --all'
check --list
rm BrightLightsUITests/BrightLightsUITestCase.swift
echo project > project.yml
check --list
expected=$'scripts/check-drift.sh\nscripts/app-tests --all\nscripts/release-build'
check --full --list
if scripts/app-tests NoSuchUITests > error.log 2>&1; then
  echo 'app-tests accepted an unknown class' >&2; exit 1
fi
grep -q NoSuchUITests error.log
echo 'verify fixtures passed'
