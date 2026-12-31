#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

ARCH="$(uname -m)"
DESTINATION="platform=macOS,arch=${ARCH}"

echo "==> [1/4] Running AntiMarkKit SwiftPM unit tests (macOS)..."
SPM_LOG="$(mktemp -t antimark-spm.XXXXXX)"
trap 'rm -f "$SPM_LOG"' EXIT

if ! swift test --package-path Packages/AntiMarkKit >"$SPM_LOG" 2>&1; then
    cat "$SPM_LOG"
    echo "FAILED: SwiftPM unit tests (AntiMarkKit)" >&2
    exit 1
fi
grep -E "(Suite .* (passed|failed) after|Test run with)" "$SPM_LOG" || true

echo "==> [2/4] Verifying AntiMarkKit iOS/iPadOS Simulator SDK build (CoreMarkdown + DocumentIO + Tests)..."
(
    cd "$REPO_ROOT/Packages/AntiMarkKit"
    if command -v xcbeautify >/dev/null 2>&1; then
        xcodebuild build-for-testing \
            -scheme AntiMarkKit-Package \
            -destination "generic/platform=iOS Simulator" \
            CODE_SIGNING_ALLOWED=NO \
            | xcbeautify --quiet --is-ci
    else
        xcodebuild build-for-testing \
            -scheme AntiMarkKit-Package \
            -destination "generic/platform=iOS Simulator" \
            CODE_SIGNING_ALLOWED=NO \
            -quiet
    fi
)

echo "==> [3/4] Verifying AntiMarkiOS iOS/iPadOS Simulator app & test build..."
if command -v xcbeautify >/dev/null 2>&1; then
    xcodebuild build-for-testing \
        -project AntiMark.xcodeproj \
        -scheme AntiMarkiOS \
        -destination "generic/platform=iOS Simulator" \
        CODE_SIGNING_ALLOWED=NO \
        | xcbeautify --quiet --is-ci
else
    xcodebuild build-for-testing \
        -project AntiMark.xcodeproj \
        -scheme AntiMarkiOS \
        -destination "generic/platform=iOS Simulator" \
        CODE_SIGNING_ALLOWED=NO \
        -quiet
fi

echo "==> [4/4] Running macOS Xcode build & test suite (AntiMarkTests + AntiMarkUITests)..."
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
