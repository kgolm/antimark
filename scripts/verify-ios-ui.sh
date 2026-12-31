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

IPHONE_DEVICE="${ANTIMARK_IPHONE_SIM:-$(pick_simulator "iPhone" "iPhone 17e" "iPhone 17" "iPhone 18 Pro" "iPhone 18 Pro Max")}"
IPAD_DEVICE="${ANTIMARK_IPAD_SIM:-$(pick_simulator "iPad" "iPad Pro 13-inch (M5)" "iPad Pro 11-inch (M5)" "iPad Air 13-inch (M4)")}"

slugify() {
    printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//'
}

IPHONE_DIR="${SCREENSHOT_ROOT}/$(slugify "$IPHONE_DEVICE")"
IPAD_DIR="${SCREENSHOT_ROOT}/$(slugify "$IPAD_DEVICE")"

rm -rf "$IPHONE_DIR" "$IPAD_DIR"
mkdir -p "$IPHONE_DIR" "$IPAD_DIR"

echo "==> [1/4] Running AntiMarkiOSTests (unit & artifact E2E tests) on '${IPHONE_DEVICE}'..."
xcrun simctl boot "$IPHONE_DEVICE" 2>/dev/null || true
if command -v xcbeautify >/dev/null 2>&1; then
    xcodebuild test \
        -project AntiMark.xcodeproj \
        -scheme AntiMarkiOS \
        -destination "platform=iOS Simulator,name=${IPHONE_DEVICE}" \
        -derivedDataPath "$DERIVED_DATA" \
        | xcbeautify --quiet --is-ci
else
    xcodebuild test \
        -project AntiMark.xcodeproj \
        -scheme AntiMarkiOS \
        -destination "platform=iOS Simulator,name=${IPHONE_DEVICE}" \
        -derivedDataPath "$DERIVED_DATA" \
        -quiet
fi

echo "==> [2/4] Building AntiMarkiOSUI (app + XCUITest runner) for iOS Simulator..."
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

    echo "==> ${step_label} Running AntiMarkiOSUITests (DE + EN) on '${device_name}'..."
    xcrun simctl boot "$device_name" 2>/dev/null || true

    local ui_tests=(
        "AntiMarkiOSUITests/AntiMarkiOSUITests/testGermanCoreFlowsUndoPreviewShareRenameAndPersistence"
        "AntiMarkiOSUITests/AntiMarkiOSUITests/testEnglishLocaleCoreFlows"
        "AntiMarkiOSUITests/AntiMarkiOSUITests/testIncomingShareURLHandoffAndPathTraversalRejection"
    )
    for test_id in "${ui_tests[@]}"; do
        # Terminate app and clear only incoming Share handoff staging inside the App Group container.
        # Never uninstall the app, kill `com.apple.FileProvider`, or delete files inside `Documents/`
        # from the host while the simulator is booted — doing so desynchronizes `fileproviderd`'s
        # document-ID database and triggers `NSFileProviderErrorDomain -1005` / `DOCErrorDomain 1`.
        xcrun simctl terminate "$device_name" de.antimark.ios 2>/dev/null || true
        local app_group_dir=""
        app_group_dir="$(xcrun simctl get_app_container "$device_name" de.antimark.ios groups 2>/dev/null | awk '$1 == "group.de.antimark.shared" { print $2; exit }' || true)"
        if [[ -n "$app_group_dir" && -d "${app_group_dir}/AntiMarkShareHandoff" ]]; then
            find "${app_group_dir}/AntiMarkShareHandoff" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true
        fi

        if command -v xcbeautify >/dev/null 2>&1; then
            TEST_RUNNER_ANTIMARK_SCREENSHOT_DIR="$screenshot_dir" \
            TEST_RUNNER_ANTIMARK_APP_GROUP_DIR="$app_group_dir" \
            xcodebuild test-without-building \
                -project AntiMark.xcodeproj \
                -scheme AntiMarkiOSUI \
                -destination "platform=iOS Simulator,name=${device_name}" \
                -derivedDataPath "$DERIVED_DATA" \
                -only-testing:"$test_id" \
                | xcbeautify --quiet --is-ci
        else
            TEST_RUNNER_ANTIMARK_SCREENSHOT_DIR="$screenshot_dir" \
            TEST_RUNNER_ANTIMARK_APP_GROUP_DIR="$app_group_dir" \
            xcodebuild test-without-building \
                -project AntiMark.xcodeproj \
                -scheme AntiMarkiOSUI \
                -destination "platform=iOS Simulator,name=${device_name}" \
                -derivedDataPath "$DERIVED_DATA" \
                -only-testing:"$test_id" \
                -quiet
        fi
    done

    local png_count
    png_count="$(find "$screenshot_dir" -maxdepth 1 -name '*.png' -size +0c | wc -l | tr -d ' ')"
    if [[ "$png_count" -eq 0 ]]; then
        echo "ERROR: Expected screenshots in ${screenshot_dir}, found 0 PNG files." >&2
        exit 1
    fi
    echo "    Captured ${png_count} screenshots -> ${screenshot_dir}"
}

run_device_suite "[3/4]" "$IPHONE_DEVICE" "$IPHONE_DIR"
run_device_suite "[4/4]" "$IPAD_DEVICE" "$IPAD_DIR"

echo ""
echo "==> All AntiMarkiOS Unit/E2E & XCUITests (DE + EN) passed!"
echo "    iPhone (${IPHONE_DEVICE}) screenshots: ${IPHONE_DIR}"
echo "    iPad   (${IPAD_DEVICE}) screenshots:   ${IPAD_DIR}"
