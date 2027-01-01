#!/usr/bin/env bash
set -euo pipefail

# Prevent macOS Idle/Maintenance Sleep while running unattended simulator XCUITests
# (avoids 10–16 min DarkWake stalls and XCTest "Timed out while synthesizing event" errors).
if [[ "${ANTIMARK_CAFFEINATED:-0}" != "1" ]] && command -v caffeinate >/dev/null 2>&1; then
    export ANTIMARK_CAFFEINATED=1
    exec caffeinate -ims -- "$0" "$@"
fi

SECONDS=0
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

SCREENSHOT_ROOT="${ANTIMARK_SCREENSHOT_ROOT:-/tmp/antimark-ios-screenshots}"
DERIVED_DATA="${ANTIMARK_IOS_UI_DERIVED_DATA:-/tmp/antimark-ios-ui-build}"
EPHEMERAL_PREFIX="AntiMark-Verify-"
EPHEMERAL_UDIDS=()

cleanup_ephemeral_simulators() {
    for udid in "${EPHEMERAL_UDIDS[@]:-}"; do
        [[ -z "$udid" ]] && continue
        xcrun simctl shutdown "$udid" 2>/dev/null || true
        xcrun simctl delete "$udid" 2>/dev/null || true
    done
}
trap cleanup_ephemeral_simulators EXIT INT TERM

sweep_orphaned_ephemeral_simulators() {
    local orphans
    orphans="$(xcrun simctl list devices -j | python3 -c '
import json, sys
prefix = sys.argv[1]
data = json.load(sys.stdin)
for devs in data.get("devices", {}).values():
    for d in devs:
        if d.get("name", "").startswith(prefix):
            print(d["udid"])
' "$EPHEMERAL_PREFIX")"
    if [[ -n "$orphans" ]]; then
        while IFS= read -r udid; do
            [[ -z "$udid" ]] && continue
            xcrun simctl shutdown "$udid" 2>/dev/null || true
            xcrun simctl delete "$udid" 2>/dev/null || true
        done <<<"$orphans"
    fi
}

resolve_latest_ios_runtime() {
    xcrun simctl list runtimes available -j | python3 -c '
import json, sys
data = json.load(sys.stdin)
ios = [r for r in data.get("runtimes", []) if r.get("isAvailable") and "iOS" in r.get("name", "")]
ios.sort(key=lambda r: tuple(int(x) for x in r.get("version", "0").split(".") if x.isdigit()))
if not ios:
    sys.exit(1)
print(ios[-1]["identifier"])
'
}

resolve_device_type() {
    local family="$1"
    shift
    xcrun simctl list devicetypes -j | python3 -c '
import json, sys
family = sys.argv[1]
preferred = sys.argv[2:]
data = json.load(sys.stdin)
types = data.get("devicetypes", [])
by_name = {t["name"]: t for t in types}
for pref in preferred:
    if pref in by_name:
        t = by_name[pref]
        print(t["identifier"] + "\t" + t["name"])
        sys.exit(0)
    # Match variants like "iPad Pro 13-inch (M5) (16GB)" for preferred label "iPad Pro 13-inch (M5)"
    for t in types:
        if t["name"].startswith(pref + " "):
            print(t["identifier"] + "\t" + pref)
            sys.exit(0)
for t in types:
    if t.get("productFamily") == family or t["name"].startswith(family + " "):
        print(t["identifier"] + "\t" + t["name"])
        sys.exit(0)
sys.exit(1)
' "$family" "$@"
}

resolve_existing_simulator_udid() {
    local query="$1"
    xcrun simctl list devices available -j | python3 -c '
import json, sys
query = sys.argv[1]
data = json.load(sys.stdin)
for devs in data.get("devices", {}).values():
    for d in devs:
        if d.get("isAvailable") and (d.get("udid") == query or d.get("name") == query):
            print(d["udid"])
            sys.exit(0)
sys.exit(1)
' "$query"
}

create_ephemeral_simulator() {
    local role="$1"
    local device_type_id="$2"
    local runtime_id="$3"
    local sim_name="${EPHEMERAL_PREFIX}${role}-$$"
    local udid
    udid="$(xcrun simctl create "$sim_name" "$device_type_id" "$runtime_id")"
    EPHEMERAL_UDIDS+=("$udid")
    printf '%s\n' "$udid"
}

destroy_ephemeral_simulator() {
    local target_udid="$1"
    xcrun simctl shutdown "$target_udid" 2>/dev/null || true
    xcrun simctl delete "$target_udid" 2>/dev/null || true
    local remaining=()
    for udid in "${EPHEMERAL_UDIDS[@]:-}"; do
        if [[ -n "$udid" && "$udid" != "$target_udid" ]]; then
            remaining+=("$udid")
        fi
    done
    EPHEMERAL_UDIDS=("${remaining[@]:-}")
}

slugify() {
    printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//'
}

sweep_orphaned_ephemeral_simulators
IOS_RUNTIME_ID="$(resolve_latest_ios_runtime)"

IPHONE_EPHEMERAL=0
if [[ -n "${ANTIMARK_IPHONE_SIM:-}" ]]; then
    IPHONE_LABEL="$ANTIMARK_IPHONE_SIM"
    IPHONE_UDID="$(resolve_existing_simulator_udid "$ANTIMARK_IPHONE_SIM")"
else
    IFS=$'\t' read -r IPHONE_TYPE_ID IPHONE_LABEL <<<"$(resolve_device_type "iPhone" "iPhone 17e" "iPhone 17" "iPhone 18 Pro" "iPhone 18 Pro Max")"
    IPHONE_EPHEMERAL=1
fi

IPAD_EPHEMERAL=0
if [[ -n "${ANTIMARK_IPAD_SIM:-}" ]]; then
    IPAD_LABEL="$ANTIMARK_IPAD_SIM"
    IPAD_UDID="$(resolve_existing_simulator_udid "$ANTIMARK_IPAD_SIM")"
else
    IFS=$'\t' read -r IPAD_TYPE_ID IPAD_LABEL <<<"$(resolve_device_type "iPad" "iPad Pro 13-inch (M5)" "iPad Pro 11-inch (M5)" "iPad Air 13-inch (M4)")"
    IPAD_EPHEMERAL=1
fi

IPHONE_DIR="${SCREENSHOT_ROOT}/$(slugify "$IPHONE_LABEL")"
IPAD_DIR="${SCREENSHOT_ROOT}/$(slugify "$IPAD_LABEL")"

rm -rf "$IPHONE_DIR" "$IPAD_DIR"
mkdir -p "$IPHONE_DIR" "$IPAD_DIR"

if [[ "$IPHONE_EPHEMERAL" -eq 1 ]]; then
    IPHONE_UDID="$(create_ephemeral_simulator "iPhone" "$IPHONE_TYPE_ID" "$IOS_RUNTIME_ID")"
fi

echo "==> [1/4] Running AntiMarkiOSTests (unit & artifact E2E tests) on '${IPHONE_LABEL}' (${IPHONE_UDID})..."
xcrun simctl boot "$IPHONE_UDID" 2>/dev/null || true
xcrun simctl bootstatus "$IPHONE_UDID" -b >/dev/null
if command -v xcbeautify >/dev/null 2>&1; then
    xcodebuild test \
        -project AntiMark.xcodeproj \
        -scheme AntiMarkiOS \
        -destination "platform=iOS Simulator,id=${IPHONE_UDID}" \
        -derivedDataPath "$DERIVED_DATA" \
        | xcbeautify --quiet --is-ci
else
    xcodebuild test \
        -project AntiMark.xcodeproj \
        -scheme AntiMarkiOS \
        -destination "platform=iOS Simulator,id=${IPHONE_UDID}" \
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
    local device_label="$2"
    local device_udid="$3"
    local screenshot_dir="$4"

    echo "==> ${step_label} Running AntiMarkiOSUITests (DE + EN + Incoming Share) on '${device_label}' (${device_udid})..."
    xcrun simctl boot "$device_udid" 2>/dev/null || true
    xcrun simctl bootstatus "$device_udid" -b >/dev/null

    local ui_tests=(
        "AntiMarkiOSUITests/AntiMarkiOSUITests/testGermanCoreFlowsUndoPreviewShareRenameAndPersistence"
        "AntiMarkiOSUITests/AntiMarkiOSUITests/testEnglishLocaleCoreFlows"
        "AntiMarkiOSUITests/AntiMarkiOSUITests/testIncomingShareURLHandoffAndPathTraversalRejection"
    )
    for test_id in "${ui_tests[@]}"; do
        # Terminate app and clear only incoming Share handoff staging inside the App Group container.
        # Each run uses a pristine ephemeral simulator (0 leftover Documents/Recents, 0 FileProvider desync).
        xcrun simctl terminate "$device_udid" de.antimark.ios 2>/dev/null || true
        local app_group_dir=""
        app_group_dir="$(xcrun simctl get_app_container "$device_udid" de.antimark.ios groups 2>/dev/null | awk '$1 == "group.de.antimark.shared" { print $2; exit }' || true)"
        if [[ -n "$app_group_dir" && -d "${app_group_dir}/AntiMarkShareHandoff" ]]; then
            find "${app_group_dir}/AntiMarkShareHandoff" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true
        fi

        if command -v xcbeautify >/dev/null 2>&1; then
            TEST_RUNNER_ANTIMARK_SCREENSHOT_DIR="$screenshot_dir" \
            TEST_RUNNER_ANTIMARK_APP_GROUP_DIR="$app_group_dir" \
            xcodebuild test-without-building \
                -project AntiMark.xcodeproj \
                -scheme AntiMarkiOSUI \
                -destination "platform=iOS Simulator,id=${device_udid}" \
                -derivedDataPath "$DERIVED_DATA" \
                -only-testing:"$test_id" \
                | xcbeautify --quiet --is-ci
        else
            TEST_RUNNER_ANTIMARK_SCREENSHOT_DIR="$screenshot_dir" \
            TEST_RUNNER_ANTIMARK_APP_GROUP_DIR="$app_group_dir" \
            xcodebuild test-without-building \
                -project AntiMark.xcodeproj \
                -scheme AntiMarkiOSUI \
                -destination "platform=iOS Simulator,id=${device_udid}" \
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

run_device_suite "[3/4]" "$IPHONE_LABEL" "$IPHONE_UDID" "$IPHONE_DIR"

# Tear down ephemeral iPhone BEFORE booting iPad so only one Simulator runtime consumes RAM/CPU at a time.
if [[ "$IPHONE_EPHEMERAL" -eq 1 ]]; then
    destroy_ephemeral_simulator "$IPHONE_UDID"
fi

if [[ "$IPAD_EPHEMERAL" -eq 1 ]]; then
    IPAD_UDID="$(create_ephemeral_simulator "iPad" "$IPAD_TYPE_ID" "$IOS_RUNTIME_ID")"
fi

run_device_suite "[4/4]" "$IPAD_LABEL" "$IPAD_UDID" "$IPAD_DIR"

if [[ "$IPAD_EPHEMERAL" -eq 1 ]]; then
    destroy_ephemeral_simulator "$IPAD_UDID"
fi

ELAPSED_MIN=$((SECONDS / 60))
ELAPSED_SEC=$((SECONDS % 60))
echo ""
echo "==> All AntiMarkiOS Unit/E2E & XCUITests (DE + EN) passed in ${ELAPSED_MIN}m${ELAPSED_SEC}s!"
echo "    iPhone (${IPHONE_LABEL}) screenshots: ${IPHONE_DIR}"
echo "    iPad   (${IPAD_LABEL}) screenshots:   ${IPAD_DIR}"
