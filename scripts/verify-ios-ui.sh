#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

SCREENSHOT_ROOT="${ANTIMARK_SCREENSHOT_ROOT:-/tmp/antimark-ios-screenshots}"
DERIVED_DATA="${ANTIMARK_IOS_UI_DERIVED_DATA:-/tmp/antimark-ios-ui-build}"

pick_simulator() {
    local family="$1"
    shift
    local available
    available="$(xcrun simctl list devices available)"
    for preferred in "$@"; do
        if grep -Fq "    ${preferred} (" <<<"$available"; then
            printf '%s\n' "$preferred"
            return 0
        fi
    done
    local fallback
    fallback="$(grep -E "    ${family} " <<<"$available" | head -n 1 | sed -E 's/^[[:space:]]+([^(]+) \([0-9A-F-]+\).*/\1/' | sed 's/[[:space:]]*$//')"
    if [[ -n "$fallback" ]]; then
        printf '%s\n' "$fallback"
        return 0
    fi
    echo "ERROR: No available ${family} iOS Simulator found." >&2
    exit 1
}

IPHONE_DEVICE="${ANTIMARK_IPHONE_SIM:-$(pick_simulator "iPhone" "iPhone 18 Pro Max" "iPhone 18 Pro" "iPhone 17 Pro" "iPhone 16 Pro")}"
IPAD_DEVICE="${ANTIMARK_IPAD_SIM:-$(pick_simulator "iPad" "iPad Pro 13-inch (M5)" "iPad Pro 11-inch (M5)" "iPad Air 13-inch (M3)")}"

slugify() {
    printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//'
}

IPHONE_DIR="${SCREENSHOT_ROOT}/$(slugify "$IPHONE_DEVICE")"
IPAD_DIR="${SCREENSHOT_ROOT}/$(slugify "$IPAD_DEVICE")"

rm -rf "$IPHONE_DIR" "$IPAD_DIR"
mkdir -p "$IPHONE_DIR" "$IPAD_DIR"

echo "==> [1/3] Building AntiMarkiOSUI (app + XCUITest runner) for iOS Simulator..."
if command -v xcbeautify >/dev/null 2>&1; then
    xcodebuild build-for-testing \
        -project AntiMark.xcodeproj \
        -scheme AntiMarkiOSUI \
        -destination "generic/platform=iOS Simulator" \
        -derivedDataPath "$DERIVED_DATA" \
        | xcbeautify --quiet --is-ci
else
    xcodebuild build-for-testing \
        -project AntiMark.xcodeproj \
        -scheme AntiMarkiOSUI \
        -destination "generic/platform=iOS Simulator" \
        -derivedDataPath "$DERIVED_DATA" \
        -quiet
fi

run_device_suite() {
    local step_label="$1"
    local device_name="$2"
    local screenshot_dir="$3"

    echo "==> ${step_label} Running AntiMarkiOSUITests on '${device_name}'..."
    xcrun simctl boot "$device_name" 2>/dev/null || true

    if command -v xcbeautify >/dev/null 2>&1; then
        TEST_RUNNER_ANTIMARK_SCREENSHOT_DIR="$screenshot_dir" \
        xcodebuild test-without-building \
            -project AntiMark.xcodeproj \
            -scheme AntiMarkiOSUI \
            -destination "platform=iOS Simulator,name=${device_name}" \
            -derivedDataPath "$DERIVED_DATA" \
            | xcbeautify --quiet --is-ci
    else
        TEST_RUNNER_ANTIMARK_SCREENSHOT_DIR="$screenshot_dir" \
        xcodebuild test-without-building \
            -project AntiMark.xcodeproj \
            -scheme AntiMarkiOSUI \
            -destination "platform=iOS Simulator,name=${device_name}" \
            -derivedDataPath "$DERIVED_DATA" \
            -quiet
    fi

    local png_count
    png_count="$(find "$screenshot_dir" -maxdepth 1 -name '*.png' -size +0c | wc -l | tr -d ' ')"
    if [[ "$png_count" -eq 0 ]]; then
        echo "ERROR: Expected screenshots in ${screenshot_dir}, found 0 PNG files." >&2
        exit 1
    fi
    echo "    Captured ${png_count} screenshots -> ${screenshot_dir}"
}

run_device_suite "[2/3]" "$IPHONE_DEVICE" "$IPHONE_DIR"
run_device_suite "[3/3]" "$IPAD_DEVICE" "$IPAD_DIR"

echo ""
echo "==> All AntiMarkiOS XCUITests passed!"
echo "    iPhone (${IPHONE_DEVICE}) screenshots: ${IPHONE_DIR}"
echo "    iPad   (${IPAD_DEVICE}) screenshots:   ${IPAD_DIR}"
