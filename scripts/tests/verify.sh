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
git reset -q
rm BrightLightsUITests/SettingsUITests.swift BrightLightsUITests/StaysUITests.swift
echo project > project.yml
check --list
rm project.yml
expected='scripts/check-drift.sh'
check --list
expected=$'scripts/check-drift.sh\nscripts/app-tests --all\nscripts/release-build'
check --full --list
mkdir bin
cat > bin/xcodebuild <<'STUB'
#!/usr/bin/env bash
touch xcodebuild-started
STUB
chmod +x bin/xcodebuild
export PATH="$fixture/bin:$PATH"
if scripts/app-tests NoSuchUITests > error.log 2>&1; then
  echo 'app-tests accepted an unknown class' >&2; exit 1
fi
grep -q NoSuchUITests error.log
[[ ! -e xcodebuild-started ]]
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
