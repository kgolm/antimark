# Portability Architecture Guide (Cross-OS Preparation)

This document defines the strict boundary between **OS-independent core formats & rules** in AntiMark and **macOS-specific platform adapters**, preparing future ports to Windows, Linux, or cross-platform toolkits without diluting AntiMark's file-format guarantees.

---

## 1. OS-Independent Core Layer (`CoreMarkdown` & Pure `DocumentIO`)

All rules below operate purely on UTF-8 strings, standard file paths, and XML/ZIP byte streams. They have **zero dependency on AppKit, SwiftUI, WebKit, or macOS APIs** and can be ported 1:1 to Swift on Linux/Windows, Rust, TypeScript, or Python:

| Domain | Specification / Invariant | Reference Module |
| :--- | :--- | :--- |
| **Lossless UTF-8 Markdown** | Never silently reformat source bytes on open/save. Preserve Apple Notes double trailing spaces (`  \n`), `*` vs. `-` list markers, `#Tags`, H1–H6, and LF line endings. | `CoreMarkdown`, `DocumentStore` |
| **Attachments Bundle Layout** | Sibling `Attachments/` folder next to `<Note>.md`. Pasted images use `Attachments/<UPPERCASE-UUID>.png`. Apple Notes PDF image syntax (`![PDF](Attachments/*.pdf)`) renders as a clickable PDF card (and rewrites to `[PDF](...)` on Pandoc export). Relative path resolution must normalize Unicode NFC/NFD and percent-encoding. | `AssetResolver`, `AttachmentStorage` |
| **YAML Frontmatter (`--- ... ---`)** | Valid only starting on line 1 (`---` closed by `---` or `...`). Neutralized via equal-count blank lines before Markdown AST parsing so 1-based line anchors (`data-line`) never drift. Non-destructive linter flags unclosed fences, tab indentation, missing `:`, unbalanced quotes, and duplicate top-level keys. Omitted on Rich-Text copy, preserved on Pandoc export. | `YAMLFrontmatterParser` |
| **Semantic XML Prompt Tags** | Paired prompt blocks outside fenced code blocks (`<context>`, `<instructions>`, `<constraints>`, `<example>`, `<output_format>`, `<role>`, `<task>`, and valid custom identifiers) render as visual containers while **still formatting inner Markdown**. Strict HTML security denylist blocks `<script>`, `<iframe>`, `<style>`, standard HTML tags, and event handlers. | `XMLPromptBlockSupport`, `MarkdownHTMLRenderer` |
| **Agent Context Bundles (`<documents>`)** | Well-formed XML 1.0: `<documents><document path="rel/path.md"><![CDATA[...]]></document></documents>`. Relative POSIX `/` paths (never leaking user home directories), `.git`/hidden/binary exclusions, deterministic `]]>` → `]]]]><![CDATA[>` splitting, and transparent token estimate (`ceil(chars / 4)`). | `AgentContextBundle` |
| **Search & Replace (Regex)** | Deterministic UTF-16/Unicode search & replace supporting ICU regular expressions, `$1`/`$2` capture groups, wrap-around navigation, and safe handling of invalid or zero-length patterns. | `MarkdownSearchEngine` |
| **Text-to-Markdown Recovery** | Idempotent (`clean(clean(x)) == clean(x)`) recovery of Unicode bullets (`•`, `–`, `—`), 2+ consecutive `-item` lines, Unicode checkboxes (`☐`, `☑`), parenthesized lists (`1)`), broken hard wraps, `>= 3` blank-line cascades, and safe Pandoc backslash-escapes (`\'`, `\"`, mid-line `\-`, intraword `\_`, `C\#`, `2026\.`). Strictly protects YAML, fenced code, inline code, link URLs, XML tag lines, tables, headings, line-start syntax guards, paired `*` math (`2 \* 3 \* 4`), and Apple Notes `  \n`. | `TextToMarkdownCleaner` |
| **Agentic Snippets & Offline Help** | Idempotent YAML frontmatter quick-insert, structured prompt/test-matrix templates, and 100 % offline Markdown-based bilingual Help catalog (`en`/`de`) with zero remote assets. | `AgenticSnippetTemplates`, `HelpContentCatalog` |
| **Section & XML Folding Model** | Pure 1-based fold region analysis for ATX headings (`#`–`######`, bounded by enclosing XML blocks) and multi-line paired semantic XML prompt tags outside YAML/fenced code, plus line-diff remapping and auto-reveal helpers. Pure view state (never mutates file bytes or exports). | `MarkdownFoldAnalyzer` |
| **Share Normalization & Routing** | Lossless incoming Markdown/Plain-Text preservation, HTML/Web-URL-to-Markdown normalization, deterministic file-extension routing (`.md`/`.mdc`/`.prompt`/`.txt` vs. `.pdf` vs. office/HTML/RTF vs. unsupported binaries), and path-traversal-hardened JSON handoff envelopes. | `SharePayloadNormalizer`, `ShareHandoff` |
| **DOCX Font Normalization** | Optional OOXML post-processing replacing missing Windows default fonts (`Aptos`, `Calibri`, `Consolas`, `Cambria`) with platform-native sans/mono/serif fonts when no custom `--reference-doc` is supplied. | `DocxMacOSFontNormalizer` |

---

## 2. macOS-Specific Adapter Layer (Replaceable on Other OSes)

Every macOS-only dependency is isolated in `AntiMarkApp` or dedicated `DocumentIO` platform adapters:

| Capability | Current macOS Implementation | Windows Equivalent (WinUI 3 / C# / Rust) | Linux Equivalent (GTK4 / Qt / Tauri) |
| :--- | :--- | :--- | :--- |
| **Source Editor & Atomic Undo** | `NSTextView` (`AntiMarkTextView`), `NSTextStorage`, `breakUndoCoalescing()` | `RichEditBox` / Scintilla / Monaco with grouped undo transactions | `GtkSourceView` / `QPlainTextEdit` with `beginMacro()` undo |
| **Offline Live Preview** | `WKWebView` + `WKURLSchemeHandler` (`antimark-asset://`) | `WebView2` + `WebResourceRequested` virtual host mapping | `WebKitGTK` + custom URI scheme (`webkit_web_context_register_uri_scheme`) |
| **Native PDF Export** | `WKWebView.createPDF` with forced-light print CSS | `WebView2.PrintToPdfAsync` | `WebKitGTK` `WebKitPrintOperation` / headless Chromium print |
| **PDF Raw-Text Import** | `PDFKit` (`PDFDocument`) | `Windows.Data.Pdf` / `pdfium` / `pdftotext` | `Poppler` (`libpoppler` / `pdftotext`) |
| **DOCX / HTML / RTF Bridge** | `PandocExportAdapter` / `PandocImportAdapter` (CLI subprocess) | **Directly portable** (`pandoc.exe` via `Process`) | **Directly portable** (`pandoc` via `Process`) |
| **Apple Pages Bridge (`.pages`)** | `osascript` → Apple Pages (`PagesExportAdapter` / `PagesImportAdapter`) | *macOS-only* (omit or read-only warning on Windows/Linux) | *macOS-only* (omit or read-only warning on Windows/Linux) |
| **Clipboard Interop** | `NSPasteboard` (Plain, HTML, RTF, PNG image capture) | Win32 Clipboard (`CF_UNICODETEXT`, `HTML Format`, `CF_DIB`/`PNG`) | Wayland/X11 Clipboard (`text/plain`, `text/html`, `image/png`) |
| **System Share Integration** | `AntiMarkShareExtension.appex` (`com.apple.share-services`, `antimark://share` handoff) + `NSSharingServicePicker` | Windows Share Target / `DataTransferManager` | XDG Desktop Portals (`OpenURI` / D-Bus / `.desktop` MIME handlers) |
| **Menu & File Dialogs** | SwiftUI `DocumentGroup`, `FileMenuOrganizer`, `NSOpenPanel`/`NSSavePanel` | WinUI `MenuBar`, `FileOpenPicker`/`FileSavePicker` | XDG Desktop Portals (`GtkFileDialog`) |
| **Preferences & Localization** | `UserDefaults` (`ExportPreferencesStore`), `.lproj/Localizable.strings` | JSON config in `%APPDATA%` / `Resources.resw` | XDG config (`~/.config/antimark/`) / `gettext` (`.po`) or JSON catalogs |

---

## 3. Recommended Porting Sequence

1. **Reuse or port the Core Specification first:** Port the 8 core components in Section 1 together with the Golden Master fixtures (`Fixtures/GoldenMaster/`) and the unit/negative-assertion test suite (`CoreMarkdownTests` + pure `DocumentIOTests`).
2. **Keep `pandoc` as the portable Office bridge:** `PandocExportAdapter` and `PandocImportAdapter` only depend on `Foundation.Process` + `pandoc` CLI — they carry over to Windows and Linux with minimal executable-discovery adjustments.
3. **Swap the UI shell & preview host:** Implement the Two-Pane split view, line-based `data-line` scroll sync JS (the JS in `MarkdownHTMLRenderer` is 100 % standard browser JS and works verbatim in WebView2 and WebKitGTK!), and local scheme handler for `Attachments/`.
4. **Preserve Brand Recognition:** Reuse the vector reference assets under [docs/design/BRAND_ASSETS_GUIDE.md](design/BRAND_ASSETS_GUIDE.md) so every platform build shares the Wublitz-Linie and Agenten-Dot visual identity.
