import CoreMarkdown
import SwiftUI
import UIKit

/// Single structured section inside an offline iOS/iPadOS Help chapter.
struct iOSHelpSection: Identifiable, Equatable, Sendable {
    let id: String
    let heading: String
    let bullets: [String]
    let codeExamples: [(label: String, value: String)]

    init(
        id: String,
        heading: String,
        bullets: [String] = [],
        codeExamples: [(label: String, value: String)] = []
    ) {
        self.id = id
        self.heading = heading
        self.bullets = bullets
        self.codeExamples = codeExamples
    }

    static func == (lhs: iOSHelpSection, rhs: iOSHelpSection) -> Bool {
        lhs.id == rhs.id
            && lhs.heading == rhs.heading
            && lhs.bullets == rhs.bullets
            && lhs.codeExamples.count == rhs.codeExamples.count
            && zip(lhs.codeExamples, rhs.codeExamples).allSatisfy { $0.label == $1.label && $0.value == $1.value }
    }
}

/// One bilingual offline chapter presented inside `iOSHelpSheetView`.
struct iOSHelpChapter: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let shortTitle: String
    let systemImage: String
    let summary: String
    let sections: [iOSHelpSection]
}

/// Offline bilingual (DE + EN) help catalog tailored for AntiMark on iPadOS & iOS.
enum iOSHelpContentCatalog {
    static func chapters(for locale: AppLocale = .current) -> [iOSHelpChapter] {
        switch locale {
        case .german:
            return germanChapters
        case .english:
            return englishChapters
        }
    }

    private static let germanChapters: [iOSHelpChapter] = [
        iOSHelpChapter(
            id: "markdown-syntax",
            title: "Markdown & Dateien",
            shortTitle: "Markdown",
            systemImage: "doc.text",
            summary: "Verlustfreies UTF-8-Markdown für Apple Notizen, iCloud Drive und KI-Steuerungsdateien (.md, .mdc, .prompt).",
            sections: [
                iOSHelpSection(
                    id: "md-formatting",
                    heading: "Formatierung & Überschriften",
                    bullets: [
                        "Über das Aa-Menü oder die Tastaturleiste auf dem iPhone formatierst du Text direkt als Fett, Kursiv, Überschrift (H1, H2, H3), Checkliste oder Link.",
                        "AntiMark formatiert bestehende Dateien niemals stillschweigend um — doppelte Leerzeichen am Zeilenende, #Tags und YAML-Frontmatter bleiben byte-identisch."
                    ],
                    codeExamples: [
                        ("Titel (H1)", "# Haupttitel"),
                        ("Überschrift (H2)", "## Abschnitt"),
                        ("Unterüberschrift (H3)", "### Detail"),
                        ("Checkliste", "- [ ] Offene Aufgabe #Tag")
                    ]
                ),
                iOSHelpSection(
                    id: "md-files",
                    heading: "Dateien, Speichern unter & Teilen",
                    bullets: [
                        "Der volle Dateiname inkl. Erweiterung (.md, .mdc, .prompt) steht direkt unter dem Titel und im Teilen-Menü.",
                        "Mit „Speichern unter…“ (⇧⌘S) speicherst du eine Kopie mit wählbarer Dateiendung; über das Teilen-Menü exportierst du als Markdown, HTML, PDF oder Agent-XML."
                    ]
                )
            ]
        ),
        iOSHelpChapter(
            id: "document-folding",
            title: "Einklappen (Folding)",
            shortTitle: "Einklappen",
            systemImage: "chevron.right.circle",
            summary: "Lange Notizen und XML-Prompt-Blöcke übersichtlich einklappen — rein visuell und zu 100 % verlustfrei.",
            sections: [
                iOSHelpSection(
                    id: "fold-usage",
                    heading: "Bedienung im Editor & in der Vorschau",
                    bullets: [
                        "Tippe auf den Chevron (⌄ / ›) links neben einer Überschrift (#–######) oder einem mehrzeiligen XML-Tag (<instructions>, <context> usw.).",
                        "Über Aa → Einklappen klappst du den aktuellen Abschnitt oder alle Abschnitte gleichzeitig ein und aus.",
                        "Eingeklappte Bereiche bleiben in Editor und Live-Vorschau synchronisiert; das Statusbar-Badge zeigt die Anzahl und klappt per Tipp alles wieder auf."
                    ]
                ),
                iOSHelpSection(
                    id: "fold-lossless",
                    heading: "0 Bytes Textänderung",
                    bullets: [
                        "Einklappen verändert weder den Dokumenttext noch den Undo-Verlauf. PDF- und XML-Exporte enthalten stets 100 % des Dokuments.",
                        "Treffer aus der Suche oder Sprünge zu YAML-Hinweisen klappen betroffene Bereiche automatisch auf."
                    ]
                )
            ]
        ),
        iOSHelpChapter(
            id: "agentic-workflows",
            title: "Agentic-Workflows",
            shortTitle: "Agentic",
            systemImage: "sparkles",
            summary: "Strukturierte Prompts, YAML-Frontmatter, XML-Tags und Textbereinigung im ✨-Agent-Menü.",
            sections: [
                iOSHelpSection(
                    id: "agent-tools",
                    heading: "Werkzeuge im ✨-Menü",
                    bullets: [
                        "YAML-Frontmatter einfügen: Ergänzt einmalig einen gültigen --- … --- Metadatenblock; Fehlerhinweise erscheinen direkt in der Statusleiste.",
                        "Vorlagen: Fügt Strukturierter Agent-Prompt, Vorab-Testmatrix oder Agent-Skill / Regel-Skelett an der Cursor-Position ein.",
                        "In XML-Tag einbetten: Umschließt die Auswahl mit <context>, <instructions>, <constraints>, <example>, <output_format> oder einem eigenen Tagnamen.",
                        "Text zu Markdown bereinigen: Repariert kopierte PDF-/Office-Aufzählungen, Zeilenumbrüche und Escapes ohne geschützte Code- oder Frontmatter-Blöcke anzutasten.",
                        "Als Agent-XML-Kontext kopieren: Kopiert das Dokument als <documents>-XML inkl. Zeichen- und Token-Schätzung."
                    ]
                )
            ]
        ),
        iOSHelpChapter(
            id: "regex-search",
            title: "RegEx-Suche & Rezepte",
            shortTitle: "RegEx",
            systemImage: "magnifyingglass",
            summary: "Inline-Suchen & Ersetzen (⌘F / ⌥⌘F) mit ICU-RegEx, Capture Groups ($1, $2) und fertigen Rezepten.",
            sections: [
                iOSHelpSection(
                    id: "regex-recipes",
                    heading: "RegEx-Rezepte direkt in der Suchleiste",
                    bullets: [
                        "Öffne Suchen… über das Aa-Menü (oder ⌘F / ⌥⌘F) und tippe neben .* auf das Zauberstab-Symbol für kuratierte RegEx-Rezepte.",
                        "Ein Rezept aktiviert automatisch .* und trägt Such- sowie ggf. Ersetzen-Muster ausschließlich in die Suchfelder ein — dein Dokumenttext bleibt bis zum Klick auf Ersetzen/Alle unverändert.",
                        "Jedes Ersetzen und „Alle ersetzen“ lässt sich mit einem einzigen Widerrufen (⌘Z) atomar rückgängig machen."
                    ],
                    codeExamples: [
                        ("Doppelte Leerzeilen", #"(\n\n)\n+  →  $1"#),
                        ("Trailing-Whitespace", #"[ \t]+$  →  (leer)"#),
                        ("Markdown-Links", #"\[([^\]]+)\]\(([^)]+)\)"#),
                        ("Offene Checkboxes", #"^\s*[-*]\s+\[ \]\s+"#)
                    ]
                )
            ]
        ),
        iOSHelpChapter(
            id: "ipad-shortcuts",
            title: "iPadOS-Tastaturkürzel",
            shortTitle: "Kürzel",
            systemImage: "keyboard",
            summary: "Alle Hardware-Tastaturkürzel sind in der oberen iPadOS-Menüleiste hinterlegt.",
            sections: [
                iOSHelpSection(
                    id: "ipad-menubar-tip",
                    heading: "Menüleiste auf iPadOS 26+ öffnen",
                    bullets: [
                        "Seit iPadOS 26 ersetzt die neue obere System-Menüleiste das frühere Hold-⌘-Overlay.",
                        "Drücke Globe + M (fn + M), bewege den Zeiger an den oberen Bildschirmrand oder wische von der oberen Mitte nach unten, um alle Menüs inklusive Tastaturkürzeln anzuzeigen."
                    ]
                ),
                iOSHelpSection(
                    id: "ipad-shortcuts-table",
                    heading: "Wichtigste Kürzel",
                    codeExamples: [
                        ("Titel H1 / H2 / H3", "⇧⌘T · ⇧⌘H · ⇧⌘J"),
                        ("Fett / Kursiv / Link", "⌘B · ⌘I · ⌘K"),
                        ("Checkliste / Umschalten", "⇧⌘L · ⇧⌘U"),
                        ("Suchen / Suchen & Ersetzen", "⌘F · ⌥⌘F"),
                        ("Editor / Geteilt / Vorschau", "⌃⌘1 · ⌃⌘2 · ⌃⌘3"),
                        ("Einklappen / Alle auf", "⌃⌥F · ⌥⇧⌘→"),
                        ("Frontmatter / XML / Bereinigen", "⌃⌥⌘Y · ⌃⌘X · ⌃⇧⌘M"),
                        ("Speichern unter… / Hilfe", "⇧⌘S · ⌘?")
                    ]
                )
            ]
        )
    ]

    private static let englishChapters: [iOSHelpChapter] = [
        iOSHelpChapter(
            id: "markdown-syntax",
            title: "Markdown & Files",
            shortTitle: "Markdown",
            systemImage: "doc.text",
            summary: "Lossless UTF-8 Markdown for Apple Notes, iCloud Drive, and AI agent files (.md, .mdc, .prompt).",
            sections: [
                iOSHelpSection(
                    id: "md-formatting",
                    heading: "Formatting & Headings",
                    bullets: [
                        "Use the Aa Format menu or the iPhone keyboard bar to apply Bold, Italic, Headings (H1, H2, H3), Checklists, or Links.",
                        "AntiMark never silently reformats existing files — trailing double spaces, #Tags, and YAML frontmatter stay byte-identical."
                    ],
                    codeExamples: [
                        ("Title (H1)", "# Main Title"),
                        ("Heading (H2)", "## Section"),
                        ("Subheading (H3)", "### Detail"),
                        ("Checklist", "- [ ] Open Task #Tag")
                    ]
                ),
                iOSHelpSection(
                    id: "md-files",
                    heading: "Files, Save As & Sharing",
                    bullets: [
                        "The full filename including extension (.md, .mdc, .prompt) stays visible below the document title and inside the Share menu.",
                        "Use Save As… (⇧⌘S) to export a copy with a selectable extension, or Share to export Markdown, HTML, PDF, or Agent XML."
                    ]
                )
            ]
        ),
        iOSHelpChapter(
            id: "document-folding",
            title: "Document Folding",
            shortTitle: "Folding",
            systemImage: "chevron.right.circle",
            summary: "Collapse long headings and XML prompt blocks cleanly — pure view state with zero byte changes.",
            sections: [
                iOSHelpSection(
                    id: "fold-usage",
                    heading: "Editor & Preview Controls",
                    bullets: [
                        "Tap the chevron (⌄ / ›) in the left margin beside any heading (#–######) or multi-line XML block (<instructions>, <context>, etc.).",
                        "Use Aa → Folding to fold or unfold the current section or all sections at once.",
                        "Collapsed sections stay synchronized between the editor and live preview; tap the folded status bar badge to expand everything."
                    ]
                ),
                iOSHelpSection(
                    id: "fold-lossless",
                    heading: "Zero Text Mutation",
                    bullets: [
                        "Folding never alters document text or Undo history. PDF and XML exports always include 100% of the document.",
                        "Search matches and YAML diagnostic jumps automatically reveal collapsed sections."
                    ]
                )
            ]
        ),
        iOSHelpChapter(
            id: "agentic-workflows",
            title: "Agentic Workflows",
            shortTitle: "Agentic",
            systemImage: "sparkles",
            summary: "Structured prompts, YAML frontmatter, XML tags, and text cleanup in the ✨ Agent menu.",
            sections: [
                iOSHelpSection(
                    id: "agent-tools",
                    heading: "Tools in the ✨ Menu",
                    bullets: [
                        "Insert YAML Frontmatter: Prepends a valid --- … --- metadata block once; live syntax hints appear in the status bar.",
                        "Insert Template: Drops Structured Agent Prompt, Pre-Code Test Matrix, or Agent Skill / Rule Skeleton at the cursor.",
                        "Wrap in XML Tag: Wraps the selection in <context>, <instructions>, <constraints>, <example>, <output_format>, or a custom tag name.",
                        "Clean Up Text to Markdown: Fixes flattened PDF/Office bullets, hard wraps, and escapes while protecting code blocks and frontmatter.",
                        "Copy as Agent XML Context: Copies the file wrapped in <documents> XML with character and token estimates."
                    ]
                )
            ]
        ),
        iOSHelpChapter(
            id: "regex-search",
            title: "Regex Search & Recipes",
            shortTitle: "Regex",
            systemImage: "magnifyingglass",
            summary: "Inline Find & Replace (⌘F / ⌥⌘F) with ICU regular expressions, $1/$2 capture groups, and built-in recipes.",
            sections: [
                iOSHelpSection(
                    id: "regex-recipes",
                    heading: "Regex Recipes in the Search Bar",
                    bullets: [
                        "Open Find… from the Aa menu (or press ⌘F / ⌥⌘F) and tap the wand button next to .* for curated Regex recipes.",
                        "Selecting a recipe enables .* and fills only the Find/Replace fields — your document text remains untouched until you tap Replace or All.",
                        "Every Replace and Replace All registers as a single atomic Undo step (⌘Z)."
                    ],
                    codeExamples: [
                        ("Duplicate Blank Lines", #"(\n\n)\n+  →  $1"#),
                        ("Trailing Whitespace", #"[ \t]+$  →  (empty)"#),
                        ("Markdown Links", #"\[([^\]]+)\]\(([^)]+)\)"#),
                        ("Open Checkboxes", #"^\s*[-*]\s+\[ \]\s+"#)
                    ]
                )
            ]
        ),
        iOSHelpChapter(
            id: "ipad-shortcuts",
            title: "iPadOS Shortcuts",
            shortTitle: "Shortcuts",
            systemImage: "keyboard",
            summary: "All hardware keyboard shortcuts are surfaced directly in the iPadOS top menu bar.",
            sections: [
                iOSHelpSection(
                    id: "ipad-menubar-tip",
                    heading: "Opening the iPadOS 26+ Top Menu Bar",
                    bullets: [
                        "Starting with iPadOS 26, Apple replaced the legacy hold-⌘ overlay with the macOS-style top menu bar.",
                        "Press Globe + M (fn + M), move your pointer to the top edge, or swipe down from the top-center edge to inspect every menu and keyboard shortcut."
                    ]
                ),
                iOSHelpSection(
                    id: "ipad-shortcuts-table",
                    heading: "Essential Shortcuts",
                    codeExamples: [
                        ("Title H1 / H2 / H3", "⇧⌘T · ⇧⌘H · ⇧⌘J"),
                        ("Bold / Italic / Link", "⌘B · ⌘I · ⌘K"),
                        ("Checklist / Toggle", "⇧⌘L · ⇧⌘U"),
                        ("Find / Find & Replace", "⌘F · ⌥⌘F"),
                        ("Editor / Split / Preview", "⌃⌘1 · ⌃⌘2 · ⌃⌘3"),
                        ("Toggle Fold / Unfold All", "⌃⌥F · ⌥⇧⌘→"),
                        ("Frontmatter / XML / Clean Up", "⌃⌥⌘Y · ⌃⌘X · ⌃⇧⌘M"),
                        ("Save As… / Help", "⇧⌘S · ⌘?")
                    ]
                )
            ]
        )
    ]
}

/// Compact bilingual offline Help sheet for iPhone and iPadOS.
struct iOSHelpSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private let chapters: [iOSHelpChapter]
    @State private var selectedChapterID: String

    init(locale: AppLocale = .current) {
        let resolvedChapters = iOSHelpContentCatalog.chapters(for: locale)
        self.chapters = resolvedChapters
        self._selectedChapterID = State(initialValue: resolvedChapters.first?.id ?? "markdown-syntax")
    }

    private var selectedChapter: iOSHelpChapter {
        chapters.first { $0.id == selectedChapterID } ?? chapters[0]
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                chapterBar
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(selectedChapter.title, systemImage: selectedChapter.systemImage)
                                .font(.title3.weight(.semibold))
                                .accessibilityIdentifier("iosHelpSelectedChapterTitle")
                            Text(selectedChapter.summary)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        ForEach(selectedChapter.sections) { section in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(section.heading)
                                    .font(.headline)

                                ForEach(Array(section.bullets.enumerated()), id: \.offset) { _, bullet in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text("•")
                                            .foregroundStyle(.secondary)
                                        Text(bullet)
                                            .font(.subheadline)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }

                                if !section.codeExamples.isEmpty {
                                    VStack(spacing: 6) {
                                        ForEach(Array(section.codeExamples.enumerated()), id: \.offset) { _, pair in
                                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                                Text(pair.label)
                                                    .font(.footnote.weight(.medium))
                                                    .foregroundStyle(.secondary)
                                                Spacer(minLength: 8)
                                                Text(pair.value)
                                                    .font(.footnote.monospaced())
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 3)
                                                    .background(
                                                        RoundedRectangle(cornerRadius: 6)
                                                            .fill(Color(uiColor: .tertiarySystemFill))
                                                    )
                                            }
                                        }
                                    }
                                    .padding(.top, 2)
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(Color(uiColor: .secondarySystemBackground))
                            )
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(iOSL10n.string("help.sheet.title"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(iOSL10n.string("help.sheet.close")) {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("iosHelpCloseButton")
                }
            }
        }
        .accessibilityIdentifier("iosHelpSheetView")
    }

    @ViewBuilder
    private var chapterBar: some View {
        if horizontalSizeClass == .compact {
            // On compact iPhone, show all 5 chapters across two clean rows so no chapter
            // (especially iPadOS Shortcuts) is hidden off-screen in a clipped horizontal strip.
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(chapters.prefix(3)) { chapter in
                        chapterPill(for: chapter)
                    }
                }
                HStack(spacing: 8) {
                    ForEach(chapters.dropFirst(3)) { chapter in
                        chapterPill(for: chapter)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(.bar)
        } else {
            HStack(spacing: 8) {
                ForEach(chapters) { chapter in
                    chapterPill(for: chapter)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.bar)
        }
    }

    private func chapterPill(for chapter: iOSHelpChapter) -> some View {
        let isSelected = chapter.id == selectedChapterID
        return Button {
            selectedChapterID = chapter.id
        } label: {
            Label(chapter.shortTitle, systemImage: chapter.systemImage)
                .font(.caption.weight(isSelected ? .semibold : .medium))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(isSelected ? Color.accentColor.opacity(0.18) : Color(uiColor: .secondarySystemBackground))
                )
                .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("iosHelpChapter_\(chapter.id)")
    }
}

/// Fallback presenter allowing the iPadOS `Help` menu bar command (`CommandGroup(replacing: .help)`)
/// to open `iOSHelpSheetView` even when triggered from the DocumentGroup browser with no document open.
@MainActor
enum iOSHelpModalPresenter {
    private static weak var presentedHostingController: UIViewController?

    static func presentStandaloneHelpSheet() {
        if let existing = presentedHostingController, existing.presentingViewController != nil {
            return
        }
        guard let presenter = findTopmostPresenter() else { return }
        let hosting = UIHostingController(rootView: iOSHelpSheetView())
        hosting.modalPresentationStyle = .formSheet
        presentedHostingController = hosting
        presenter.present(hosting, animated: true)
    }

    private static func findTopmostPresenter() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
        let root = scenes.first?.windows.first(where: \.isKeyWindow)?.rootViewController
            ?? scenes.first?.windows.first?.rootViewController
        guard var current = root else { return nil }
        while let next = current.presentedViewController, !next.isBeingDismissed {
            current = next
        }
        return current
    }
}
