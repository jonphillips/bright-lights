#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
app_test_simulator="iPad Pro 13-inch (M5)"
app_test_workers=3
cd "$repo_root"

if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode-beta.app/Contents/Developer ]]; then
  export DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer
fi

quiet_run="${JON_PLATFORM:-$HOME/code/jon-platform}/scripts/quiet-run"
qr=()
if [[ -x "$quiet_run" ]]; then qr=("$quiet_run"); fi

if ! cmp -s docs/sources/registry.json BrightLightsLibrary/Sources/BrightLightsSchema/Resources/registry.json; then
  echo "check-drift.sh: bundled source registry is out of date; copy docs/sources/registry.json into BrightLightsSchema/Resources." >&2
  exit 1
fi

if git cat-file -e origin/main:docs/sources/registry.json 2>/dev/null; then
  if ! git diff --quiet origin/main -- docs/sources/registry.json; then
    python3 - docs/sources/registry.json <(git show origin/main:docs/sources/registry.json) <<'PY'
import json
import sys

def version(path):
    with open(path, encoding="utf-8") as file:
        parts = json.load(file)["registry_version"].split(".")
    if not parts or any(not part.isdigit() for part in parts):
        raise SystemExit(f"invalid registry_version in {path}")
    return tuple(map(int, parts))

current, baseline = map(version, sys.argv[1:])
width = max(len(current), len(baseline))
current += (0,) * (width - len(current))
baseline += (0,) * (width - len(baseline))
if current <= baseline:
    raise SystemExit("check-drift.sh: registry changed without a higher registry_version")
PY
  fi
else
  echo "check-drift.sh: skipped registry version comparison; origin/main is unavailable."
fi

xcodegen generate
scripts/install-bright-lights -n
"${qr[@]}" swiftlint lint --strict
env -u BRIGHT_LIGHTS_LIVE_MODEL_TEST "${qr[@]}" swift test --package-path BrightLightsLibrary
"${qr[@]}" swift test --package-path BrightLightsMCP
scripts/tests/check-report.sh
test_source_count="$(find BrightLightsTests -type f -name '*.swift' | wc -l | tr -d ' ')"
if [[ "$test_source_count" -eq 0 ]]; then
  echo "check-drift.sh: BrightLightsTests has no Swift source to compile." >&2
  exit 1
fi
ui_test_source_count="$(find BrightLightsUITests -type f -name '*.swift' | wc -l | tr -d ' ')"
if [[ "$ui_test_source_count" -eq 0 ]]; then
  echo "check-drift.sh: BrightLightsUITests has no Swift source to compile." >&2
  exit 1
fi
"${qr[@]}" xcodebuild -project BrightLights.xcodeproj -scheme BrightLights \
  -destination 'generic/platform=iOS Simulator' -onlyUsePackageVersionsFromResolvedFile build-for-testing
if [[ "${BRIGHT_LIGHTS_RUN_APP_TESTS:-}" == 1 ]]; then
  simulator_udid="$(xcrun simctl list devices available --json | python3 -c '
import json, sys
name = sys.argv[1]
devices = json.load(sys.stdin)["devices"]
matches = [device["udid"] for group in devices.values() for device in group if device["name"] == name]
if len(matches) != 1:
    sys.exit(f"check-drift.sh: expected one available simulator named {name}; found {len(matches)}.")
print(matches[0])
' "$app_test_simulator")"
  xcrun simctl bootstatus "$simulator_udid" -b
  xcrun simctl uninstall "$simulator_udid" com.jonphillips.BrightLights
  "${qr[@]}" xcodebuild test-without-building -project BrightLights.xcodeproj -scheme BrightLights \
    -destination "platform=iOS Simulator,id=$simulator_udid" -onlyUsePackageVersionsFromResolvedFile \
    -parallel-testing-enabled YES -parallel-testing-worker-count "$app_test_workers"
fi
"${qr[@]}" xcodebuild -project BrightLights.xcodeproj -scheme BrightLights \
  -destination 'generic/platform=iOS Simulator' -onlyUsePackageVersionsFromResolvedFile -configuration Release build
"${qr[@]}" xcodebuild -project BrightLights.xcodeproj -scheme BrightLights \
  -destination 'generic/platform=macOS' -onlyUsePackageVersionsFromResolvedFile \
  CODE_SIGNING_ALLOWED=NO build

if [[ "${BRIGHT_LIGHTS_RUN_APP_TESTS:-}" == 1 ]]; then
  echo "check-drift.sh: registry, SwiftLint, BrightLightsLibrary and BrightLightsMCP tests, check-report fixture, app tests, iOS Release and macOS builds passed."
else
  echo "App tests: COMPILED AND LINKED, NOT RUN."
  echo "Set BRIGHT_LIGHTS_RUN_APP_TESTS=1 to run them on the iPad simulator (verification.md line 2)."
  echo "check-drift.sh: registry, SwiftLint, BrightLightsLibrary and BrightLightsMCP tests, check-report fixture, app test bundle, iOS Release and macOS builds passed."
fi

check_handoff="${JON_PLATFORM:-$HOME/code/jon-platform}/scripts/check-handoff"
if [[ -x "$check_handoff" ]]; then
  "$check_handoff"
fi
