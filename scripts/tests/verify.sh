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
cp "$root/scripts/verify" "$root/scripts/app-tests" "$root/scripts/changed-ui-tests" scripts/
echo base > base
git add .
git commit -qm base
git update-ref refs/remotes/origin/main HEAD

check() {
  local actual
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

cat > BrightLightsUITests/SettingsUITests.swift <<'SWIFT'
final class SettingsUITests {
  private func testSeed(_ count: Int) {
    _ = count
  }
  func testAlerts() {
    XCTAssertTrue(true)
  }
  func testPrivacy() {
    XCTAssertTrue(true)
  }
  func testInline() { XCTAssertTrue(true) }
}
SWIFT
cat > BrightLightsUITests/StaysUITests.swift <<'SWIFT'
final class StaysUITests {
  @MainActor
  func testStay() {
    XCTAssertTrue(true)
  }
  func testAardvark() {
    XCTAssertTrue(true)
  }
}
SWIFT
git add BrightLightsUITests
git commit -qm 'add baseline UI tests'
base="$(git rev-parse HEAD)"

mkdir bin
cat > bin/xcodebuild <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" > xcodebuild-args
STUB
cat > bin/xcrun <<'STUB'
#!/usr/bin/env bash
if [[ "$1 $2 $3" == 'simctl list devices' ]]; then
  printf '{"devices":{"sim":[{"name":"iPad Pro 13-inch (M5)","udid":"fixture"}]}}'
fi
STUB
chmod +x bin/xcodebuild bin/xcrun
export PATH="$fixture/bin:$PATH"

# A new declaration is selected.
python3 - <<'PY'
p='BrightLightsUITests/SettingsUITests.swift'
s=open(p).read().replace('  func testAlerts() {', '  func testNew() {\n    XCTAssertTrue(true)\n  }\n  func testAlerts() {')
open(p,'w').write(s)
PY
expected="$(printf 'scripts/check-drift.sh\nscripts/app-tests\nscripts/app-tests --changed-ui-tests %s' "$base")"
check --list "$base"
scripts/app-tests --changed-ui-tests "$base"
grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testNew' xcodebuild-args
if grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testAlerts' xcodebuild-args; then
  echo 'new-test case selected the wrong test' >&2; exit 1
fi
git checkout -- BrightLightsUITests/SettingsUITests.swift

# An edited test is selected; moving an unchanged test across classes is not.
sed -i.bak '/func testAlerts()/,+1 s/XCTAssertTrue/XCTAssertFalse/' BrightLightsUITests/SettingsUITests.swift
rm BrightLightsUITests/SettingsUITests.swift.bak
expected="$(printf 'scripts/check-drift.sh\nscripts/app-tests\nscripts/app-tests --changed-ui-tests %s' "$base")"
check --list "$base"
scripts/app-tests --changed-ui-tests "$base"
grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testAlerts' xcodebuild-args
if grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testPrivacy' xcodebuild-args; then
  echo 'edited-test case selected an unchanged test' >&2; exit 1
fi
git checkout -- BrightLightsUITests/SettingsUITests.swift
sed -i.bak '/func testPrivacy()/d' BrightLightsUITests/SettingsUITests.swift
rm BrightLightsUITests/SettingsUITests.swift.bak
sed -i.bak '/func testAardvark()/i\
  func testPrivacy() {\
    XCTAssertTrue(true)\
  }' BrightLightsUITests/StaysUITests.swift
rm BrightLightsUITests/StaysUITests.swift.bak
expected=$'scripts/check-drift.sh\nscripts/app-tests'
check --list "$base"
git checkout -- BrightLightsUITests/SettingsUITests.swift BrightLightsUITests/StaysUITests.swift

# Renamed file, deleted test and private helper edit do not select unchanged tests.
mv BrightLightsUITests/SettingsUITests.swift BrightLightsUITests/PreferencesUITests.swift
sed -i.bak 's/SettingsUITests/PreferencesUITests/' BrightLightsUITests/PreferencesUITests.swift
rm BrightLightsUITests/PreferencesUITests.swift.bak
check --list "$base"
git checkout HEAD -- BrightLightsUITests/SettingsUITests.swift
rm BrightLightsUITests/PreferencesUITests.swift
sed -i.bak '/func testAlerts()/,+2d' BrightLightsUITests/SettingsUITests.swift
rm BrightLightsUITests/SettingsUITests.swift.bak
check --list "$base"
git checkout -- BrightLightsUITests/SettingsUITests.swift
echo 'private helper' >> BrightLightsUITests/SettingsUITests.swift
check --list "$base"
git checkout -- BrightLightsUITests/SettingsUITests.swift

# The first-declared test is selected for base-class and project changes.
echo helper > BrightLightsUITests/BrightLightsUITestCase.swift
expected="$(printf 'scripts/check-drift.sh\nscripts/app-tests\nscripts/app-tests --changed-ui-tests %s --first-and-changed' "$base")"
check --list "$base"
smoke="$(scripts/changed-ui-tests "$base" --first-and-changed)"
grep -q '^SettingsUITests/testAlerts$' <<< "$smoke"
grep -q '^StaysUITests/testStay$' <<< "$smoke"
if grep -q 'testSeed\|testAardvark' <<< "$smoke"; then
  echo 'selected helper or alphabetic instead of first-declared test' >&2; exit 1
fi
rm BrightLightsUITests/BrightLightsUITestCase.swift
echo project > project.yml
check --list "$base"
rm project.yml

# Missing merge base, unknown test, suffix and parameterized helper are rejected at the CLI.
rm -f xcodebuild-args
if scripts/app-tests --changed-ui-tests missing-revision > error.log 2>&1; then
  echo 'accepted a missing merge base' >&2; exit 1
fi
[[ ! -e xcodebuild-args ]] || { echo 'missing merge base reached xcodebuild' >&2; exit 1; }
for selector in SettingsUITests/testUnknown SettingsUITests/Alerts SettingsUITests/testSeed; do
  if scripts/app-tests "$selector" > error.log 2>&1; then
    echo "accepted invalid selector: $selector" >&2; exit 1
  fi
  [[ ! -e xcodebuild-args ]] || { echo "invalid selector reached xcodebuild: $selector" >&2; exit 1; }
done
if scripts/changed-ui-tests --declares BrightLightsUITests/SettingsUITests.swift testAlertsSuffix; then
  echo 'accepted a longer method-name suffix' >&2; exit 1
fi
if scripts/changed-ui-tests --declares BrightLightsUITests/SettingsUITests.swift testSeed; then
  echo 'accepted a parameterized helper' >&2; exit 1
fi

# An unclosed current test fails and identifies its file and declaration line.
cat > BrightLightsUITests/BrokenUITests.swift <<'SWIFT'
final class BrokenUITests {
  func testBroken() {
    XCTAssertTrue(true)
}
SWIFT
if scripts/changed-ui-tests "$base" > error.log 2>&1; then
  echo 'accepted a test without a closing line' >&2; exit 1
fi
grep -q 'BrightLightsUITests/BrokenUITests.swift:2:' error.log
rm BrightLightsUITests/BrokenUITests.swift

scripts/app-tests SettingsUITests/testAlerts
grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testAlerts' xcodebuild-args
if grep -q -- '-only-testing:BrightLightsTests' xcodebuild-args; then
  echo 'single-test run included app unit tests' >&2; exit 1
fi
scripts/app-tests SettingsUITests SettingsUITests/testAlerts
grep -q -- '-only-testing:BrightLightsTests' xcodebuild-args

# With no arguments it runs the unit tests only, under macOS's own bash 3.2 too, where an empty array is unbound.
for shell in /bin/bash bash; do
  rm -f xcodebuild-args
  "$shell" scripts/app-tests
  grep -q -- '-only-testing:BrightLightsTests' xcodebuild-args
  if grep -q -- '-only-testing:BrightLightsUITests' xcodebuild-args; then
    echo "a plain run included UI tests ($shell)" >&2; exit 1
  fi
done
rm -f xcodebuild-args
if scripts/app-tests NoSuchUITests > error.log 2>&1; then
  echo 'accepted an unknown class' >&2; exit 1
fi
grep -q NoSuchUITests error.log
[[ ! -e xcodebuild-args ]] || { echo 'unknown class reached xcodebuild' >&2; exit 1; }

expected=$'scripts/check-drift.sh\nscripts/app-tests --all\nscripts/release-build'
check --full --list

# A renamed-away app source still triggers app tests, as does a non-ASCII path.
echo app > BrightLights/App.swift
git add BrightLights/App.swift
git commit -qm app
git mv BrightLights/App.swift App.swift
expected=$'scripts/check-drift.sh\nscripts/app-tests'
check --list HEAD
git reset -q --hard HEAD
echo app > 'BrightLights/Été.swift'
check --list HEAD
rm 'BrightLights/Été.swift'

# A deleted UI class still triggers the unit tests, and isn't selected.
git rm -q BrightLightsUITests/SettingsUITests.swift
check --list HEAD

echo 'verify fixtures passed'
