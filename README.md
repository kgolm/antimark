# AntiMark

Native macOS Markdown editor (Swift / SwiftUI, macOS 26.0+) optimized for lossless round-trip compatibility with **Apple Notes** exports/imports and AI agent control files (`GEMINI.md`, `AGENTS.md`, `SPEC.md`).

## Architecture

AntiMark is structured into three strictly separated modules:

1. **`CoreMarkdown`** (`Packages/AntiMarkKit/Sources/CoreMarkdown`): Markdown AST parsing (via `swift-markdown`), HTML/CSS live preview rendering, pure text editing transformations, and the Apple Notes compatibility layer.
2. **`DocumentIO`** (`Packages/AntiMarkKit/Sources/DocumentIO`): Lossless UTF-8 file I/O, Unicode NFC/NFD-safe relative `Attachments/` resolution, and extensible import/export adapter interfaces (prepared for future Pandoc integration).
3. **`AntiMarkApp`** (`Sources/AntiMarkApp`): Native macOS `DocumentGroup` Two-Pane UI (`NSTextView` source editor + offline `WKWebView` live preview), Apple Notes hotkeys, and `NSPasteboard` bridging.

## Build & Test

The Xcode project is generated declaratively from [project.yml](project.yml):

```bash
xcodegen generate
xcodebuild build -project AntiMark.xcodeproj -scheme AntiMark | xcbeautify
xcodebuild test -project AntiMark.xcodeproj -scheme AntiMark | xcbeautify
```

Standalone SwiftPM unit tests for `CoreMarkdown` and `DocumentIO`:

```bash
swift test --package-path Packages/AntiMarkKit
```
