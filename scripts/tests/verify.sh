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
private let rawPattern = #"\(/*"#
private let backslashPath = "\\"
private let regexPattern = #/"\\"/*"/#
private let evenBackslashes = #/\\/#
private let bareRegex = /abc#/
final class SettingsUITests {
  private func testSeed(_ count: Int) { let pattern = "Pattern: \(String("/*"))" }
  func testAlerts() { let value = "\("}")"; XCTAssertTrue(value.isEmpty) }
  func testNestedRawString() { let value = "\(String(#"hello"#))"; let escaped = #"foo\#\#"#; XCTAssertTrue(value.isEmpty) }
  func testAfterNestedRaw() { XCTAssertTrue(true) }
  func testRegexContexts() {
    let divisor: Int? = 4
    let halves = divisor! / 2
    if /a?/.wholeMatch(in: "a") != nil { _ = halves }
    XCTAssertTrue(halves == 2)
  }
  func testMultilineRaw() {
    let value = #"""
      "end"#
      }
      """#
    XCTAssertTrue(value.isEmpty)
  }
  func testEscapedRawQuote() { let value = #"leading quote ", escaped quote \#"# } still in string"#; XCTAssertTrue(value.isEmpty) }
  func testPrivacy() { XCTAssertTrue(true) }
  @available(*, deprecated, message: "Use function A") func testAttributeStable() { XCTAssertTrue(true) }
}
SWIFT
git add BrightLightsUITests/SettingsUITests.swift
cat > BrightLightsUITests/StaysUITests.swift <<'SWIFT'
final class StaysUITests {
  @MainActor
  func testStay() { XCTAssertTrue(true) }
  func testAardvark() { XCTAssertTrue(true) }
}
SWIFT
git add BrightLightsUITests/StaysUITests.swift
printf '\377' > BrightLightsUITests/fixture.bin
git add BrightLightsUITests/fixture.bin
git commit -qm 'add baseline UI tests'
git update-ref refs/remotes/origin/main HEAD
base="$(git rev-parse origin/main)"
sed -i.bak 's/func testAlerts()/func testNew() { XCTAssertTrue(true) }\n  func testAlerts()/' BrightLightsUITests/SettingsUITests.swift
rm BrightLightsUITests/SettingsUITests.swift.bak
resolved_base="$(git rev-parse ':/add baseline UI tests')"
actual="$(scripts/verify --list ':/add baseline UI tests')"
expected="$(printf 'scripts/check-drift.sh\nscripts/app-tests\nscripts/app-tests --changed-ui-tests %s' "$resolved_base")"
if [[ "$actual" != "$expected" ]]; then
  printf 'expected:\n%s\nactual:\n%s\n' "$expected" "$actual" >&2; exit 1
fi
expected="$(printf 'scripts/check-drift.sh\nscripts/app-tests\nscripts/app-tests --changed-ui-tests %s' "$base")"
check --list
git checkout -- BrightLightsUITests/SettingsUITests.swift
sed -i.bak 's/XCTAssertTrue(value.isEmpty)/XCTAssertFalse(value.isEmpty)/' BrightLightsUITests/SettingsUITests.swift
rm BrightLightsUITests/SettingsUITests.swift.bak
expected="$(printf 'scripts/check-drift.sh\nscripts/app-tests\nscripts/app-tests --changed-ui-tests %s' "$base")"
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
# Renaming both a test file and class leaves its test bodies unchanged.
mv BrightLightsUITests/SettingsUITests.swift BrightLightsUITests/PreferencesUITests.swift
sed -i.bak 's/SettingsUITests/PreferencesUITests/' BrightLightsUITests/PreferencesUITests.swift
rm BrightLightsUITests/PreferencesUITests.swift.bak
expected=$'scripts/check-drift.sh\nscripts/app-tests'
check --list
git checkout HEAD -- BrightLightsUITests/SettingsUITests.swift BrightLightsUITests/StaysUITests.swift
rm BrightLightsUITests/PreferencesUITests.swift
# Deleting a test and editing a private helper each run unit tests only.
sed -i.bak '/func testAlerts()/d' BrightLightsUITests/SettingsUITests.swift
rm BrightLightsUITests/SettingsUITests.swift.bak
check --list
git checkout -- BrightLightsUITests/SettingsUITests.swift
echo 'private helper' >> BrightLightsUITests/SettingsUITests.swift
check --list
git checkout -- BrightLightsUITests/SettingsUITests.swift
echo helper > BrightLightsUITests/BrightLightsUITestCase.swift
expected="$(printf 'scripts/check-drift.sh\nscripts/app-tests\nscripts/app-tests --changed-ui-tests %s --first-and-changed' "$base")"
check --list
smoke="$(scripts/changed-ui-tests "$base" --first-and-changed)"
grep -q '^SettingsUITests/testAlerts$' <<< "$smoke"
grep -q '^StaysUITests/testStay$' <<< "$smoke"
if grep -q '^SettingsUITests/testSeed$' <<< "$smoke"; then
  echo 'parameterized helper occupied the first-test slot' >&2; exit 1
fi
if grep -q '^StaysUITests/testAardvark$' <<< "$smoke"; then
  echo 'shared-base smoke selected alphabetical instead of first-declared test' >&2; exit 1
fi
rm BrightLightsUITests/BrightLightsUITestCase.swift
git reset -q
echo project > project.yml
expected="$(printf 'scripts/check-drift.sh\nscripts/app-tests\nscripts/app-tests --changed-ui-tests %s --first-and-changed' "$base")"
check --list
rm project.yml
rm BrightLightsUITests/SettingsUITests.swift BrightLightsUITests/StaysUITests.swift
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
private let rawPattern = #"\(/*"#
private let backslashPath = "\\"
private let regexPattern = #/"\\"/*"/#
private let evenBackslashes = #/\\/#
private let bareRegex = /abc#/
/*
  @available(
    *, deprecated, message: "disabled"
  ) func testDisabled() {}
*/
final class SettingsUITests {
  private func testSeed(_ count: Int) { let pattern = "Pattern: \(String("/*"))" }
  @available(
    *, deprecated, message: "Use function B"
  ) internal func testAlerts() { XCTAssertTrue(true) }
  func testNestedRawString() { let value = "\(String(#"hello"#))"; let escaped = #"foo\#\#"#; XCTAssertTrue(value.isEmpty) }
  func testAfterNestedRaw() { XCTAssertFalse(true) }
  func testRegexContexts() {
    let divisor: Int? = 4
    let halves = divisor! / 2
    if /a?/.wholeMatch(in: "a") != nil { _ = halves }
    XCTAssertFalse(halves == 2)
  }
  func testMultilineRaw() {
    let value = #"""
      "end"#
      }
      """#
    XCTAssertFalse(value.isEmpty)
  }
  func testEscapedRawQuote() { let value = #"leading quote ", escaped quote \#"# } still in string"#; XCTAssertFalse(value.isEmpty) }
  internal func testInternal() { XCTAssertTrue(true) }
  @available(*, deprecated, message: "See https://example.com") func testURLDeclaration() { XCTAssertTrue(true) }
  @available(*, deprecated, message: "Use function B") func testAttributeStable() { XCTAssertTrue(true) }
  func testLaunch(
  ) { XCTAssertTrue(true) }
  func testNestedComment() { /* outer /* nested */ {{ */ XCTAssertTrue(true) }
  // func testCommentedOut() {}
}
SWIFT
cat > BrightLightsUITests/StaysUITests.swift <<'SWIFT'
final class StaysUITests {
  @MainActor func testStay() { XCTAssertTrue(true) }
  func testNewStay() { XCTAssertTrue(true) }
}
SWIFT
scripts/app-tests --changed-ui-tests "$base"
grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testAlerts' xcodebuild-args
grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testAfterNestedRaw' xcodebuild-args
grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testRegexContexts' xcodebuild-args
if grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testNestedRawString' xcodebuild-args; then
  echo 'nested raw string test body consumed a following edit' >&2; exit 1
fi
grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testMultilineRaw' xcodebuild-args
grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testEscapedRawQuote' xcodebuild-args
grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testInternal' xcodebuild-args
grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testURLDeclaration' xcodebuild-args
grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testLaunch' xcodebuild-args
grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testNestedComment' xcodebuild-args
grep -q -- '-only-testing:BrightLightsUITests/StaysUITests/testNewStay' xcodebuild-args
if grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testAttributeStable' xcodebuild-args; then
  echo 'attribute-only edit selected an unchanged test body' >&2; exit 1
fi
if grep -q -- '-only-testing:BrightLightsUITests/StaysUITests/testStay' xcodebuild-args; then
  echo 'unchanged test selected after adding an inline attribute' >&2; exit 1
fi
if grep -q -- '-only-testing:BrightLightsTests' xcodebuild-args; then
  echo 'changed UI-test batch included app unit tests' >&2; exit 1
fi
rm -f xcodebuild-args
if scripts/app-tests SettingsUITests/testCommentedOut > error.log 2>&1; then
  echo 'app-tests accepted a commented-out declaration' >&2; exit 1
fi
[[ ! -e xcodebuild-args ]] || exit 1
if scripts/app-tests SettingsUITests/testDisabled > error.log 2>&1; then
  echo 'app-tests accepted a block-commented declaration' >&2; exit 1
fi
[[ ! -e xcodebuild-args ]] || exit 1
if scripts/app-tests --changed-ui-tests nonexistent-revision > error.log 2>&1; then
  echo 'app-tests accepted a missing merge base' >&2; exit 1
fi
[[ ! -e xcodebuild-args ]] || exit 1
rm BrightLightsUITests/StaysUITests.swift
if scripts/app-tests SettingsUITests/testMissing > error.log 2>&1; then
  echo 'app-tests accepted an unknown class' >&2; exit 1
fi
grep -q 'SettingsUITests/testMissing' error.log
[[ ! -e xcodebuild-args ]] || exit 1
if scripts/app-tests SettingsUITests/Alerts > error.log 2>&1; then
  echo 'app-tests accepted a method-name suffix' >&2; exit 1
fi
grep -q 'SettingsUITests/Alerts' error.log
[[ ! -e xcodebuild-args ]] || exit 1
if scripts/app-tests NoSuchUITests > error.log 2>&1; then
  echo 'app-tests accepted an unknown class' >&2; exit 1
fi
grep -q NoSuchUITests error.log
[[ ! -e xcodebuild-args ]] || exit 1
scripts/app-tests SettingsUITests/testAlerts
grep -q -- '-only-testing:BrightLightsUITests/SettingsUITests/testAlerts' xcodebuild-args
if grep -q -- '-only-testing:BrightLightsTests' xcodebuild-args; then
  echo 'single-test run included app unit tests' >&2; exit 1
fi
scripts/app-tests SettingsUITests SettingsUITests/testAlerts
grep -q -- '-only-testing:BrightLightsTests' xcodebuild-args
# Restore the baseline UI tests before checking a renamed app source.
git checkout HEAD -- BrightLightsUITests/SettingsUITests.swift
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
