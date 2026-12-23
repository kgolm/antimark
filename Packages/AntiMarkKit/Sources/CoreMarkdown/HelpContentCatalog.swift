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

/// Built-in, 100% offline bilingual (English & German) user documentation rendered through AntiMark's own Markdown engine.
public enum HelpContentCatalog {
    /// Default English topics (preserved for backwards-compatible direct access).
    public static var topics: [HelpTopic] {
        topics(for: .english)
    }

    /// Returns all Help chapters localized for `locale` (matching identical topic IDs across languages).
    public static func topics(for locale: AppLocale) -> [HelpTopic] {
        switch locale {
        case .english:
            return [
                overviewAndAppleNotes,
                bestPractices,
                importExportAndPortability,
                searchReplaceAndCleanup,
                agenticFormatsAndBundles,
                keyboardShortcuts
            ]
        case .german:
            return [
                overviewAndAppleNotesDE,
                bestPracticesDE,
                importExportAndPortabilityDE,
                searchReplaceAndCleanupDE,
                agenticFormatsAndBundlesDE,
                keyboardShortcutsDE
            ]
        }
    }

    // MARK: - English Topics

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

        ## Folding Sections & XML Prompt Blocks
        Keep long notes and AI prompt specifications readable with Apple-Notes-inspired section folding:
        - **Headings (`#`–`######`) & Paired XML Blocks (`<tag>...</tag>`):** Every heading and multi-line XML prompt tag permanently shows a subtle Apple-Notes-style chevron (`⌄` / `›`) in the left margin. Click it — or press **`⌃⌥F`** / **`⌥⌘←`** / **`⌥⌘→`** — to collapse or expand the section.
        - **Bidirectional Preview Sync:** Collapsed sections stay visibly marked (`▸` + `⋯`) in both the editor and the live preview, and can be toggled directly inside the preview pane as well.
        - **Pure View State:** Folding never alters your file bytes, never marks the document unsaved, and never adds Undo entries. Exports (PDF, DOCX, Pages, HTML, RTF) and `<documents>` bundles always include 100% of the document. Searching (`⌘G`) or jumping to a YAML hint inside a folded section automatically reveals it.

        ## Working with `Attachments/` Folders
        When exporting a note as Markdown from Apple Notes, attachments are stored in a sibling `Attachments/` directory:
        - **Inline Images** (`.png`, `.jpg`, `.webp`, `.svg`) render directly in the live preview via AntiMark's offline `WKURLSchemeHandler`.
        - **PDFs, Audio & Office Files** (`![PDF](Attachments/...)`, `.m4a`, `.pages`, `.docx`) render as interactive attachment cards that open in their default macOS application when clicked.
        - **Pasting Images (`⌘V` or `⇧⌥⌘V`):** Once a document is saved on disk, pasted clipboard images are automatically written to `Attachments/<UUID>.png` and linked relatively.
        - **Save As… (`⇧⌘S`):** Offers a **Copy Attachments folder** option whenever you save into a new folder.

        > **macOS 26+ Apple Notes Limitation:** Apple Notes' own *File → Import Markdown* currently ignores local attachment folders system-wide. For rich content transfer into Apple Notes, use **Copy as Markdown (`⇧⌥⌘C`)** or **Copy as Rich Text (`⌥⌘C`)**.
        """
    )

    public static let bestPractices = HelpTopic(
        id: "best-practices",
        title: "Best Practices",
        systemImage: "sparkles",
        markdown: """
        # Best Practices & Recommended Workflows

        ## 1. Manage Prompt Snippets in Apple Notes
        Keep reusable prompt building blocks, checklists, and reference screenshots in Apple Notes (synced across your Apple devices) and edit them cleanly in AntiMark:
        - Copy a note in Apple Notes via *Copy as Markdown* and insert it in AntiMark with **Paste as Markdown (`⇧⌥⌘V`)**.
        - Return polished Markdown to Apple Notes via **Copy as Markdown (`⇧⌥⌘C`)** or **Copy as Rich Text (`⌥⌘C`)** (YAML frontmatter is automatically omitted on Rich Text copy).
        - For full archival folders with `Attachments/`, export from Apple Notes, open the `.md` file directly in AntiMark, and use **Save As… (`⇧⌘S`)** when cloning bundles.

        ## 2. Capture & Clean Up Prompts from the Web, PDFs or Office
        Web pages, PDFs, Word documents, and Apple Pages exports frequently introduce flattened bullets (`•`, `–`), broken hard wraps, blank-line cascades, or unnecessary backslash-escapes (`E\\-Mail`, `\\'quote\\'`):
        1. Paste via **Paste as Markdown (`⇧⌥⌘V`)** or import via **File → Import… (`⇧⌘I`)**.
        2. Run **Format → Clean Up Text to Markdown (`⌃⇧⌘M`)** on the selection or whole document. Protected zones (YAML frontmatter, fenced code blocks, XML tags, tables, links, and Apple Notes `  ` line breaks) remain untouched.
        3. Use **Find & Replace (`⌥⌘F`)** with `.*` Regex recipes (see *Search, Regex & Cleanup*) to shift heading levels or convert bullet lists into checklists in one atomic `⌘Z`-undoable step.

        ## 3. Iteratively Refine Prompts with AI
        - Start from **Agent → Insert Template → Structured Agent Prompt** (`<role>`, `<context>`, `<task>`, `<constraints>`, `<output_format>`) so your instructions stay clearly delimited.
        - Select any existing paragraph or list and wrap it with **Agent → Wrap in XML Tag** (or **`⌃⌘X`** for custom tags) while keeping live Markdown preview and scroll sync active.
        - Because AntiMark stores raw UTF-8 without hidden reformatting, every refinement produces clean Git diffs.

        ## 4. Choose the Right Import / Export Format
        - **Sharing notes with local `Attachments/`:** Prefer **HTML (Self-Contained)** — images are embedded as Base64 and relative `Attachments/` links stay clickable after moving folders.
        - **Review & print handoff:** Use **Native PDF (`⇧⌘E`)** for 1:1 preview typography (note that Apple **Preview.app** blocks local `file://` links via App Sandbox; Skim/Acrobat open them normally).
        - **Office / Word / Pages collaboration:** Export to **DOCX** or **Apple Pages (`.pages`)** with a remembered `--reference-doc` corporate template (per-format defaults are saved automatically).

        ## 5. Steer Coding & Research Agents Reliably
        - Add valid metadata to `.md`, `.mdc`, and `.prompt` files in one keystroke via **Agent → Insert YAML Frontmatter (`⌃⌥⌘Y`)** and watch the status bar for non-destructive YAML syntax hints.
        - Insert a **Pre-Code Test Matrix** (*Agent → Insert Template*) before delegating complex coding tasks so invariants and negative assertions are agreed upfront.
        - Package one file quickly via **Copy as Agent XML Context (`⌃⌥⌘C`)** (with live char/token feedback in the status bar) or bundle an entire folder into a structured `<documents>` XML bundle via **Agent → Export Agent Context Bundle (.xml)…** to review included files, skipped `.git`/binary items, and `~tokens` before handing context to an LLM.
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

        ## macOS Share Sheet (Incoming & Outgoing)
        AntiMark integrates with macOS's native **Share** menu in both directions:
        - **Share to AntiMark (Incoming Share Extension):** Send text, Markdown, Rich Text (HTML/RTF from Apple Notes or Mail), Safari web links, or files from Finder directly into AntiMark in a single click:
          - Text, HTML, RTF, and web links open as a **new unsaved document** without touching any open window.
          - *Apple Notes tip:* In Apple Notes' Share popover, switch from **Collaborate** to **Send a Copy** so macOS transfers the full note content (otherwise Apple Notes only passes an iCloud link).
          - Native `.md`, `.mdc`, `.prompt`, and `.txt` files open in place so their sibling `Attachments/` folder and save path stay intact.
          - Shared `.docx`, `.pages`, `.html`, and `.rtf` files launch the standard import dialog; shared `.pdf` files open directly as extracted plain-text Markdown via `PDFKit`.
          - *First-time setup:* Enable **Share to AntiMark** once under *System Settings → General → Login Items & Extensions → Sharing*.
        - **Share from AntiMark (Outgoing *File → Share* & Toolbar Button):** Click the **Share** icon (`square.and.arrow.up`) in the toolbar or choose *File → Share* to hand off your document to Apple Notes, Mail, AirDrop, Pages, or Messages in 7 explicit formats: **Markdown (Text)** (active selection or full document), **Markdown File (`.md`)**, **Rich Text / HTML** (without YAML frontmatter), **PDF**, **DOCX**, **Apple Pages**, or **Agent Context Bundle (`.xml`)**.
        - **Quick Artifact Handoff (*Open in Default App* & *Save to iCloud Drive…*):** Directly inside the *File → Share* and toolbar Share menus, exported artifacts (`.pdf`, `.docx`, `.pages`, `.xml`) can also be opened immediately in their default macOS application (Preview, Word, Pages, etc.) or saved directly via a pre-targeted **iCloud Drive** save panel (automatically falling back to a local folder if iCloud Drive is unavailable).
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
        | **Toggle Section Fold** | `⌃⌥F` |
        | **Fold / Unfold Section** | `⌥⌘←` / `⌥⌘→` |
        | **Fold All / Unfold All** | `⌥⇧⌘←` / `⌥⇧⌘→` |
        | **Save As… / Import… / Export PDF…** | `⇧⌘S` / `⇧⌘I` / `⇧⌘E` |
        | **AntiMark Help** | `⌘?` |
        """
    )

    // MARK: - German Topics (de)

    public static let overviewAndAppleNotesDE = HelpTopic(
        id: "overview-apple-notes",
        title: "Apple Notizen & Bündel",
        systemImage: "note.text",
        markdown: """
        # Apple Notizen & Markdown-Bündel

        AntiMark ist ein nativer macOS-Markdown-Editor für **verlustfreie Round-Trips** mit **Apple Notizen** sowie für KI-Agenten-Steuerungsdateien (`.md`, `.mdc`, `.prompt`).

        ## Exakte Byte-Treue
        - AntiMark formatiert Dateien beim Öffnen oder Sichern niemals ungefragt um.
        - Zwei Leerzeichen am Zeilenende (`  `) aus Apple Notizen, `#Tags`, `*`- vs. `-`-Listenmarker, H1–H6-Überschriften und YAML-Frontmatter bleiben byte-identisch erhalten.

        ## Abschnitte & XML-Prompt-Blöcke einklappen
        Halte lange Notizen und KI-Prompt-Spezifikationen mit Apple-Notizen-inspiriertem Einklappen übersichtlich:
        - **Überschriften (`#`–`######`) & gepaarte XML-Blöcke (`<tag>...</tag>`):** Jede Überschrift und jedes mehrzeilige XML-Tag zeigt links permanent einen dezenten Apple-Notizen-Klapp-Pfeil (`⌄` / `›`). Per Klick darauf (oder auf das `⋯`-Badge) sowie über **`⌃⌥F`** / **`⌥⌘←`** / **`⌥⌘→`** klappst du den Bereich ein oder aus.
        - **Bidirektionale Vorschau:** Eingeklappte Abschnitte werden sowohl im Editor als auch in der Live-Vorschau (`▸` + `⋯`) konsistent dargestellt und lassen sich auch direkt in der Vorschau umschalten.
        - **Reiner Ansichts-Zustand:** Einklappen verändert niemals den Dateiinhalt, setzt keinen „Ungesichert“-Status und erzeugt keine Undo-Schritte. Alle Exporte (PDF, DOCX, Pages, HTML, RTF) und `<documents>`-Bundles bleiben stets zu 100 % vollständig. Suchen (`⌘G`) oder ein YAML-Diagnose-Sprung in einen eingeklappten Bereich klappt diesen automatisch auf.

        ## Arbeiten mit `Attachments/`-Ordnern
        Beim Markdown-Export aus Apple Notizen liegen alle Anhänge im nebenstehenden Ordner `Attachments/`:
        - **Inline-Bilder** (`.png`, `.jpg`, `.webp`, `.svg`) werden über AntiMarks Offline-`WKURLSchemeHandler` direkt in der Live-Vorschau gerendert.
        - **PDFs, Audio & Office-Dateien** (`![PDF](Attachments/...)`, `.m4a`, `.pages`, `.docx`) erscheinen als interaktive Anhangs-Karten und öffnen per Klick in der jeweiligen Standard-App.
        - **Bilder einfügen (`⌘V` oder `⇧⌥⌘V`):** Sobald das Dokument gesichert ist, speichert AntiMark eingefügte Bilder automatisch als `Attachments/<UUID>.png` und verlinkt sie relativ.
        - **Sichern unter… (`⇧⌘S`):** Bietet beim Wechsel in einen anderen Ordner optional das Mitkopieren des `Attachments/`-Ordners.

        > **Systemgrenze macOS 26+ (Apple Notizen):** Apple Notizen ignoriert beim eigenen *Markdown importieren* systemseitig lokale `Attachments/`-Ordner. Für den Transfer in Apple Notizen nutze **Als Markdown kopieren (`⇧⌥⌘C`)** oder **Als Rich Text kopieren (`⌥⌘C`)**.
        """
    )

    public static let bestPracticesDE = HelpTopic(
        id: "best-practices",
        title: "Best Practices",
        systemImage: "sparkles",
        markdown: """
        # Best Practices & bewährte Workflows

        ## 1. Prompt-Snippets in Apple Notizen verwalten
        Pflege wiederverwendbare Prompt-Bausteine, Checklisten und Referenz-Screenshots bequem in Apple Notizen (über iCloud synchronisiert) und verfeinere sie in AntiMark:
        - Kopiere eine Notiz in Apple Notizen via *Als Markdown kopieren* und füge sie in AntiMark mit **Als Markdown einsetzen (`⇧⌥⌘V`)** ein.
        - Übernimm das bereinigte Ergebnis zurück nach Apple Notizen per **Als Markdown kopieren (`⇧⌥⌘C`)** oder **Als Rich Text kopieren (`⌥⌘C`)** (YAML-Frontmatter wird beim Rich-Text-Copy automatisch ausgeblendet).
        - Für ganze Notiz-Bündel mit `Attachments/` öffnest du die exportierte `.md`-Datei direkt in AntiMark und klonst Ordner bei Bedarf über **Sichern unter… (`⇧⌘S`)**.

        ## 2. Prompts aus dem Netz, PDFs oder Office bereinigen
        Webseiten, PDFs, Word- oder Pages-Exporte enthalten oft flache Aufzählungszeichen (`•`, `–`), kaputte Zeilenumbrüche, Leerzeilen-Kaskaden oder überflüssige Backslash-Escapes (`E\\-Mail`, `\\'Zitat\\'`):
        1. Füge den Inhalt über **Als Markdown einsetzen (`⇧⌥⌘V`)** ein oder nutze **Ablage → Importieren… (`⇧⌘I`)**.
        2. Starte **Format → Text zu Markdown bereinigen (`⌃⇧⌘M`)** auf der Auswahl oder dem gesamten Dokument. Geschützte Zonen (YAML-Frontmatter, Fenced Code Blocks, XML-Tags, Tabellen, Links und Apple-Notizen-`  `-Umbrüche) bleiben unberührt.
        3. Nutze **Suchen & Ersetzen (`⌥⌘F`)** mit aktivem Regex-Schalter (`.*`) aus den *Regex-Rezepten*, um z. B. alle Überschriften-Ebenen zu verschieben oder Aufzählungen atomar (`⌘Z`-fähig) in Checklisten zu wandeln.

        ## 3. Prompts iterativ mit KI verfeinern
        - Starte mit **Agent → Vorlage einfügen → Strukturierter Agent-Prompt** (`<role>`, `<context>`, `<task>`, `<constraints>`, `<output_format>`), damit Rollen, Kontext und Grenzen klar getrennt sind.
        - Markiere bestehende Absätze oder Listen und umschließe sie mit **Agent → In XML-Tag einschließen** (oder **`⌃⌘X`** für eigene Tag-Namen) – das Innen-Markdown bleibt in der Live-Vorschau vollständig gerendert.
        - Da AntiMark reines UTF-8 ohne heimliches Umformatieren speichert, entstehen bei jeder Iteration saubere Git-Diffs.

        ## 4. Den passenden Im-/Export-Pfad wählen
        - **Dokumente mit lokalen `Attachments/` teilen:** Bevorzuge **HTML (eigenständig)** – Bilder sind als Base64 eingebettet und relative `Attachments/`-Links funktionieren auch nach dem Verschieben.
        - **Druck & Review:** Nutze **PDF (`⇧⌘E`)** für 1:1-Vorschau-Typografie *(Hinweis: Apple **Vorschau.app** blockiert lokale `file://`-Links sandbox-bedingt; Skim oder Acrobat öffnen sie regulär)*.
        - **Office- / Pages-Austausch:** Exportiere als **DOCX** oder **Apple Pages (`.pages`)** mit gemerkter `--reference-doc`-Vorlage (Voreinstellungen werden pro Format automatisch gespeichert).

        ## 5. KI-Agenten zuverlässig steuern
        - Ergänze `.md`-, `.mdc`- und `.prompt`-Dateien per **Agent → YAML-Frontmatter einfügen (`⌃⌥⌘Y`)** um valides Frontmatter; der lesende Linter warnt bei Syntaxfehlern dezent in der Statusleiste.
        - Füge vor größeren Entwicklungsaufträgen eine **Vorab-Testmatrix** (*Agent → Vorlage einfügen*) ein, um Ziel-Artefakte und Negative Assertions vorab abzustimmen.
        - Kopiere das aktuelle Dokument latenzfrei per **Als Agent-XML-Kontext kopieren (`⌃⌥⌘C`)** (mit Zeichen-/Token-Anzeige in der Statusleiste) oder bündle ganze Ordner als strukturiertes `<documents>`-XML-Bundle über **Agent → Agent-Kontext-Bundle (.xml)…** inklusive Vorschau aller enthaltenen/übersprungenen Dateien und `~Tokens`.
        """
    )

    public static let importExportAndPortabilityDE = HelpTopic(
        id: "import-export",
        title: "Import, Export & PDF-Sandbox",
        systemImage: "arrow.up.arrow.down.square",
        markdown: """
        # Import, Export & Format-Portabilität

        AntiMark entkoppelt alle externen Format-Adapter sauber vom Markdown-Kerneditor.

        ## Export-Formate (*Ablage → Exportieren*)

        | Format | Eingebettete Bilder | Lokale `Attachments/`-Links | Portabel beim Verschieben? | Hinweis |
        | :--- | :--- | :--- | :--- | :--- |
        | **HTML (eigenständig)** | Ja (Base64) | Relativ (`Attachments/...`) | **Ja** | Beste Wahl für portable Weitergabe mit klickbaren lokalen Anhängen. |
        | **PDF (`⇧⌘E`)** | Ja (1:1-Vorschau) | `file://`-URLs am Export-Ort | Nein (ortsgebunden) | Natives Offline-`WKWebView`-Druck-Rendering im hellen Stil. |
        | **Word (`.docx`)** | Ja (`word/media/`) | `file://`-URLs am Export-Ort | Nein (ortsgebunden) | Unterstützt `--reference-doc`-Vorlagen & native macOS-Schriften. |
        | **Apple Pages (`.pages`)** | Ja (`Data/`) | Werden von Pages beim DOCX-Import entfernt | Nein | Nutzt Pandoc + Apple Pages (`com.apple.Pages` / `com.apple.iWork.Pages`). |
        | **Rich Text (`.rtf`)** | Nein | `file://`-URLs am Export-Ort | Nein (ortsgebunden) | Schlanker Textaustausch über Pandoc. |

        ## Wichtig: Apple Vorschau.app-Sandbox & PDF-Links
        Beim PDF-Export erzeugt AntiMark standardkonforme `file://`-Annotationen für lokale `Attachments/`. **Apple Vorschau.app (`Preview.app`) blockiert jedoch lokale `file://`-Links** aufgrund seiner App-Sandbox (*fehlende Zugriffsrechte*).
        - Reguläre Web-Links (`https://...`) funktionieren in Vorschau.app normal.
        - Für klickbare lokale Dateilinks wähle entweder **HTML (eigenständig)** oder öffne das PDF in **Skim** bzw. **Adobe Acrobat Reader**.

        ## Dokumente importieren (*Ablage → Importieren…* `⇧⌘I`)
        - **DOCX, Apple Pages (`.pages`), HTML & RTF:** Werden über `pandoc` (`--extract-media`) nach GitHub Flavored Markdown konvertiert. Eingebettete Bilder landen normalisiert im nebenstehenden `Attachments/`-Ordner; rohe HTML-`<img>`-Tags werden in natives Markdown umgewandelt.
        - **PDF:** Seitenweise Rohtext-Extraktion über natives `PDFKit` mit `---`-Seitentrennern. Anschließend stellt **Text zu Markdown bereinigen (`⌃⇧⌘M`)** Listen und Absätze bequem wieder her.
        - **Externe Werkzeuge:** Pandoc per Homebrew installieren (`brew install pandoc`). Für `.pages` ist lokal installiertes Apple Pages plus einmalige Freigabe unter *Systemeinstellungen → Datenschutz & Sicherheit → Automation* erforderlich.
        - **Gemerkte Export-Voreinstellungen:** AntiMark merkt sich *Attachments-Ordner mitkopieren* und *Referenz-DOCX* (`--reference-doc`) getrennt pro Export-Format. Wurde eine gemerkte Vorlage verschoben oder gelöscht, greift automatisch Pandocs Standard-Stil mit einem dezenten Hinweis im Dialog.

        ## macOS-Teilen-Menü (Eingehend & Ausgehend)
        AntiMark integriert sich in beide Richtungen in das native macOS-**Teilen**-Menü:
        - **An AntiMark senden (Eingehende Share Extension):** Übergib Texte, Markdown, Rich Text (HTML/RTF aus Apple Notizen oder Mail), Safari-Weblinks oder Finder-Dateien per 1-Klick direkt an AntiMark:
          - Texte, HTML, RTF und Weblinks öffnen sich stets als **neues, ungesichertes Dokument**, ohne offene Fenster zu überschreiben.
          - *Tipp für Apple Notizen:* Stelle im Teilen-Dialog von Apple Notizen oben von **Zusammenarbeiten** auf **Kopie senden** um, damit macOS den vollständigen Notizinhalt übergibt (andernfalls sendet Apple Notizen nur einen iCloud-Link).
          - Native `.md`-, `.mdc`-, `.prompt`- und `.txt`-Dateien öffnen sich direkt im Original, sodass Speicherort und `Attachments/`-Ordner erhalten bleiben.
          - Geteilte `.docx`-, `.pages`-, `.html`- und `.rtf`-Dateien starten den gewohnten Import-Dialog; geteilte `.pdf`-Dateien werden per `PDFKit` direkt als neues Markdown-Dokument geöffnet.
          - *Einmalige Aktivierung:* Aktiviere **An AntiMark senden** einmalig unter *Systemeinstellungen → Allgemein → Anmeldeobjekte & Erweiterungen → Teilen*.
        - **Aus AntiMark teilen (Ausgehendes *Ablage → Teilen* & Toolbar-Button):** Nutze das **Teilen**-Symbol (`square.and.arrow.up`) in der Symbolleiste oder *Ablage → Teilen*, um Inhalte direkt an Apple Notizen, Mail, AirDrop, Pages oder Nachrichten zu senden – wählbar in 7 Formaten: **Markdown (Text)** (Auswahl oder Gesamtdokument), **Markdown-Datei (`.md`)**, **Rich Text / HTML** (ohne YAML-Frontmatter), **PDF**, **DOCX**, **Apple Pages** oder **Agent-Kontext-Bundle (`.xml`)**.
        - **Direkt-Aktionen für Artefakte (*In Standard-App öffnen* & *In iCloud Drive sichern…*):** Direkt im Menü *Ablage → Teilen* und im Toolbar-Teilen-Menü lassen sich erzeugte `.pdf`-, `.docx`-, `.pages`- und `.xml`-Artefakte ohne Umweg in ihrer macOS-Standard-App öffnen oder über einen auf **iCloud Drive** vorbelegten Speicher-Dialog ablegen (mit automatischem Fallback auf einen lokalen Ordner, falls iCloud Drive nicht verfügbar ist).
        """
    )

    public static let searchReplaceAndCleanupDE = HelpTopic(
        id: "search-cleanup",
        title: "Suchen, Regex & Bereinigung",
        systemImage: "magnifyingglass",
        markdown: """
        # Suchen, Ersetzen & Text-zu-Markdown-Bereinigung

        ## Suchen & Ersetzen (`⌘F` / `⌥⌘F`)
        Drücke **`⌘F`** für die Inline-Suchleiste oder **`⌥⌘F`** für Suchen & Ersetzen:
        - **Navigation:** `Enter` / **`⌘G`** springt zum nächsten Treffer, **`⇧⌘G`** zum vorherigen Treffer, **`Esc`** schließt die Leiste und fokussiert den Editor.
        - **Reguläre Ausdrücke (`.*`):** Basiert auf `NSRegularExpression` (ICU-Syntax). Capture-Groups wie `$1`, `$2` funktionieren im Ersetzen-Feld (z. B. Suche `\\[TODO: ([^\\]]+)\\]` → Ersetzen `- [ ] $1`). Fehlerhafte Muster markieren das Feld dezent ohne störende Dialoge.
        - **Groß-/Kleinschreibung (`Aa`):** Exakte Schreibweise jederzeit umschaltbar.
        - **Atomares Widerrufen (`⌘Z`):** Sowohl **Ersetzen** als auch **Alle ersetzen** legen genau einen sauberen Undo-Schritt an.

        ### Häufige Markdown-Regex-Rezepte (`.*` aktivieren)

        | Umwandlung | Suchen (Regex) | Ersetzen |
        | :--- | :--- | :--- |
        | **Überschriften eine Ebene tiefer (H1–H5 → H2–H6)** | `^(#{1,5})\\s+(.+)$` | `$1# $2` |
        | **Überschriften eine Ebene höher (H2–H6 → H1–H5)** | `^##(#*)\\s+(.+)$` | `#$1 $2` |
        | **Nummerierte Liste → Aufzählungsliste** | `^(\\s*)\\d+\\.\\s+(.+)$` | `$1- $2` |
        | **Aufzählungsliste → Nummerierte Liste** | `^[-*]\\s+(?!\\[[ xX]\\])(.+)$` | `1. $1` |
        | **Aufzählungsliste → Checkliste** | `^(\\s*)[-*]\\s+(?!\\[[ xX]\\])(.+)$` | `$1- [ ] $2` |
        | **Alle offenen Checkboxen abhaken** | `^(\\s*[-*])\\s+\\[ \\]\\s+` | `$1 [x] ` |
        | **Alle erledigten Checkboxen öffnen** | `^(\\s*[-*])\\s+\\[[xX]\\]\\s+` | `$1 [ ] ` |
        | **Kursiv → Fett** | `(?<!\\*)\\*(?!\\*)([^*\\n]+)\\*(?!\\*)` | `**$1**` |
        | **Fett → Kursiv** | `\\*\\*([^*\\n]+)\\*\\*` | `*$1*` |
        | **Fett → Inline-Code** | `\\*\\*([^*\\n]+)\\*\\*` | `` `$1` `` |

        > **Tipp:** Markdown nummeriert aufeinanderfolgende `1.`-Einträge beim Rendern und Exportieren automatisch als `1, 2, 3…`.

        ## Text zu Markdown bereinigen (`⌃⇧⌘M`)
        Re-Imports aus PDF, Word, Apple Pages oder der Zwischenablage enthalten oft flache Aufzählungszeichen und harte Zeilenumbrüche. Wähle *Format → Text zu Markdown bereinigen* (**`⌃⇧⌘M`**):
        - **Wirkungsbereich:** Bereinigt bei aktiver Markierung nur die **Auswahl**, sonst das **gesamte Dokument** (einzelner `⌘Z`-Schritt und idempotent).
        - **Wiederhergestellte Strukturen:**
          - Unicode-Bullets (`• `, `◦ `, `▪ `, `– `, `— `) → `- `
          - Aufeinanderfolgende `-zeile`-Listen (ab 2 Zeilen) → `- zeile` (einzelne Flags wie `-v` oder `-42` bleiben unberührt)
          - Unicode-Checkboxen (`☐ `, `☑ `) → `- [ ] ` / `- [x] `
          - Klammer-Nummerierungen (`1) `, `(1) `) → `1. `
          - Fehlende Leerzeilen um Listen, kaputte Fließtext-Umbrüche sowie 3+ Leerzeilen-Kaskaden auf 1 Leerzeile reduziert
          - Sicheres Glätten überflüssiger Pandoc-DOCX/Pages-Backslash-Escapes (`\\'`, `\\"`, zeileninterne `\\-`, wortinterne `\\_`, `C\\#`, `2026\\.`) ohne Zeilenanfangs-Syntax oder paarige `*`-Ausdrücke zu verfälschen
        - **Geschützte Zonen (niemals verändert):** YAML-Frontmatter (`--- ... ---`), Fenced Code Blocks, Inline-Code, Link-URLs, semantische XML-Tag-Zeilen, Überschriften, Tabellen, Zitate, Bild-/Anhangslinks und Apple-Notizen-Zeilenumbrüche (`  ` zwei Leerzeichen am Zeilenende).
        """
    )

    public static let agenticFormatsAndBundlesDE = HelpTopic(
        id: "agentic-formats",
        title: "Agentic-Formate & XML",
        systemImage: "cpu",
        markdown: """
        # KI-Agenten-Steuerungsformate

        AntiMark unterstützt nativ `.md`-, `.mdc`- und `.prompt`-Dateien für KI-Programmierassistenten und LLM-Workflows. Alle Agent-Befehle liegen gebündelt im eigenen Menü **`Agent`**.

        ## YAML-Frontmatter (`--- ... ---`) & Schnell-Einfügen (`⌃⌥⌘Y`)
        - Führende YAML-Metadaten ab Zeile 1 werden im Editor hervorgehoben und in Vorschau & PDF als kompakte **YAML-Frontmatter**-Karte gerendert (beim Rich-Text-Copy für Apple Notizen ausgeblendet, beim Pandoc-Export unverändert durchgereicht).
        - **Schnell-Einfügen (`⌃⌥⌘Y`):** *Agent → YAML-Frontmatter einfügen* ergänzt am Dokumentanfang ein valides `--- ... ---`-Gerüst mit dem Dateinamen (idempotent – erzeugt niemals Duplikate).
        - **Rein lesender Linter:** Bei ungeschlossenem `---`, Tab-Einrückung, unbalancierten Anführungszeichen oder doppelten Keys erscheint ein dezentes Warn-Badge in der Statusleiste mit Direkt-Sprung zur Zeile.

        ## Prompt-Vorlagen & Semantische XML-Prompt-Tags (`⌃⌘X`)
        - **Prompt-Snippets (*Agent → Vorlage einfügen*):** Fügt am Cursor fertige Gerüste ein – **Strukturierter Agent-Prompt** (`<role>`, `<context>`, `<task>`, `<constraints>`, `<output_format>`), **Vorab-Testmatrix** (GFM-Tabelle) oder **Agent-Skill- / Regel-Gerüst**.
        - **Live-Vorschau:** Gepaarte XML-Blöcke außerhalb von Codeblöcken werden als optische Container dargestellt, **während das Innen-Markdown normal gerendert wird** (Listen, Checklisten, Tabellen, Code, Scroll-Sync). Ausführbare HTML-Tags (`<script>`, `<iframe>`, `<style>`, Event-Handler) bleiben strikt gesperrt.
        - **In XML-Tag einschließen:** Text markieren (oder Cursor auf Zeile setzen) und *Agent → In XML-Tag einschließen* wählen (5 Presets oder **`⌃⌘X`** für eigene Tags).

        ## Agent-Kontext-Bundles (`<documents>`) & Token-Schätzung
        Bündle eine oder mehrere Projektdateien als strukturiertes XML für KI-Agenten:
        - **Aktuelles Dokument kopieren (`⌃⌥⌘C`):** *Agent → Als Agent-XML-Kontext kopieren* legt `<documents><document path="Datei.md">...</document></documents>` direkt in die Zwischenablage und zeigt Zeichenzahl und grobe Token-Schätzung (`~Zeichen / 4`) in der Statusleiste.
        - **Multi-Datei-Bundle mit Vorschau:** *Agent → Agent-Kontext-Bundle (.xml)…* (auch unter *Ablage → Exportieren*) erlaubt die Mehrfachauswahl von Dateien und Ordnern, berechnet relative Pfade (ohne `/Users/...`-Leak), filtert `.git` und Binärdateien heraus und zeigt vor dem Sichern oder Kopieren eine **Bundle-Vorschau** mit Dateiliste, übersprungenen Einträgen, Zeichenzahl und geschätzten Tokens.
        """
    )

    public static let keyboardShortcutsDE = HelpTopic(
        id: "keyboard-shortcuts",
        title: "Tastaturkürzel",
        systemImage: "keyboard",
        markdown: """
        # Tastaturkürzel-Übersicht

        ## Formatierung & Struktur (Apple-Notizen-Layout)

        | Aktion | Tastaturkürzel |
        | :--- | :--- |
        | **Titel (H1) / Überschrift (H2) / Unterüberschrift (H3)** | `⇧⌘T` / `⇧⌘H` / `⇧⌘J` |
        | **Fließtext / Body (Präfix entfernen)** | `⇧⌘B` |
        | **Fett / Kursiv / Durchgestrichen** | `⌘B` / `⌘I` / `⇧⌘X` |
        | **Monospace / Code-Block** | `⇧⌘M` |
        | **Checkliste / Punkt abhaken** | `⇧⌘L` / `⇧⌘U` |
        | **Aufzählungsliste / Nummerierte Liste** | `⌥⌘7` / `⌥⌘8` |
        | **Zitatblock / Link einfügen** | `⌘'` / `⌘K` |
        | **YAML-Frontmatter einfügen** | `⌃⌥⌘Y` |
        | **In eigenes XML-Tag einschließen…** | `⌃⌘X` |
        | **Text zu Markdown bereinigen** | `⌃⇧⌘M` |

        ## Suchen, Zwischenablage, Ansicht & Ablage

        | Aktion | Tastaturkürzel |
        | :--- | :--- |
        | **Suchen… / Suchen & Ersetzen…** | `⌘F` / `⌥⌘F` |
        | **Nächster / Vorheriger Treffer** | `⌘G` / `⇧⌘G` |
        | **Als Markdown kopieren / einsetzen** | `⇧⌥⌘C` / `⇧⌥⌘V` |
        | **Als Rich Text (HTML/RTF) kopieren** | `⌥⌘C` |
        | **Als Agent-XML-Kontext kopieren** | `⌃⌥⌘C` |
        | **Nur Editor / Split / Nur Vorschau** | `⌃⌘1` / `⌃⌘2` / `⌃⌘3` |
        | **Vorschau ein-/ausblenden** | `⌃⌘P` |
        | **Abschnitt ein-/ausklappen** | `⌃⌥F` |
        | **Abschnitt einklappen / ausklappen** | `⌥⌘←` / `⌥⌘→` |
        | **Alle einklappen / Alle ausklappen** | `⌥⇧⌘←` / `⌥⇧⌘→` |
        | **Sichern unter… / Importieren… / Als PDF exportieren…** | `⇧⌘S` / `⇧⌘I` / `⇧⌘E` |
        | **AntiMark-Hilfe** | `⌘?` |
        """
    )
}
