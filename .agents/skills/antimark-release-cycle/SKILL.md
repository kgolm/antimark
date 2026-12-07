---
name: antimark-release-cycle
description: >-
  Step-by-step build, verification, release packaging, /Applications installation,
  and git tagging runbook for the AntiMark macOS application. Use when preparing
  a release build, installing to /Applications/AntiMark.app, or finalizing a
  milestone sign-off in AntiMark.
---

# AntiMark Release & Deployment Runbook

1. **Project Generation (only when files were added/removed in `Sources/`):**
   - Run `xcodegen generate` (works inside sandbox).
2. **Version Bump:**
   - Update `CFBundleShortVersionString` and increment `CFBundleVersion` in `Sources/AntiMarkApp/Info.plist`, and update `testAboutBoxMetadataCopyrightAndEnglishTaglineV15A1` in `Sources/AntiMarkTests/AntiMarkTests.swift`.
3. **Full Verification Gate:**
   - Run `./scripts/verify.sh` (requires unsandboxed execution for SwiftPM ModuleCache / Xcode / Pages / XCUITest; ensure desktop focus is undisturbed during UI tests).
   - Confirm 0 own compiler warnings/errors and 100% green tests across `CoreMarkdownTests`, `DocumentIOTests`, `AntiMarkTests`, and dual-locale `AntiMarkUITests`.
4. **Commit & Merge:**
   - Commit on feature branch (`feat/...`) through `.githooks/pre-commit` (never `--no-verify`).
   - Merge `--no-ff` into `main`.
5. **Release Build & Install to `/Applications/AntiMark.app`:**
   - `xcodebuild build -project AntiMark.xcodeproj -scheme AntiMark -configuration Release -destination platform=macOS,arch=arm64 -derivedDataPath build -quiet`
   - `codesign --verify --deep --strict build/Build/Products/Release/AntiMark.app`
   - `rm -rf /Applications/AntiMark.app` && `ditto build/Build/Products/Release/AntiMark.app /Applications/AntiMark.app`
   - Verify signature (`codesign --verify --deep --strict /Applications/AntiMark.app`), version/build via `plutil`, and presence of `de.lproj/` + `en.lproj/`.
6. **Formal Sign-Off & Tagging:**
   - Only after explicit manual sign-off: update `STATUS.md`, commit through `.githooks/pre-commit`, and create annotated tag `git tag -a vX.Y.Z -m "..."` on `main`.
