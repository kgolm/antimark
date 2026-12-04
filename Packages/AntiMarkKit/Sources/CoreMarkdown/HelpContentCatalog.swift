import Foundation

/// A single offline documentation chapter displayed in AntiMark's In-App Help window.
public struct HelpTopic: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let systemImage: String
    public let markdown: String

    public init(id: String, title: String, systemImage: String, markdown: String) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.markdown = markdown
    }
}

/// Built-in, 100% offline English user documentation rendered through AntiMark's own Markdown engine.
public enum HelpContentCatalog {
    public static let topics: [HelpTopic] = [
        overviewAndAppleNotes,
        importExportAndPortability,
        searchReplaceAndCleanup,
        agenticFormatsAndBundles,
        keyboardShortcuts
    ]

    public static let overviewAndAppleNotes = HelpTopic(
        id: "overview-apple-notes",
        title: "Apple Notes & Bundles",
        systemImage: "note.text",
        markdown: """
        # Apple Notes & Markdown Bundles

        AntiMark is a native macOS Markdown editor engineered for **lossless round-trips** with **Apple Notes** and AI agent configuration files (`.md`, `.mdc`, `.prompt`).

        ## Preserving Your Exact Bytes
        - AntiMark never silently reformats your files on open or save.
        - Trailing double spaces (`  `) used by Apple Notes for line breaks, `#Tags`, `*` vs. `-` list markers, H1–H6 headings, and YAML frontmatter remain byte-identical.

        ## Working with `Attachments/` Folders
        When exporting a note as Markdown from Apple Notes, attachments are stored in a sibling `Attachments/` directory:
        - **Inline Images** (`.png`, `.jpg`, `.webp`, `.svg`) render directly in the live preview via AntiMark's offline `WKURLSchemeHandler`.
        - **PDFs, Audio & Office Files** (`![PDF](Attachments/...)`, `.m4a`, `.pages`, `.docx`) render as interactive attachment cards that open in their default macOS application when clicked.
        - **Pasting Images (`⌘V` or `⇧⌥⌘V`):** Once a document is saved on disk, pasted clipboard images are automatically written to `Attachments/<UUID>.png` and linked relatively.
        - **Save As… (`⇧⌘S`):** Offers a **Copy Attachments folder** option whenever you save into a new folder.

        > **macOS 26+ Apple Notes Limitation:** Apple Notes' own *File → Import Markdown* currently ignores local attachment folders system-wide. For rich content transfer into Apple Notes, use **Copy as Markdown (`⇧⌥⌘C`)** or **Copy as Rich Text (`⌥⌘C`)**.
        """
    )

    public static let importExportAndPortability = HelpTopic(
        id: "import-export",
        title: "Import, Export & PDF Sandbox",
        systemImage: "arrow.up.arrow.down.square",
        markdown: """
        # Import, Export & Format Portability

        AntiMark decouples external format bridges cleanly from the core Markdown editor.

        ## Export Formats (*File → Export*)

        | Format | Embedded Images | Local `Attachments/` Links | Portable Across Folders? | Notes |
        | :--- | :--- | :--- | :--- | :--- |
        | **HTML (Self-Contained)** | Yes (Base64) | Relative (`Attachments/...`) | **Yes** | Best choice for portable sharing with clickable local files. |
        | **PDF (`⇧⌘E`)** | Yes (1:1 Preview) | `file://` URLs at export path | No (path-bound) | Native offline `WKWebView` light-mode print rendering. |
        | **Word (`.docx`)** | Yes (`word/media/`) | `file://` URLs at export path | No (path-bound) | Supports custom `--reference-doc` templates & native macOS fonts. |
        | **Apple Pages (`.pages`)** | Yes (`Data/`) | Stripped by Pages on DOCX import | No | Uses Pandoc + Apple Pages (`com.apple.Pages` / `com.apple.iWork.Pages`). |
        | **Rich Text (`.rtf`)** | No | `file://` URLs at export path | No (path-bound) | Lightweight text interchange via Pandoc. |

        ## Important: Apple Preview.app Sandbox & PDF Links
        When you export a PDF containing local `Attachments/` links, AntiMark writes standard-compliant `file://` annotations. However, **macOS Preview.app (`Vorschau.app`) blocks local `file://` links** due to its strict App Sandbox (*permission error*).
        - Standard web links (`https://...`) work normally in Preview.app.
        - To open local file links directly from an exported document, either export as **HTML (Self-Contained)** or open the PDF in **Skim** or **Adobe Acrobat Reader**.

        ## Importing Documents (*File → Import…* `⇧⌘I`)
        - **DOCX, Apple Pages (`.pages`), HTML & RTF:** Converted to GitHub Flavored Markdown via `pandoc` (`--extract-media`). Embedded images are normalized into a sibling `Attachments/` folder and raw HTML `<img>` tags are rewritten to clean Markdown syntax.
        - **PDF:** Extracted page-by-page as plain text via native `PDFKit` with `---` page dividers. Follow up with **Clean Up Text to Markdown (`⌃⇧⌘M`)** to recover lists and paragraphs.
        - **External Tools:** Install Pandoc via Homebrew (`brew install pandoc`). Importing or exporting `.pages` requires Apple Pages and one-time macOS Automation permission under *System Settings → Privacy & Security → Automation*.
        - **Remembered Export Preferences:** AntiMark remembers your **Copy Attachments folder** choice and **Reference DOCX** (`--reference-doc`) independently per export format. If a saved template file is moved or deleted later, AntiMark automatically falls back to Pandoc's default styling and shows a subtle notice in the export dialog.
        """
    )

    public static let searchReplaceAndCleanup = HelpTopic(
        id: "search-cleanup",
        title: "Search, Regex & Cleanup",
        systemImage: "magnifyingglass",
        markdown: """
        # Search, Replace & Text-to-Markdown Recovery

        ## Find & Replace (`⌘F` / `⌥⌘F`)
        Press **`⌘F`** to open the inline search bar or **`⌥⌘F`** to open Search & Replace:
        - **Navigation:** Press `Return` / **`⌘G`** for Next Match, **`⇧⌘G`** for Previous Match, or **`Esc`** to close and return focus to the editor.
        - **Regular Expressions (`.*`):** Powered by `NSRegularExpression` (ICU syntax). Use capture groups such as `$1`, `$2` in the replacement field (for example, search `\\[TODO: ([^\\]]+)\\]` and replace with `- [ ] $1`). Invalid patterns highlight the search field without interrupting your typing.
        - **Case Sensitivity (`Aa`):** Toggle exact case matching at any time.
        - **Atomic Undo (`⌘Z`):** Both **Replace** and **Replace All** register as clean undo steps, so a single `⌘Z` restores your document after *Replace All*.

        ### Common Markdown Regex Recipes (enable `.*`)

        | Transformation | Find (Regex) | Replace |
        | :--- | :--- | :--- |
        | **Demote headings (H1–H5 → H2–H6)** | `^(#{1,5})\\s+(.+)$` | `$1# $2` |
        | **Promote headings (H2–H6 → H1–H5)** | `^##(#*)\\s+(.+)$` | `#$1 $2` |
        | **Numbered list → Bullet list** | `^(\\s*)\\d+\\.\\s+(.+)$` | `$1- $2` |
        | **Bullet list → Numbered list** | `^[-*]\\s+(?!\\[[ xX]\\])(.+)$` | `1. $1` |
        | **Bullet list → Checklist** | `^(\\s*)[-*]\\s+(?!\\[[ xX]\\])(.+)$` | `$1- [ ] $2` |
        | **Check all open checkboxes** | `^(\\s*[-*])\\s+\\[ \\]\\s+` | `$1 [x] ` |
        | **Uncheck all completed checkboxes** | `^(\\s*[-*])\\s+\\[[xX]\\]\\s+` | `$1 [ ] ` |
        | **Italic → Bold** | `(?<!\\*)\\*(?!\\*)([^*\\n]+)\\*(?!\\*)` | `**$1**` |
        | **Bold → Italic** | `\\*\\*([^*\\n]+)\\*\\*` | `*$1*` |
        | **Bold → Inline Code** | `\\*\\*([^*\\n]+)\\*\\*` | `` `$1` `` |

        > **Tip:** Markdown automatically numbers consecutive `1.` items as `1, 2, 3…` when rendered or exported.

        ## Clean Up Text to Markdown (`⌃⇧⌘M`)
        Re-importing documents from PDF, Word, Apple Pages, or plain-text clipboards often leaves flattened bullets and mid-sentence hard line wraps. Choose *Format → Clean Up Text to Markdown* (**`⌃⇧⌘M`**):
        - **Scope:** Cleans only the **selected text** when a selection is active, or the **entire document** when nothing is selected (fully undoable via `⌘Z` and idempotent).
        - **Recovered Elements:**
          - Unicode bullets (`• `, `◦ `, `▪ `, `– `, `— `) → `- `
          - Consecutive tight hyphen lists (`-item1` / `-item2`, 2+ lines) → `- item1` / `- item2` (leaving isolated flags like `-v` or `-42` untouched)
          - Unicode checkboxes (`☐ `, `☑ `) → `- [ ] ` / `- [x] `
          - Parenthesized numbering (`1) `, `(1) `) → `1. `
          - Missing blank lines around lists, broken mid-paragraph hard wraps, and 3+ blank-line cascades collapsed to a single blank line
          - Safe smoothing of unnecessary Pandoc DOCX/Pages backslash-escapes (`\\'`, `\\"`, mid-line `\\-`, intraword `\\_`, `C\\#`, `2026\\.`) without altering line-start syntax triggers or paired `*` expressions
        - **Protected Zones (Never Altered):** YAML frontmatter (`--- ... ---`), fenced code blocks, inline code spans, link URLs, semantic XML tag lines, headings, tables, blockquotes, image/attachment links, and intentional Apple Notes line breaks (`  ` two trailing spaces).
        """
    )

    public static let agenticFormatsAndBundles = HelpTopic(
        id: "agentic-formats",
        title: "Agentic Formats & XML",
        systemImage: "cpu",
        markdown: """
        # AI Agent Control Formats

        AntiMark natively supports `.md`, `.mdc`, and `.prompt` files used to steer AI coding assistants and LLM workflows. All agent-focused commands live in the dedicated **`Agent`** menu.

        ## YAML Frontmatter (`--- ... ---`) & Quick-Insert (`⌃⌥⌘Y`)
        - Leading YAML metadata blocks on line 1 are highlighted in the editor and rendered as a compact **YAML Frontmatter** summary card in the live preview and PDF export (omitted when copying Rich Text for Apple Notes, and passed untouched to Pandoc).
        - **Quick-Insert (`⌃⌥⌘Y`):** Choose *Agent → Insert YAML Frontmatter* to prepend a valid `--- ... ---` block pre-populated with the document name (idempotent — never duplicates existing frontmatter).
        - **Non-Destructive Linter:** If frontmatter is unclosed, uses tab indentation, has unbalanced quotes, or contains duplicate keys, a subtle warning badge appears in the status bar. Click it to inspect line-numbered hints and jump directly to the affected line.

        ## Prompt Templates & Semantic XML Prompt Tags (`⌃⌘X`)
        - **Prompt Snippets (*Agent → Insert Template*):** Insert ready-to-use structures at the cursor — **Structured Agent Prompt** (`<role>`, `<context>`, `<task>`, `<constraints>`, `<output_format>`), **Pre-Code Test Matrix** (GFM verification table), or **Agent Skill / Rule Skeleton**.
        - **Live Preview Rendering:** Paired XML prompt blocks outside code fences render as visual callout containers while **still formatting inner Markdown** (lists, checklists, tables, code blocks, and scroll sync). Executable HTML tags (`<script>`, `<iframe>`, `<style>`, inline event handlers) remain strictly blocked/escaped.
        - **Wrap in XML Tag:** Select text (or place the cursor on a line) and use *Agent → Wrap in XML Tag* (5 presets, or **`⌃⌘X`** for a custom tag name).

        ## Agent Context Bundles (`<documents>`) & Token Estimation
        Package one or multiple project files into structured XML context for AI agents:
        - **Copy Current Document (`⌃⌥⌘C`):** *Agent → Copy as Agent XML Context* immediately copies `<documents><document path="File.md">...</document></documents>` to the clipboard and displays the character count and rough token estimate (`~chars / 4`) in the status bar.
        - **Export Multi-File Bundle with Preview:** *Agent → Export Agent Context Bundle (.xml)…* (also under *File → Export*) lets you select multiple files and/or folders, automatically computes relative paths (never leaking `/Users/...` home paths), skips hidden directories (`.git`) and binary assets, and opens a **Bundle Preview** showing included files, skipped items, total characters, and estimated tokens before saving as `.xml` or copying to the clipboard.
        """
    )

    public static let keyboardShortcuts = HelpTopic(
        id: "keyboard-shortcuts",
        title: "Keyboard Shortcuts",
        systemImage: "keyboard",
        markdown: """
        # Keyboard Shortcuts Reference

        ## Formatting & Structure (Apple Notes Layout)

        | Action | Shortcut |
        | :--- | :--- |
        | **Title (H1) / Heading (H2) / Subheading (H3)** | `⇧⌘T` / `⇧⌘H` / `⇧⌘J` |
        | **Body (Strip Block Prefix)** | `⇧⌘B` |
        | **Bold / Italic / Strikethrough** | `⌘B` / `⌘I` / `⇧⌘X` |
        | **Monospace / Fenced Code Block** | `⇧⌘M` |
        | **Checklist / Toggle Checklist Complete** | `⇧⌘L` / `⇧⌘U` |
        | **Bulleted List / Numbered List** | `⌥⌘7` / `⌥⌘8` |
        | **Blockquote / Add Link** | `⌘'` / `⌘K` |
        | **Insert YAML Frontmatter** | `⌃⌥⌘Y` |
        | **Wrap in Custom XML Tag…** | `⌃⌘X` |
        | **Clean Up Text to Markdown** | `⌃⇧⌘M` |

        ## Search, Clipboard, View & File

        | Action | Shortcut |
        | :--- | :--- |
        | **Find… / Find and Replace…** | `⌘F` / `⌥⌘F` |
        | **Find Next / Find Previous** | `⌘G` / `⇧⌘G` |
        | **Copy as Markdown / Paste as Markdown** | `⇧⌥⌘C` / `⇧⌥⌘V` |
        | **Copy as Rich Text (HTML/RTF)** | `⌥⌘C` |
        | **Copy as Agent XML Context** | `⌃⌥⌘C` |
        | **Editor Only / Split View / Preview Only** | `⌃⌘1` / `⌃⌘2` / `⌃⌘3` |
        | **Toggle Preview Pane** | `⌃⌘P` |
        | **Save As… / Import… / Export PDF…** | `⇧⌘S` / `⇧⌘I` / `⇧⌘E` |
        | **AntiMark Help** | `⌘?` |
        """
    )
}
