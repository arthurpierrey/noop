#!/bin/zsh
# Local verification of the committed tree. On success it stamps the tree hash that .githooks/pre-push
# requires before main can be pushed.
#
# Covers: every Swift package's tests, StrandTests on macOS, the NOOPiOS simulator build, the Tools
# Python tests and the doc-comment lint. Does NOT cover Android: that needs a JDK and the SDK, see
# docs/BUILD.md.
#
# NOOP_VERIFY_DIR   where build products go (default: ~/Library/Caches/noop-verify)
# PYTHON            a Python 3.10 or later (default: python3)

set -u
cd "$(git rev-parse --show-toplevel)" || exit 1
root=$PWD
out=${NOOP_VERIFY_DIR:-$HOME/Library/Caches/noop-verify}
py=${PYTHON:-python3}
stamp="$(git rev-parse --git-common-dir)/verify-ok"
[[ -z "$(git status --porcelain)" ]] || { echo "verify: commit or remove local changes first." >&2; exit 1; }
tree=$(git rev-parse 'HEAD^{tree}')
rm -f "$stamp"
mkdir -p "$out/logs"
failed=()

step() { # name, command...
  local name=$1; shift
  if "$@" > "$out/logs/$name.log" 2>&1; then echo "ok    $name"; else echo "FAIL  $name ($out/logs/$name.log)"; return 1; fi
}

packages() {
  local rc=0 dir name skip
  for dir in Packages/*/Package.swift; do
    dir=${dir:h}; name=${dir:t}; skip=()
    # This test asserts English words and `swift test` cannot set the language of the run.
    if [[ $name == StrandDesign && "$(defaults read -g AppleLanguages 2>/dev/null | sed -n 2p)" != *en* ]]; then
      skip=(--skip testRecoveryStateWords); echo "note  StrandDesign: testRecoveryStateWords skipped, this Mac is not in English"
    fi
    step "package-$name" swift test --package-path "$dir" --scratch-path "$out/packages/$name" $skip || rc=1
  done
  return $rc
}

app() {
  local rc=0 common
  common=(-project Strand.xcodeproj -derivedDataPath "$out/dd" -clonedSourcePackagesDirPath "$out/sp"
          COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES)
  # The suite asserts English copy, so it runs in English. AppLanguageTests checks the language override
  # itself, which that option replaces, so it runs apart without it.
  step app-tests xcodebuild test -scheme Strand -destination 'platform=macOS' -testLanguage en -testRegion US \
    -skip-testing:StrandTests/AppLanguageTests $common || rc=1
  step app-language-tests xcodebuild test -scheme Strand -destination 'platform=macOS' \
    -only-testing:StrandTests/AppLanguageTests $common || rc=1
  step ios-build xcodebuild build -scheme NOOPiOS -destination 'generic/platform=iOS Simulator' ARCHS=arm64 $common || rc=1
  return $rc
}

tools() {
  local rc=0
  # macOS reaches its temporary folder through a symlink, and some of these tests compare resolved paths.
  local -x TMPDIR="$(cd "${TMPDIR:-/tmp}" && pwd -P)"
  step tools-python "$py" -m unittest discover -s Tools -p 'test_*.py' || rc=1
  step doc-comments "$py" Tools/doc_comment_lint.py || rc=1
  return $rc
}

step xcodegen xcodegen generate || exit 1
git checkout -q -- StrandiOS/Resources/Info.plist   # xcodegen rewrites this tracked file

packages & p=$!
app & a=$!
tools & t=$!
wait $p || failed+=packages
wait $a || failed+=app
wait $t || failed+=tools

if (( $#failed )); then echo "verify: FAILED ($failed)"; exit 1; fi
[[ -z "$(git status --porcelain)" && "$(git rev-parse 'HEAD^{tree}')" == "$tree" ]] || { echo "verify: the tree changed during the run." >&2; exit 1; }
echo "$tree" > "$stamp"
echo "verify: passed on tree $tree (Android not covered)"
