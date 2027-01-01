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
  func testAlerts() { XCTAssertTrue(true) }
  func testPrivacy() { XCTAssertTrue(true) }
}
SWIFT
git add BrightLightsUITests/SettingsUITests.swift
cat > BrightLightsUITests/StaysUITests.swift <<'SWIFT'
final class StaysUITests {
  func testStay() { XCTAssertTrue(true) }
}
SWIFT
git add BrightLightsUITests/StaysUITests.swift
git commit -qm 'add baseline UI tests'
git update-ref refs/remotes/origin/main HEAD
sed -i.bak 's/func testAlerts()/func testNew() { XCTAssertTrue(true) }\n  func testAlerts()/' BrightLightsUITests/SettingsUITests.swift
rm BrightLightsUITests/SettingsUITests.swift.bak
expected=$'scripts/check-drift.sh\nscripts/app-tests SettingsUITests/testNew'
check --list
git checkout -- BrightLightsUITests/SettingsUITests.swift
sed -i.bak 's/testAlerts() { XCTAssertTrue(true) }/testAlerts() { XCTAssertTrue(false) }/' BrightLightsUITests/SettingsUITests.swift
rm BrightLightsUITests/SettingsUITests.swift.bak
expected=$'scripts/check-drift.sh\nscripts/app-tests SettingsUITests/testAlerts'
check --list
git checkout -- BrightLightsUITests/SettingsUITests.swift
# Moving an unchanged test across classes does not select it.
sed -i.bak '/func testPrivacy()/d' BrightLightsUITests/SettingsUITests.swift
rm BrightLightsUITests/SettingsUITests.swift.bak
sed -i.bak 's/func testStay()/func testPrivacy() { XCTAssertTrue(true) }\n  func testStay()/' BrightLightsUITests/StaysUITests.swift
rm BrightLightsUITests/StaysUITests.swift.bak
expected=$'scripts/check-drift.sh\nscripts/app-tests'
check --list
git checkout -- BrightLightsUITests/SettingsUITests.swift BrightLightsUITests/StaysUITests.swift
# Deleting a test and editing a private helper each run unit tests only.
sed -i.bak '/func testAlerts()/d' BrightLightsUITests/SettingsUITests.swift
rm BrightLightsUITests/SettingsUITests.swift.bak
check --list
git checkout -- BrightLightsUITests/SettingsUITests.swift
echo 'private helper' >> BrightLightsUITests/SettingsUITests.swift
check --list
git checkout -- BrightLightsUITests/SettingsUITests.swift
echo helper > BrightLightsUITests/BrightLightsUITestCase.swift
expected=$'scripts/check-drift.sh\nscripts/app-tests SettingsUITests/testAlerts StaysUITests/testStay'
check --list
rm BrightLightsUITests/BrightLightsUITestCase.swift
git reset -q
rm BrightLightsUITests/SettingsUITests.swift BrightLightsUITests/StaysUITests.swift
echo project > project.yml
expected=$'scripts/check-drift.sh\nscripts/app-tests'
check --list
rm project.yml
expected=$'scripts/check-drift.sh\nscripts/app-tests'
check --list
expected=$'scripts/check-drift.sh\nscripts/app-tests --all\nscripts/release-build'
check --full --list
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
chmod +x bin/xcodebuild
chmod +x bin/xcrun
export PATH="$fixture/bin:$PATH"
cat > BrightLightsUITests/SettingsUITests.swift <<'SWIFT'
final class SettingsUITests { func testAlerts() { XCTAssertTrue(true) } }
SWIFT
if scripts/app-tests SettingsUITests/testMissing > error.log 2>&1; then
  echo 'app-tests accepted an unknown class' >&2; exit 1
fi
grep -q 'SettingsUITests/testMissing' error.log
[[ ! -e xcodebuild-args ]] || exit 1
if scripts/app-tests NoSuchUITests > error.log 2>&1; then
  echo 'app-tests accepted an unknown class' >&2; exit 1
fi
grep -q NoSuchUITests error.log
[[ ! -e xcodebuild-args ]] || exit 1
scripts/app-tests SettingsUITests/testAlerts
grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testAlerts' xcodebuild-args
! grep -q -- '-only-testing:BrightLightsTests' xcodebuild-args
# A renamed-away app source still triggers app tests.
echo app > BrightLights/App.swift
git add BrightLights/App.swift
git commit -qm app
git mv BrightLights/App.swift App.swift
expected=$'scripts/check-drift.sh\nscripts/app-tests'
check --list HEAD
git reset -q --hard HEAD
rm -f App.swift
echo app > 'BrightLights/Été.swift'
check --list HEAD
rm 'BrightLights/Été.swift'
# A deleted UI class still triggers unit tests but is not selected.
echo test > BrightLightsUITests/SettingsUITests.swift
git add BrightLightsUITests/SettingsUITests.swift
git commit -qm ui
git rm -q BrightLightsUITests/SettingsUITests.swift
check --list HEAD
echo 'verify fixtures passed' 
