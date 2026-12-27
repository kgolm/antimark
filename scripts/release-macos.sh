#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

VERSION_OVERRIDE=""
DO_UPLOAD=0
SKIP_NOTARIZE=0

usage() {
    cat <<'EOF'
Usage: ./scripts/release-macos.sh [options]

Builds, signs (Developer ID + Hardened Runtime + Timestamp, inside-out with
--preserve-metadata=entitlements), notarizes, staples, verifies via spctl,
and packages AntiMark-<VERSION>.zip.

Options:
  --version <X.Y.Z>  Override release version (defaults to CFBundleShortVersionString in Info.plist)
  --upload           Upload AntiMark-<VERSION>.zip to GitHub Release v<VERSION> via `gh release upload`
  --skip-notarize    Skip notarytool submit, stapler, and spctl (local signing/packaging check only)
  -h, --help         Show this help text

Environment overrides (no secrets stored in repo):
  DEVELOPMENT_TEAM    Apple Developer Team ID (default: Q5T8G47UPB)
  CODE_SIGN_IDENTITY  Signing identity or prefix (default: Developer ID Application)
  NOTARY_PROFILE      Keychain profile name for xcrun notarytool (default: antimark-notary)
  ARCH                Target architecture (default: host uname -m)
  DERIVED_DATA        DerivedData output path (default: build/signed-release)
  OUTPUT_DIR          Output directory for AntiMark-<VERSION>.zip (default: build/release)
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version)
            [[ $# -ge 2 ]] || { echo "ERROR: --version requires a value" >&2; exit 1; }
            VERSION_OVERRIDE="$2"
            shift 2
            ;;
        --upload)
            DO_UPLOAD=1
            shift
            ;;
        --skip-notarize)
            SKIP_NOTARIZE=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "ERROR: Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

DEVELOPMENT_TEAM="${DEVELOPMENT_TEAM:-Q5T8G47UPB}"
CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY:-Developer ID Application}"
NOTARY_PROFILE="${NOTARY_PROFILE:-antimark-notary}"
ARCH="${ARCH:-$(uname -m)}"
DERIVED_DATA="${DERIVED_DATA:-$REPO_ROOT/build/signed-release}"
OUTPUT_DIR="${OUTPUT_DIR:-$REPO_ROOT/build/release}"

require_cmd() {
    command -v "$1" >/dev/null 2>&1 || {
        echo "ERROR: Required command '$1' not found in PATH." >&2
        exit 1
    }
}

for cmd in xcodebuild codesign ditto plutil xcrun spctl security shasum; do
    require_cmd "$cmd"
done
if [[ "$DO_UPLOAD" -eq 1 ]]; then
    require_cmd gh
    require_cmd git
    if [[ "$SKIP_NOTARIZE" -eq 1 ]]; then
        echo "ERROR: Refusing to --upload an unnotarized build (--skip-notarize was set)." >&2
        exit 1
    fi
    if [[ -n "$(git status --porcelain)" ]]; then
        echo "ERROR: Refusing to --upload from a dirty git working tree. Commit or stash changes first." >&2
        exit 1
    fi
    echo "==> [Pre-Flight] Running ./scripts/verify.sh before --upload..."
    "$REPO_ROOT/scripts/verify.sh"
fi

PLIST_VERSION="$(plutil -extract CFBundleShortVersionString raw "$REPO_ROOT/Sources/AntiMarkApp/Info.plist")"
APPEX_PLIST_VERSION="$(plutil -extract CFBundleShortVersionString raw "$REPO_ROOT/Sources/AntiMarkShareExtension/Info.plist")"
if [[ "$PLIST_VERSION" != "$APPEX_PLIST_VERSION" ]]; then
    echo "ERROR: Version mismatch between AntiMark ($PLIST_VERSION) and AntiMarkShareExtension ($APPEX_PLIST_VERSION)." >&2
    exit 1
fi

PLIST_BUILD="$(plutil -extract CFBundleVersion raw "$REPO_ROOT/Sources/AntiMarkApp/Info.plist")"
APPEX_PLIST_BUILD="$(plutil -extract CFBundleVersion raw "$REPO_ROOT/Sources/AntiMarkShareExtension/Info.plist")"
if [[ "$PLIST_BUILD" != "$APPEX_PLIST_BUILD" ]]; then
    echo "ERROR: Build number (CFBundleVersion) mismatch between AntiMark ($PLIST_BUILD) and AntiMarkShareExtension ($APPEX_PLIST_BUILD)." >&2
    exit 1
fi

VERSION="${VERSION_OVERRIDE:-$PLIST_VERSION}"
if [[ -n "$VERSION_OVERRIDE" && "$VERSION_OVERRIDE" != "$PLIST_VERSION" ]]; then
    echo "WARNING: --version ($VERSION_OVERRIDE) differs from Info.plist CFBundleShortVersionString ($PLIST_VERSION)." >&2
fi

resolve_signing_identity() {
    local requested="$1"
    local team="$2"
    if [[ "$requested" == "Developer ID Application" ]]; then
        local match
        match="$(security find-identity -v -p codesigning | grep -F "Developer ID Application:" | grep -F "($team)" | head -n 1 || true)"
        if [[ -z "$match" ]]; then
            echo "ERROR: No 'Developer ID Application' certificate found in keychain for team '$team'." >&2
            echo "Hint: Set DEVELOPMENT_TEAM / CODE_SIGN_IDENTITY or install your Developer ID Application certificate." >&2
            exit 1
        fi
        # Extract the quoted Common Name so codesign receives an unambiguous identity string.
        echo "$match" | sed -E 's/.*"([^"]+)".*/\1/'
    else
        echo "$requested"
    fi
}

RESOLVED_IDENTITY="$(resolve_signing_identity "$CODE_SIGN_IDENTITY" "$DEVELOPMENT_TEAM")"

echo "==> [1/7] Building AntiMark ${VERSION} (SignedRelease, arch=${ARCH}, team=${DEVELOPMENT_TEAM})..."
rm -rf "$DERIVED_DATA/Build/Products/SignedRelease/AntiMark.app"
xcodebuild build \
    -project "$REPO_ROOT/AntiMark.xcodeproj" \
    -scheme AntiMark \
    -configuration SignedRelease \
    -destination "platform=macOS,arch=${ARCH}" \
    -derivedDataPath "$DERIVED_DATA" \
    DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" \
    CODE_SIGN_IDENTITY="$RESOLVED_IDENTITY" \
    ENABLE_HARDENED_RUNTIME=YES \
    OTHER_CODE_SIGN_FLAGS="--timestamp" \
    -quiet

APP_PATH="$DERIVED_DATA/Build/Products/SignedRelease/AntiMark.app"
APPEX_PATH="$APP_PATH/Contents/PlugIns/AntiMarkShareExtension.appex"

if [[ ! -d "$APP_PATH" || ! -d "$APPEX_PATH" ]]; then
    echo "ERROR: Expected built bundles not found at $APP_PATH and $APPEX_PATH." >&2
    exit 1
fi

echo "==> [2/7] Signing inside-out (Frameworks -> Share Extension -> Host App, preserving entitlements)..."
if [[ -d "$APP_PATH/Contents/Frameworks" ]]; then
    while IFS= read -r -d '' nested; do
        codesign --force --sign "$RESOLVED_IDENTITY" --options runtime --timestamp "$nested"
    done < <(find "$APP_PATH/Contents/Frameworks" -maxdepth 2 \( -name "*.framework" -o -name "*.dylib" \) -print0)
fi

codesign --force \
    --sign "$RESOLVED_IDENTITY" \
    --options runtime \
    --timestamp \
    --preserve-metadata=entitlements \
    "$APPEX_PATH"

APPEX_ENTITLEMENTS="$(codesign -d --entitlements :- "$APPEX_PATH" 2>/dev/null || true)"
if ! echo "$APPEX_ENTITLEMENTS" | grep -q "com.apple.security.app-sandbox"; then
    echo "ERROR: Share Extension lost com.apple.security.app-sandbox entitlement after signing!" >&2
    exit 1
fi

codesign --force \
    --sign "$RESOLVED_IDENTITY" \
    --options runtime \
    --timestamp \
    --preserve-metadata=entitlements \
    "$APP_PATH"

APP_ENTITLEMENTS="$(codesign -d --entitlements :- "$APP_PATH" 2>/dev/null || true)"
if ! echo "$APP_ENTITLEMENTS" | grep -q "com.apple.security.automation.apple-events"; then
    echo "ERROR: Host app lost com.apple.security.automation.apple-events entitlement after signing!" >&2
    exit 1
fi

echo "==> [3/7] Verifying code signature, Hardened Runtime & timestamp..."
codesign --verify --deep --strict --verbose=2 "$APP_PATH"
for target in "$APPEX_PATH" "$APP_PATH"; do
    info="$(codesign -dvv "$target" 2>&1)"
    if ! echo "$info" | grep -q "flags=.*runtime"; then
        echo "ERROR: Hardened Runtime flag missing on $target" >&2
        exit 1
    fi
    if ! echo "$info" | grep -q "Timestamp="; then
        echo "ERROR: Secure timestamp missing on $target" >&2
        exit 1
    fi
done

mkdir -p "$OUTPUT_DIR"
WORK_TMP="$(mktemp -d -t antimark-release.XXXXXX)"
trap 'rm -rf "$WORK_TMP"' EXIT

FINAL_ZIP="$OUTPUT_DIR/AntiMark-${VERSION}.zip"

if [[ "$SKIP_NOTARIZE" -eq 0 ]]; then
    NOTARY_ZIP="$WORK_TMP/AntiMark-${VERSION}-notary.zip"

    echo "==> [4/7] Creating upload archive for Apple Notarization..."
    ditto -c -k --keepParent "$APP_PATH" "$NOTARY_ZIP"

    echo "==> [5/7] Submitting to Apple Notary Service (profile: ${NOTARY_PROFILE})..."
    NOTARY_JSON="$WORK_TMP/notary-result.json"
    NOTARY_EXIT=0
    xcrun notarytool submit "$NOTARY_ZIP" \
        --keychain-profile "$NOTARY_PROFILE" \
        --wait \
        --output-format json \
        >"$NOTARY_JSON" || NOTARY_EXIT=$?

    NOTARY_STATUS="$(plutil -extract status raw "$NOTARY_JSON" 2>/dev/null || echo "")"
    SUBMISSION_ID="$(plutil -extract id raw "$NOTARY_JSON" 2>/dev/null || echo "")"
    echo "    Notarization result: status='${NOTARY_STATUS:-unknown}', id='${SUBMISSION_ID:-unknown}'"

    if [[ "$NOTARY_EXIT" -ne 0 || "$NOTARY_STATUS" != "Accepted" ]]; then
        echo "ERROR: Apple Notarization did not succeed (exit=${NOTARY_EXIT}, status='${NOTARY_STATUS:-unknown}')." >&2
        cat "$NOTARY_JSON" >&2
        if [[ -n "$SUBMISSION_ID" ]]; then
            echo "==> Fetching notarization log for submission ${SUBMISSION_ID}..." >&2
            xcrun notarytool log "$SUBMISSION_ID" --keychain-profile "$NOTARY_PROFILE" >&2 || true
        fi
        exit 1
    fi

    echo "==> [6/7] Stapling & validating notarization ticket + Gatekeeper assessment..."
    xcrun stapler staple "$APP_PATH"
    xcrun stapler validate "$APP_PATH"
    spctl -a -vv --type execute "$APP_PATH"
else
    echo "==> [4-6/7] Skipping notarization, stapling & spctl (--skip-notarize)."
fi

echo "==> [7/7] Packaging final archive: ${FINAL_ZIP}..."
rm -f "$FINAL_ZIP"
ditto -c -k --keepParent "$APP_PATH" "$FINAL_ZIP"
shasum -a 256 "$FINAL_ZIP"

if [[ "$DO_UPLOAD" -eq 1 ]]; then
    if [[ "$SKIP_NOTARIZE" -eq 1 ]]; then
        echo "ERROR: Refusing to --upload an unnotarized build (--skip-notarize was set)." >&2
        exit 1
    fi
    TAG="v${VERSION}"
    echo "==> Uploading ${FINAL_ZIP} to GitHub Release ${TAG}..."
    gh release upload "$TAG" "$FINAL_ZIP" --clobber
fi

echo "==> Done: ${FINAL_ZIP}"
