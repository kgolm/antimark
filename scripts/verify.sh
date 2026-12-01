#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

ARCH="$(uname -m)"
DESTINATION="platform=macOS,arch=${ARCH}"

echo "==> [1/2] Running AntiMarkKit SwiftPM unit tests..."
SPM_LOG="$(mktemp -t antimark-spm.XXXXXX)"
trap 'rm -f "$SPM_LOG"' EXIT

if ! swift test --package-path Packages/AntiMarkKit >"$SPM_LOG" 2>&1; then
    cat "$SPM_LOG"
    echo "FAILED: SwiftPM unit tests (AntiMarkKit)" >&2
    exit 1
fi
grep -E "(Test run with|passed after)" "$SPM_LOG" | tail -n 6 || true

echo "==> [2/2] Running Xcode build & test suite (AntiMarkTests + AntiMarkUITests)..."
if command -v xcbeautify >/dev/null 2>&1; then
    xcodebuild test \
        -project AntiMark.xcodeproj \
        -scheme AntiMark \
        -destination "$DESTINATION" \
        | xcbeautify --quiet --is-ci
else
    xcodebuild test \
        -project AntiMark.xcodeproj \
        -scheme AntiMark \
        -destination "$DESTINATION" \
        -quiet
fi

echo "==> All AntiMark verification gates passed."
