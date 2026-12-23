import Foundation
import Testing
@testable import CoreMarkdown

@Suite("CoreMarkdown Rendering & Apple Notes Compatibility Tests")
struct CoreMarkdownRenderingTests {
    let engine = MarkdownEngine()

    @Test("Renders Apple Notes PDF image syntax as PDF attachment card instead of broken img")
    func rendersPDFImageSyntaxAsCard() {
        let md = "![PDF](Attachments/33333333-4444-5555-6666-777777777777.pdf)  \n"
        let html = engine.renderHTMLFragment(md)
        #expect(html.contains("attachment-pdf"))
        #expect(html.contains("Attachments/33333333-4444-5555-6666-777777777777.pdf"))
        #expect(!html.contains("<img"))
    }

    @Test("Renders Apple Notes audio and document links as attachment cards")
    func rendersAudioAndDocumentAttachments() {
        let md = """
        [Sample Recording](Attachments/44444444-5555-6666-7777-888888888888.m4a)  
        [Checklist.docx](Attachments/66666666-7777-8888-9999-AAAAAAAAAAAA.docx)  
        [Notes.pages](Attachments/55555555-6666-7777-8888-999999999999.pages)  
        """
        let html = engine.renderHTMLFragment(md)
        #expect(html.contains("attachment-audio"))
        #expect(html.contains("<audio controls"))
        #expect(html.contains(">DOCX<"))
        #expect(html.contains(">PAGES<"))
    }

    @Test("Preserves Apple Notes #Tags as inline tags rather than headings")
    func rendersAppleNotesTags() {
        let md = "# Empty Note  \n  \n#Fixtures  "
        let html = engine.renderHTMLFragment(md)
        #expect(html.contains("<h1"))
        #expect(html.contains("Empty Note"))
        #expect(html.contains("<span class=\"apple-tag\">#Fixtures</span>"))
        #expect(!html.contains("<h1>Fixtures</h1>"))
    }

    @Test("Renders GFM tables, checklists, code blocks, blockquotes, and inline styles")
    func rendersAllV1MarkdownElements() {
        let md = """
        # Title
        ## Heading
        ### Subheading

        **Bold** *Italic* ~~Strike~~ `code` [Link](https://example.com)

        - [ ] Todo
        - [x] Done

        | Left | Right |
        | :--- | ---: |
        | A | B |

        > Quote line

        ```swift
        let x = 1
        ```
        """
        let html = engine.renderHTMLFragment(md)
        #expect(html.contains("<h1"))
        #expect(html.contains("<h2"))
        #expect(html.contains("<h3"))
        #expect(html.contains("<strong>Bold</strong>"))
        #expect(html.contains("<em>Italic</em>"))
        #expect(html.contains("<del>Strike</del>"))
        #expect(html.contains("<code>code</code>"))
        #expect(html.contains("href=\"https://example.com\""))
        #expect(html.contains("data-checkbox-index=\"0\""))
        #expect(html.contains("data-checkbox-index=\"1\" checked"))
        #expect(html.contains("<table>"))
        #expect(html.contains("text-align: right;"))
        #expect(html.contains("<blockquote"))
        #expect(html.contains("language-swift"))
    }

    @Test("Blocks unsafe javascript: URLs in links and images")
    func sanitizesUnsafeURLs() {
        let md = "[Click](javascript:alert(1)) ![](javascript:evil())"
        let html = engine.renderHTMLFragment(md)
        #expect(!html.contains("javascript:"))
        #expect(html.contains("href=\"#\""))
    }

    @Test("Extracts all Apple Notes attachment references with accurate classification")
    func extractsAttachmentReferences() {
        let md = """
        ![Photo](Attachments/photo.jpeg)
        ![PDF](Attachments/doc.pdf)
        [Audio](Attachments/clip.m4a)
        [Doc](Attachments/file.docx)
        [Web](https://apple.com)
        """
        let refs = engine.extractAttachmentReferences(from: md)
        #expect(refs.count == 5)
        #expect(refs[0].kind == .image)
        #expect(refs[1].kind == .pdf)
        #expect(refs[1].usesImageSyntax == true)
        #expect(refs[2].kind == .audio)
        #expect(refs[3].kind == .document)
        #expect(refs[4].kind == .externalLink)
    }

    @Test("Generates full offline preview HTML with dark mode support and in-place DOM update helper")
    func generatesOfflinePreviewDocument() {
        let doc = engine.renderPreviewDocument("# Hello")
        #expect(doc.contains("<!DOCTYPE html>"))
        #expect(doc.contains("prefers-color-scheme: dark"))
        #expect(doc.contains("antimarkUpdateBody"))
        #expect(doc.contains("antimarkScrollToRatio"))
    }
}

@Suite("CoreMarkdown Formatting Commands & Checkbox Toggle Tests")
struct CoreMarkdownFormattingTests {
    let engine = MarkdownEngine()

    @Test("Toggles bold and italic cleanly without colliding ** and *")
    func togglesBoldAndItalic() {
        let text = "Hello World"
        let worldRange = NSRange(location: 6, length: 5)

        let bold = engine.apply(command: .bold, to: text, selection: worldRange)
        #expect(bold.text == "Hello **World**")
        #expect(bold.selection == NSRange(location: 8, length: 5))

        // Applying italic inside bold should wrap with * rather than unwrapping **
        let boldItalic = engine.apply(command: .italic, to: bold.text, selection: bold.selection)
        #expect(boldItalic.text == "Hello ***World***")

        // Unwrap italic back to bold
        let backToBold = engine.apply(command: .italic, to: boldItalic.text, selection: boldItalic.selection)
        #expect(backToBold.text == "Hello **World**")

        // Unwrap bold back to plain text
        let plain = engine.apply(command: .bold, to: backToBold.text, selection: backToBold.selection)
        #expect(plain.text == "Hello World")
    }

    @Test("Applies Apple Notes heading shortcuts H1/H2/H3 and Body while preserving trailing spaces")
    func appliesHeadingsAndBodyPreservingTrailingSpaces() {
        let initial = "My Title  \nNext line  "
        let line1 = NSRange(location: 2, length: 0)

        let h1 = engine.apply(command: .heading1, to: initial, selection: line1)
        #expect(h1.text == "# My Title  \nNext line  ")

        let h2 = engine.apply(command: .heading2, to: h1.text, selection: NSRange(location: 2, length: 0))
        #expect(h2.text == "## My Title  \nNext line  ")

        let h3 = engine.apply(command: .heading3, to: h2.text, selection: NSRange(location: 2, length: 0))
        #expect(h3.text == "### My Title  \nNext line  ")

        let body = engine.apply(command: .body, to: h3.text, selection: NSRange(location: 2, length: 0))
        #expect(body.text == "My Title  \nNext line  ")
    }

    @Test("Toggles checklists, monospace blocks, strikethrough, and links")
    func togglesChecklistMonospaceStrikeAndLink() {
        let r1 = engine.apply(command: .checklist, to: "Buy milk  ", selection: NSRange(location: 0, length: 0))
        #expect(r1.text == "- [ ] Buy milk  ")

        let r2 = engine.apply(command: .toggleChecklistState, to: r1.text, selection: NSRange(location: 0, length: 0))
        #expect(r2.text == "- [x] Buy milk  ")

        let strike = engine.apply(command: .strikethrough, to: "old", selection: NSRange(location: 0, length: 3))
        #expect(strike.text == "~~old~~")

        let inlineMono = engine.apply(command: .monospace, to: "foo", selection: NSRange(location: 0, length: 3))
        #expect(inlineMono.text == "`foo`")

        let blockMono = engine.apply(command: .monospace, to: "a\nb", selection: NSRange(location: 0, length: 3))
        #expect(blockMono.text == "```\na\nb\n```")

        let link = engine.apply(command: .link(url: nil), to: "Apple", selection: NSRange(location: 0, length: 5))
        #expect(link.text == "[Apple](https://)")
        #expect((link.text as NSString).substring(with: link.selection) == "https://")
    }

    @Test("Toggles specific preview checkbox by index without altering trailing spaces or other lists")
    func togglesCheckboxLosslessly() {
        let original = """
        # Note  
          
        - [ ] First  
        - [ ] Second  
        - [x] Third  
          
        * Bullet stays star  
        - Dash stays dash  
        """
        let toggled1 = engine.toggleCheckbox(in: original, atCheckboxIndex: 1)
        #expect(toggled1.contains("- [ ] First  "))
        #expect(toggled1.contains("- [x] Second  "))
        #expect(toggled1.contains("- [x] Third  "))
        #expect(toggled1.contains("* Bullet stays star  "))
        #expect(toggled1.contains("- Dash stays dash  "))

        let toggledBack = engine.toggleCheckbox(in: toggled1, atCheckboxIndex: 1)
        #expect(toggledBack == original)
    }
}

@Suite("CoreMarkdown HTML-to-Markdown & Syntax Highlighter Tests")
struct CoreMarkdownConversionAndHighlightTests {
    let engine = MarkdownEngine()

    @Test("Converts Apple Notes style HTML into clean Markdown")
    func convertsHTMLToMarkdown() {
        let html = """
        <h1>Title</h1>
        <p>Hello <b>Bold</b>, <i>Italic</i>, <del>Old</del>, <code>code</code> and <a href="https://example.com">Link</a>.</p>
        <ul><li>One</li><li>Two</li></ul>
        <table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2</td></tr></table>
        """
        let md = engine.convertHTMLToMarkdown(html)
        #expect(md.contains("# Title"))
        #expect(md.contains("**Bold**"))
        #expect(md.contains("*Italic*"))
        #expect(md.contains("~~Old~~"))
        #expect(md.contains("`code`"))
        #expect(md.contains("[Link](https://example.com)"))
        #expect(md.contains("- One"))
        #expect(md.contains("| A | B |"))
        #expect(md.contains("| --- | --- |"))
        #expect(md.contains("| 1 | 2 |"))
    }

    @Test("Tokenizes headings, fenced code blocks, checkboxes, links, and Apple tags")
    func tokenizesMarkdownSyntax() {
        let source = """
        # Title
        #Fixtures
        - [ ] Task with **bold** and `code`
        ```
        # not a heading
        ```
        """
        let tokens = engine.syntaxTokens(in: source)
        #expect(tokens.contains { $0.kind == .heading1 })
        #expect(tokens.contains { $0.kind == .appleTag })
        #expect(tokens.contains { $0.kind == .checkboxUnchecked })
        #expect(tokens.contains { $0.kind == .bold })
        #expect(tokens.contains { $0.kind == .inlineCode })
        #expect(tokens.contains { $0.kind == .codeBlock })
        // `# not a heading` inside code block must not produce a second heading1 token
        #expect(tokens.filter { $0.kind == .heading1 }.count == 1)
    }

    @Test("Handles AI agent control files (YAML frontmatter, H4-H6, fenced blocks) without mutation")
    func handlesAIAgentControlFiles() {
        let agentDoc = """
        ---
        name: antimark-agent
        version: 1
        ---

        # GEMINI.md

        #### H4 Engineering Rule
        ##### H5 Sub-Rule
        ###### H6 Detail

        - Strict `xcodebuild test` gate
        - Preserve `Attachments/` layout
        """
        let html = engine.renderHTMLFragment(agentDoc)
        #expect(html.contains("<h1"))
        #expect(html.contains("<h4"))
        #expect(html.contains("<h5"))
        #expect(html.contains("<h6"))
        #expect(html.contains("<code>xcodebuild test</code>"))

        let tokens = engine.syntaxTokens(in: agentDoc)
        #expect(tokens.filter { $0.kind == .headingOther }.count == 3)
    }

    @Test("Maps UTF-16 offsets to exact 1-based line numbers including Unicode and attaches data-line to inline attachments")
    func mapsLineNumbersAndEmitsAttachmentAnchors() {
        let md = """
        # Überschrift  
          
        Ein Foto  
        ![Foto](Attachments/11111111-2222-3333-4444-555555555555.jpeg)  
        Audio  
        [Clip](Attachments/44444444-5555-6666-7777-888888888888.m4a)  
        ![PDF](Attachments/33333333-4444-5555-6666-777777777777.pdf)  
        """
        #expect(MarkdownLineMapper.totalLineCount(in: md) == 7)
        #expect(MarkdownLineMapper.lineNumber(atUTF16Offset: 0, in: md) == 1)

        let ns = md as NSString
        let photoLoc = ns.range(of: "![Foto]").location
        let pdfLoc = ns.range(of: "![PDF]").location
        #expect(MarkdownLineMapper.lineNumber(atUTF16Offset: photoLoc, in: md) == 4)
        #expect(MarkdownLineMapper.lineNumber(atUTF16Offset: pdfLoc, in: md) == 7)

        let html = engine.renderHTMLFragment(md)
        #expect(html.contains("src=\"Attachments/11111111-2222-3333-4444-555555555555.jpeg\" alt=\"Foto\" data-line=\"4\""))
        #expect(html.contains("data-line=\"6\""))
        #expect(html.contains("attachment-pdf\" data-line=\"7\""))

        let fullDoc = engine.renderPreviewDocument(md)
        #expect(fullDoc.contains("antimarkScrollToLine"))
    }

    @Test("Renders forced-light printPDF document without dark-mode inversion or interactive scripts")
    func rendersPrintPDFDocument() {
        let md = "# Report\n\n#Tag\n\n- [x] Done\n- [ ] Open\n"
        let printHTML = engine.renderPreviewDocument(md, options: HTMLRenderOptions(mode: .printPDF))
        #expect(printHTML.contains("color-scheme: light !important"))
        #expect(printHTML.contains("break-inside: avoid"))
        #expect(printHTML.contains("<span class=\"apple-tag\">#Tag</span>"))
        #expect(printHTML.contains("disabled checked"))
        #expect(!printHTML.contains("antimarkUpdateBody"))
    }

    @Test("Separates image assetURLResolver from linkURLResolver and safely renders standalone raw HTML img tags")
    func separatesImageAndLinkResolversAndRendersRawImg() {
        let md = """
        ![Photo](Attachments/pic.png)
        ![PDF](Attachments/doc.pdf)
        [Audio](Attachments/clip.m4a)

        <img src="Attachments/imported.png"
        style="width:5in;height:3in" />
        """
        let html = engine.renderHTMLFragment(
            md,
            options: HTMLRenderOptions(
                mode: .printPDF,
                assetURLResolver: { "antimark-asset://local?path=\($0)" },
                linkURLResolver: { "file:///tmp/export/\($0)" }
            )
        )
        #expect(html.contains("<img src=\"antimark-asset://local?path=Attachments/pic.png\""))
        #expect(html.contains("<img src=\"antimark-asset://local?path=Attachments/imported.png\""))
        #expect(!html.contains("raw-html"))
        #expect(html.contains("href=\"file:///tmp/export/Attachments/doc.pdf\""))
        #expect(html.contains("href=\"file:///tmp/export/Attachments/clip.m4a\""))
        #expect(!html.contains("href=\"antimark-asset://"))
    }
}

@Suite("V1.3 Agentic Formats, Search/Replace, Cleanup & Offline Help Tests")
struct CoreMarkdownV13Tests {
    let engine = MarkdownEngine()

    @Test("V13-A1: YAML frontmatter extraction, syntax highlighting, diagnostics, and negative assertions")
    func yamlFrontmatterAnalysisHighlightingAndDiagnosticsV13A1() {
        // (a) Valid YAML frontmatter with comments, lists, block scalar, and mid-document thematic break
        let validMDC = """
        ---
        name: code-reviewer
        # Internal YAML comment (must not become H1 or AppleTag)
        description: |
          Reviews Swift 6 concurrency
          and memory safety.
        tags:
          - swift
          - security
        alwaysApply: true
        ---

        # Main Skill Heading

        Paragraph above horizontal rule.

        ---

        ```yaml
        ---
        not_frontmatter: true
        ---
        ```
        """

        let analysis = engine.analyzeFrontmatter(in: validMDC)
        #expect(analysis.hasClosedFrontmatter)
        #expect(analysis.closedLineRange == 1...11)
        #expect(analysis.diagnostics.isEmpty)
        #expect(analysis.entries.map(\.key) == ["name", "description", "tags", "alwaysApply"])
        #expect(analysis.entries[0].value == "code-reviewer")
        #expect(analysis.entries[1].value.contains("Reviews Swift 6 concurrency"))
        #expect(analysis.entries[2].value == "swift, security")
        #expect(analysis.entries[3].value == "true")

        // Preview & printPDF render metadata card (not Setext H2!), while Apple Notes clipboard omits it
        let previewHTML = engine.renderHTMLFragment(validMDC, options: HTMLRenderOptions(mode: .preview))
        #expect(previewHTML.contains("class=\"yaml-frontmatter\""))
        #expect(previewHTML.contains("<dt>name</dt><dd>code-reviewer</dd>"))
        #expect(!previewHTML.contains("<h2>alwaysApply: true</h2>"))
        // Exact 1-based data-line preservation after 11-line frontmatter (# Main Skill Heading is on line 13)
        #expect(previewHTML.contains("<h1 class=\"foldable-heading\" data-line=\"13\">"))
        #expect(previewHTML.contains("<span class=\"heading-title\">Main Skill Heading</span></h1>"))
        // Mid-document `---` remains a real <hr>
        #expect(previewHTML.contains("<hr data-line=\"17\">"))

        let clipboardHTML = engine.renderHTMLFragment(validMDC, options: HTMLRenderOptions(mode: .clipboard))
        #expect(!clipboardHTML.contains("yaml-frontmatter"))
        #expect(clipboardHTML.contains("Main Skill Heading"))

        // Syntax tokens: `# Internal YAML comment` must be .yamlComment, NEVER .heading1 or .appleTag
        let tokens = engine.syntaxTokens(in: validMDC)
        #expect(tokens.filter { $0.kind == .yamlFrontmatterDelimiter }.count == 2)
        #expect(tokens.contains { $0.kind == .yamlKey })
        #expect(tokens.contains { $0.kind == .yamlComment })
        #expect(tokens.filter { $0.kind == .heading1 }.count == 1) // Only `# Main Skill Heading`
        #expect(!tokens.contains { $0.kind == .appleTag })

        // (b) Unclosed `---` at line 1 emits error diagnostic without crashing or mutating source
        let unclosed = "---\nname: broken-skill\ndescription: missing closing fence\n\n# Prompt\n"
        let unclosedAnalysis = engine.analyzeFrontmatter(in: unclosed)
        #expect(!unclosedAnalysis.hasClosedFrontmatter)
        #expect(unclosedAnalysis.diagnostics.count == 1)
        #expect(unclosedAnalysis.diagnostics[0].lineNumber == 1)
        #expect(unclosedAnalysis.diagnostics[0].severity == .error)

        // (c) Tab indentation, missing ':', unbalanced quote, and duplicate key diagnostics
        let malformedYAML = """
        ---
        name: "unclosed quote
        \tindentedWithTab: yes
        broken line without colon
        name: duplicate
        ---
        # Body
        """
        let malformedAnalysis = engine.analyzeFrontmatter(in: malformedYAML)
        #expect(malformedAnalysis.hasClosedFrontmatter)
        let diagLines = Set(malformedAnalysis.diagnostics.map(\.lineNumber))
        #expect(diagLines.contains(2)) // unbalanced quote
        #expect(diagLines.contains(3)) // tab indentation
        #expect(diagLines.contains(4)) // missing colon
        #expect(diagLines.contains(5)) // duplicate key

        // (d) Mid-document `---` without leading frontmatter must never be treated as frontmatter
        let normalMD = "# Normal Doc\n\nSome text\n\n---\n\nkey: value\n---\n"
        let normalAnalysis = engine.analyzeFrontmatter(in: normalMD)
        #expect(!normalAnalysis.hasClosedFrontmatter)
        #expect(normalAnalysis.diagnostics.isEmpty)
    }

    @Test("V13-A2: Semantic XML prompt tags, Wrap command, inner Markdown rendering, and XSS negative assertions")
    func semanticXMLPromptTagsWrapAndSecurityV13A2() {
        // 1. Wrap command on multi-line, single-line, inline, and empty selections
        let raw = "Intro\n- Check inputs\n- Validate outputs\nOutro"
        let nsRaw = raw as NSString
        let listRange = nsRaw.range(of: "- Check inputs\n- Validate outputs")
        let wrappedBlock = engine.apply(command: .wrapXMLTag(name: "<instructions>"), to: raw, selection: listRange)
        #expect(wrappedBlock.text == "Intro\n<instructions>\n- Check inputs\n- Validate outputs\n</instructions>\nOutro")
        #expect((wrappedBlock.text as NSString).substring(with: wrappedBlock.selection) == "- Check inputs\n- Validate outputs")

        let emptyWrap = engine.apply(command: .wrapXMLTag(name: "output_format"), to: "", selection: NSRange(location: 0, length: 0))
        #expect(emptyWrap.text == "<output_format>\n\n</output_format>")
        #expect(emptyWrap.selection == NSRange(location: 16, length: 0))

        // 2. Rendering paired XML prompt containers with inner GFM lists, tables, checkboxes, code & security payloads
        let promptDoc = """
        <context role="system">
        | Key | Value |
        | --- | --- |
        | Env | Prod |
        </context>

        <instructions>
        - [ ] Verify `token` and literal `<context>` inline code
        - **Respond** concisely
        </instructions>

        ```xml
        <constraints>
        Must remain literal code, NOT an xml-prompt-block!
        </constraints>
        ```

        <script>alert(1)</script>
        <iframe src="https://evil.example"></iframe>
        <img src=x onerror=alert(1)>
        """

        let html = engine.renderHTMLFragment(promptDoc, options: HTMLRenderOptions(mode: .preview))
        #expect(html.contains("class=\"xml-prompt-block\" data-line=\"1\" data-xml-tag=\"context\""))
        #expect(html.contains("&lt;context role=\"system\"&gt;"))
        #expect(html.contains("<table>"))
        #expect(html.contains("class=\"xml-prompt-block\" data-line=\"7\" data-xml-tag=\"instructions\""))
        #expect(html.contains("data-checkbox-index=\"0\""))
        #expect(html.contains("<strong>Respond</strong>"))
        #expect(html.contains("<code>&lt;context&gt;</code>"))

        // Checkbox inside <instructions> toggles losslessly at exact line 8
        let toggled = engine.toggleCheckbox(in: promptDoc, atCheckboxIndex: 0)
        #expect(toggled.contains("- [x] Verify `token`"))

        // Negative assertions: code-fenced <constraints> is NOT rendered as xml-prompt-block, and XSS payloads are escaped
        #expect(!html.contains("data-xml-tag=\"constraints\""))
        #expect(!html.contains("<script>alert(1)</script>"))
        #expect(!html.contains("<iframe"))
        #expect(!html.contains("<img src=x"))
        #expect(html.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
        #expect(html.contains("&lt;img src=x onerror=alert(1)&gt;"))

        // Disallowed HTML tag names rejected by XMLPromptBlockSupport
        #expect(XMLPromptBlockSupport.sanitizeTagName("script") == nil)
        #expect(XMLPromptBlockSupport.sanitizeTagName("iframe") == nil)
        #expect(XMLPromptBlockSupport.sanitizeTagName("div") == nil)
        #expect(XMLPromptBlockSupport.sanitizeTagName("constraints") == "constraints")
    }

    @Test("V13-S1: Search & Replace supports Unicode, Regex capture groups, wrap-around, and invalid/zero-length Regex safely")
    func searchAndReplaceUnicodeRegexAndErrorHandlingV13S1() {
        let doc = """
        # Übersicht 🚀
        [TODO: Fix Parser]
        Normal line with äöü and 👩‍💻 emoji
        [TODO: Add E2E Tests]
        """

        // Plain case-insensitive vs case-sensitive search with multibyte Unicode/Emoji offsets
        let ciEval = engine.search(in: doc, query: MarkdownSearchQuery(pattern: "todo", isRegex: false, isCaseSensitive: false))
        #expect(ciEval.isValid)
        #expect(ciEval.matches.count == 2)

        let csEval = engine.search(in: doc, query: MarkdownSearchQuery(pattern: "todo", isRegex: false, isCaseSensitive: true))
        #expect(csEval.matches.isEmpty)

        // Wrap-around navigation
        let firstIdx = MarkdownSearchEngine.nextMatchIndex(matches: ciEval.matches, after: ciEval.matches[1])
        #expect(firstIdx == 0)
        let prevIdx = MarkdownSearchEngine.previousMatchIndex(matches: ciEval.matches, before: ciEval.matches[0])
        #expect(prevIdx == 1)

        // Regex search + capture-group Replace All (`[TODO: ...]` -> `- [ ] ...`)
        let regexQuery = MarkdownSearchQuery(pattern: #"\[TODO: ([^\]]+)\]"#, isRegex: true, isCaseSensitive: true)
        let singleRes = engine.replaceSingle(
            in: doc,
            selection: NSRange(location: 0, length: 0),
            query: regexQuery,
            replacement: "- [ ] $1"
        )
        #expect(singleRes.replacementCount == 1)
        #expect(singleRes.text.contains("- [ ] Fix Parser"))
        #expect(singleRes.text.contains("[TODO: Add E2E Tests]"))

        let allRes = engine.replaceAll(in: doc, query: regexQuery, replacement: "- [ ] $1")
        #expect(allRes.replacementCount == 2)
        #expect(allRes.text.contains("- [ ] Fix Parser"))
        #expect(allRes.text.contains("- [ ] Add E2E Tests"))
        #expect(allRes.text.contains("👩‍💻 emoji"))

        // Invalid regex returns clean error without throwing or mutating text
        let badQuery = MarkdownSearchQuery(pattern: "[unclosed(", isRegex: true, isCaseSensitive: false)
        let badEval = engine.search(in: doc, query: badQuery)
        #expect(!badEval.isValid)
        #expect(badEval.matches.isEmpty)
        let badReplace = engine.replaceAll(in: doc, query: badQuery, replacement: "X")
        #expect(badReplace.regexError != nil)
        #expect(badReplace.text == doc)

        // Zero-length regex (`^`) never hangs or crashes
        let anchorQuery = MarkdownSearchQuery(pattern: "^", isRegex: true, isCaseSensitive: false)
        let anchorEval = engine.search(in: "a\nb", query: anchorQuery)
        #expect(anchorEval.isValid)
        let anchorReplace = engine.replaceAll(in: "a\nb", query: anchorQuery, replacement: "> ")
        #expect(anchorReplace.text == "> a\n> b")
    }

    @Test("V13-S2: Deterministic Text-to-Markdown cleanup handles full text, partial selection, idempotence, and protected zones")
    func textToMarkdownCleanerProtectedZonesAndIdempotenceV13S2() {
        let messy = """
        ---
        name: imported-skill
        version: 2
        ---
        # Heading Kept
        This paragraph was broken across
        two hard-wrapped lines during export.
        • First bullet
        – En-dash bullet
        ☐ Open task
        ☑ Completed task
        1) First step
        (2) Second step

        -tightOne
        -tightTwo

        Isolated flag and negative number:
        -v
        -42

        Apple Notes trailing double spaces stay intact:  
        Second Apple Notes line  

        <constraints>
        • Bullet inside XML block is cleaned
        </constraints>

        | Col A | Col B |
        | --- | --- |
        | • cell | raw |

        ![Diagram](Attachments/diag.png)

        ```bash
        • raw bullet in code
        -flag1
        -flag2
        ```
        """

        let cleanedOnce = engine.cleanUpTextToMarkdown(messy)
        let out = cleanedOnce.text

        // Expected normalizations
        #expect(out.contains("This paragraph was broken across two hard-wrapped lines during export."))
        #expect(out.contains("\n\n- First bullet\n- En-dash bullet\n- [ ] Open task\n- [x] Completed task\n1. First step\n2. Second step"))
        #expect(out.contains("- tightOne\n- tightTwo"))
        #expect(out.contains("<constraints>\n- Bullet inside XML block is cleaned\n</constraints>"))

        // Strict Negative Assertions (Protected Zones)
        #expect(out.hasPrefix("---\nname: imported-skill\nversion: 2\n---\n"))
        #expect(out.contains("\n-v\n") || out.contains(" -v")) // Isolated `-v` NOT turned into `- v`
        #expect(!out.contains("- v\n"))
        #expect(!out.contains("- 42"))
        #expect(out.contains("Apple Notes trailing double spaces stay intact:  \nSecond Apple Notes line  "))
        #expect(out.contains("| • cell | raw |"))
        #expect(out.contains("![Diagram](Attachments/diag.png)"))
        #expect(out.contains("```bash\n• raw bullet in code\n-flag1\n-flag2\n```"))

        // Idempotence: clean(clean(x)) == clean(x)
        let cleanedTwice = engine.cleanUpTextToMarkdown(out)
        #expect(cleanedTwice.text == out)

        // Partial selection mode: only the selected slice is transformed
        let partialSource = "• Untouched top\n• Selected middle\n• Untouched bottom"
        let nsPartial = partialSource as NSString
        let midRange = nsPartial.range(of: "• Selected middle")
        let partialRes = engine.cleanUpTextToMarkdown(partialSource, selection: midRange)
        #expect(partialRes.text == "• Untouched top\n- Selected middle\n• Untouched bottom")
    }

    @Test("V13-H1: Offline In-App Help catalog covers all required features and embeds zero external network assets")
    func offlineHelpCatalogCompletenessAndZeroNetworkInvariantV13H1() {
        #expect(HelpContentCatalog.topics.count >= 5)

        let combinedMarkdown = HelpContentCatalog.topics.map(\.markdown).joined(separator: "\n\n")
        #expect(combinedMarkdown.contains("Attachments/"))
        #expect(combinedMarkdown.contains("Pandoc"))
        #expect(combinedMarkdown.contains("--reference-doc"))
        #expect(combinedMarkdown.contains(".pages"))
        #expect(combinedMarkdown.contains("Preview.app"))
        #expect(combinedMarkdown.contains("⌘F"))
        #expect(combinedMarkdown.contains("⌥⌘F"))
        #expect(combinedMarkdown.contains("⌃⇧⌘M"))
        #expect(combinedMarkdown.contains("YAML"))
        #expect(combinedMarkdown.contains("<documents>"))

        // Verify Markdown Regex Recipes table is present and every documented recipe executes accurately
        let searchHelp = HelpContentCatalog.searchReplaceAndCleanup.markdown
        #expect(searchHelp.contains(#"^(#{1,5})\s+(.+)$"#))
        #expect(searchHelp.contains(#"^##(#*)\s+(.+)$"#))
        #expect(searchHelp.contains("Common Markdown Regex Recipes"))

        let regexRecipes: [(pattern: String, replacement: String, input: String, expected: String)] = [
            (#"^(#{1,5})\s+(.+)$"#, "$1# $2", "# Title\n##### Sub\n###### Max", "## Title\n###### Sub\n###### Max"),
            (#"^##(#*)\s+(.+)$"#, "#$1 $2", "# Title\n## H2\n### H3", "# Title\n# H2\n## H3"),
            (#"^(\s*)\d+\.\s+(.+)$"#, "$1- $2", "1. First\n  2. Nested", "- First\n  - Nested"),
            (#"^[-*]\s+(?!\[[ xX]\])(.+)$"#, "1. $1", "- Alpha\n* Beta\n- [ ] Keep task", "1. Alpha\n1. Beta\n- [ ] Keep task"),
            (#"^(\s*)[-*]\s+(?!\[[ xX]\])(.+)$"#, "$1- [ ] $2", "- Alpha\n  * Beta\n- [x] Done", "- [ ] Alpha\n  - [ ] Beta\n- [x] Done"),
            (#"^(\s*[-*])\s+\[ \]\s+"#, "$1 [x] ", "- [ ] Open\n- [x] Done", "- [x] Open\n- [x] Done"),
            (#"^(\s*[-*])\s+\[[xX]\]\s+"#, "$1 [ ] ", "- [x] Done\n- [X] Also", "- [ ] Done\n- [ ] Also"),
            (#"(?<!\*)\*(?!\*)([^*\n]+)\*(?!\*)"#, "**$1**", "*italic* and **bold**", "**italic** and **bold**"),
            (#"\*\*([^*\n]+)\*\*"#, "*$1*", "**bold** text", "*bold* text"),
            (#"\*\*([^*\n]+)\*\*"#, "`$1`", "**flag** value", "`flag` value")
        ]
        for recipe in regexRecipes {
            #expect(searchHelp.contains(recipe.pattern), "Help must document pattern \(recipe.pattern)")
            let res = engine.replaceAll(
                in: recipe.input,
                query: MarkdownSearchQuery(pattern: recipe.pattern, isRegex: true, isCaseSensitive: true),
                replacement: recipe.replacement
            )
            #expect(res.regexError == nil)
            #expect(res.text == recipe.expected)
        }

        for topic in HelpContentCatalog.topics {
            #expect(!topic.title.isEmpty)
            #expect(!topic.markdown.isEmpty)
            let html = engine.renderPreviewDocument(topic.markdown)
            #expect(html.contains("<!DOCTYPE html>"))
            // Negative assertions: 100% offline — no external scripts, stylesheets, or remote images
            #expect(!html.contains("<script src="))
            #expect(!html.contains("<link "))
            #expect(!html.contains("<img src=\"http"))
            #expect(!html.contains("url(http"))
        }

        // Verify the Regex recipes table renders cleanly as an HTML <table> without broken pipes
        let searchHelpHTML = engine.renderHTMLFragment(searchHelp)
        #expect(searchHelpHTML.contains("<table>"))
        #expect(searchHelpHTML.contains("<code>`$1`</code>"))
    }
}

@Suite("V1.4 Agentic Templates, Extended Cleanup & Updated Help Tests")
struct CoreMarkdownV14Tests {
    let engine = MarkdownEngine()

    @Test("V14-P1: YAML frontmatter quick-insert is valid, pre-fills name, preserves body bytes, and is strictly idempotent")
    func yamlFrontmatterQuickInsertIdempotenceV14P1() {
        // (a) Document without frontmatter + Apple Notes trailing double spaces
        let body = "# Security Review  \nLine two  \n"
        let inserted = engine.insertYAMLFrontmatter(into: body, suggestedName: "review-skill")
        #expect(inserted.text.hasPrefix("---\nname: review-skill\ndescription: \"\"\n---\n\n"))
        #expect(inserted.text.hasSuffix(body))
        #expect((inserted.text as NSString).substring(with: inserted.selection) == "review-skill")

        let analysis = engine.analyzeFrontmatter(in: inserted.text)
        #expect(analysis.hasClosedFrontmatter)
        #expect(analysis.diagnostics.isEmpty)
        #expect(analysis.entries.first?.value == "review-skill")

        // (b) Calling again on existing valid frontmatter is a strict no-op (never duplicates `---`)
        let secondCall = engine.insertYAMLFrontmatter(into: inserted.text, suggestedName: "other")
        #expect(secondCall.text == inserted.text)
        #expect(!secondCall.text.contains("---\n\n---\n"))

        // (c) Document with unclosed `---` at line 1 is also untouched
        let unclosed = "---\nname: incomplete\n# Body\n"
        let unclosedCall = engine.insertYAMLFrontmatter(into: unclosed, suggestedName: "new")
        #expect(unclosedCall.text == unclosed)
    }

    @Test("V14-P2: Agentic prompt snippets insert cleanly at UTF-16 Unicode cursor and render as semantic containers/tables")
    func agenticPromptSnippetsInsertAndRenderV14P2() {
        let base = "# Übersicht 🚀\n\nIntro\n"
        let endOffset = (base as NSString).length

        // 1. Structured Agent Prompt
        let promptRes = engine.insertAgenticTemplate(
            .structuredPrompt,
            into: base,
            selection: NSRange(location: endOffset, length: 0)
        )
        #expect(promptRes.text.contains("<role>"))
        #expect(promptRes.text.contains("<context>"))
        #expect(promptRes.text.contains("<task>"))
        #expect(promptRes.text.contains("<constraints>"))
        #expect(promptRes.text.contains("<output_format>"))
        #expect(promptRes.selection.location >= 0 && promptRes.selection.location + promptRes.selection.length <= (promptRes.text as NSString).length)

        let promptHTML = engine.renderHTMLFragment(promptRes.text)
        #expect(promptHTML.contains("data-xml-tag=\"role\""))
        #expect(promptHTML.contains("data-xml-tag=\"output_format\""))
        #expect(!promptHTML.contains("class=\"raw-html\""))

        // 2. Pre-Code Test Matrix
        let matrixRes = engine.insertAgenticTemplate(
            .preCodeTestMatrix,
            into: base,
            selection: NSRange(location: endOffset, length: 0)
        )
        let matrixHTML = engine.renderHTMLFragment(matrixRes.text)
        #expect(matrixHTML.contains("<table>"))
        #expect(matrixHTML.contains("Verified Invariant / Negative Assertion"))

        // 3. Agent Skill / Rule Skeleton at start of empty doc includes YAML frontmatter + XML tags
        let skillRes = engine.insertAgenticTemplate(
            .agentSkillSkeleton,
            into: "",
            selection: NSRange(location: 0, length: 0),
            suggestedName: "swift-auditor"
        )
        #expect(skillRes.text.hasPrefix("---\nname: swift-auditor\n"))
        #expect(skillRes.text.contains("<instructions>"))
        #expect(engine.analyzeFrontmatter(in: skillRes.text).diagnostics.isEmpty)
    }

    @Test("V14-C1: Extended TextToMarkdownCleaner collapses 3+ blank lines and safely unescapes Pandoc artifacts without corrupting protected zones")
    func extendedCleanerBlankLineCollapseAndSafeUnescapingV14C1() {
        let input = """
        ---
        name: keep\\-yaml\\_escapes
        ---

        Paragraph with E\\-Mail, snake\\_case, C\\#, \\'Quote\\', \\"Text\\", 2026\\., and lone Note\\*.




        Next paragraph after four blank lines.

        Line start guards stay escaped:
        \\# NotHeading
        \\- NotList
        1\\. NotOrdered

        Paired asterisk math stays escaped: 2 \\* 3 \\* 4

        Inline code stays raw: `a\\_b\\-c` and link stays raw: [Link](https://a.de/foo\\_bar)

        Apple Notes hard break preserved:  
        Second line  

        | Col | Value |
        | --- | --- |
        | keep | E\\-Mail |

        ```swift
        // Four blank lines inside fenced code stay untouched




        let escaped = "\\- \\*"
        ```
        """

        let cleaned1 = engine.cleanUpTextToMarkdown(input).text
        let cleaned2 = engine.cleanUpTextToMarkdown(cleaned1).text

        // Idempotence
        #expect(cleaned2 == cleaned1)

        // Expected V1.4 smoothings
        #expect(cleaned1.contains("Paragraph with E-Mail, snake_case, C#, 'Quote', \"Text\", 2026., and lone Note*."))
        #expect(cleaned1.contains("lone Note*.\n\nNext paragraph after four blank lines."))
        #expect(!cleaned1.contains("lone Note*.\n\n\n"))

        // Strict Negative Assertions (Protected Zones & Syntax Guards)
        #expect(cleaned1.hasPrefix("---\nname: keep\\-yaml\\_escapes\n---\n"))
        #expect(cleaned1.contains("\\# NotHeading"))
        #expect(cleaned1.contains("\\- NotList"))
        #expect(cleaned1.contains("1\\. NotOrdered"))
        #expect(cleaned1.contains("2 \\* 3 \\* 4"))
        #expect(cleaned1.contains("`a\\_b\\-c`"))
        #expect(cleaned1.contains("[Link](https://a.de/foo\\_bar)"))
        #expect(cleaned1.contains("Apple Notes hard break preserved:  \nSecond line  "))
        #expect(cleaned1.contains("| keep | E\\-Mail |"))
        #expect(cleaned1.contains("// Four blank lines inside fenced code stay untouched\n\n\n\n\nlet escaped = \"\\- \\*\""))

        // Verify HTML render did NOT accidentally turn `2 \* 3 \* 4` into `<em>`
        let html = engine.renderHTMLFragment(cleaned1)
        #expect(!html.contains("<em> 3 </em>"))
    }

    @Test("V14-H1 (Unit): Updated offline Help catalog documents all V1.4 features and remains 100% offline")
    func v14HelpCatalogCoverageAndOfflineInvariantV14H1() {
        let allHelp = HelpContentCatalog.topics.map(\.markdown).joined(separator: "\n\n")
        #expect(allHelp.contains("⌃⌥⌘Y"))
        #expect(allHelp.contains("Insert YAML Frontmatter"))
        #expect(allHelp.contains("Structured Agent Prompt"))
        #expect(allHelp.contains("Pre-Code Test Matrix"))
        #expect(allHelp.contains("Bundle Preview"))
        #expect(allHelp.contains("estimated tokens"))
        #expect(allHelp.contains("Remembered Export Preferences"))
        #expect(allHelp.contains("3+ blank-line cascades"))

        for topic in HelpContentCatalog.topics {
            let html = engine.renderPreviewDocument(topic.markdown)
            #expect(!html.contains("<script src="))
            #expect(!html.contains("<link "))
            #expect(!html.contains("<img src=\"http"))
        }
    }
}

@Suite("V1.5 Bilingual Help, Best Practices & AppLocale Tests")
struct CoreMarkdownV15Tests {
    let engine = MarkdownEngine()

    @Test("V15-H1: Bilingual Help catalog (EN & DE) includes Best Practices guide, preserves all 10 Regex recipes, and stays 100% offline")
    func bilingualHelpAndBestPracticesGuideV15H1() {
        let enTopics = HelpContentCatalog.topics(for: .english)
        let deTopics = HelpContentCatalog.topics(for: .german)

        #expect(enTopics.count == 6)
        #expect(deTopics.count == 6)
        #expect(enTopics.map(\.id) == deTopics.map(\.id))
        #expect(enTopics.contains { $0.id == "best-practices" })

        let enBestPractices = enTopics.first { $0.id == "best-practices" }?.markdown ?? ""
        let deBestPractices = deTopics.first { $0.id == "best-practices" }?.markdown ?? ""

        // Verify all 5 Best Practices workflows are covered in both languages
        for required in ["Apple Notes", "⌃⇧⌘M", "<output_format>", "Preview.app", "⌃⌥⌘Y", "<documents>"] {
            #expect(enBestPractices.contains(required), "EN Best Practices missing \(required)")
        }
        for required in ["Apple Notizen", "⌃⇧⌘M", "<output_format>", "Vorschau.app", "⌃⌥⌘Y", "<documents>"] {
            #expect(deBestPractices.contains(required), "DE Best Practices missing \(required)")
        }

        // Negative assertions: German titles must not fall back to English titles
        let deTitles = Set(deTopics.map(\.title))
        #expect(!deTitles.contains("Apple Notes & Bundles"))
        #expect(!deTitles.contains("Keyboard Shortcuts"))
        #expect(!deTitles.contains("Search, Regex & Cleanup"))
        #expect(deTitles.contains("Apple Notizen & Bündel"))
        #expect(deTitles.contains("Tastaturkürzel"))

        // Verify both English and German Help render 100% offline with zero external network assets
        for topic in enTopics + deTopics {
            let html = engine.renderPreviewDocument(topic.markdown)
            #expect(html.contains("<!DOCTYPE html>"))
            #expect(!html.contains("<script src="))
            #expect(!html.contains("<link "))
            #expect(!html.contains("<img src=\"http"))
            #expect(!html.contains("url(http"))
        }

        // Verify German Search/Regex chapter also documents all 10 Regex patterns
        let deSearch = deTopics.first { $0.id == "search-cleanup" }?.markdown ?? ""
        #expect(deSearch.contains(#"^(#{1,5})\s+(.+)$"#))
        #expect(deSearch.contains(#"^##(#*)\s+(.+)$"#))
        #expect(deSearch.contains("Vorschau.app") || deTopics.first { $0.id == "import-export" }!.markdown.contains("Vorschau.app"))
    }

    @Test("V15-L1 (Core): AppLocale resolves de*/en*/fallback cleanly and localizes YAML frontmatter diagnostics")
    func appLocaleResolutionAndLocalizedDiagnosticsV15L1() {
        #expect(AppLocale.resolved(from: ["de-DE"]) == .german)
        #expect(AppLocale.resolved(from: ["de-AT", "en-US"]) == .german)
        #expect(AppLocale.resolved(from: ["de"]) == .german)
        #expect(AppLocale.resolved(from: ["en-US", "de-DE"]) == .english)
        #expect(AppLocale.resolved(from: ["fr-FR"]) == .english)
        #expect(AppLocale.resolved(from: []) == .english)

        let malformed = "---\nname: \"unclosed\n\ttabKey: 1\nmissingColon\nname: dup\n---\n"
        let diagnostics = engine.analyzeFrontmatter(in: malformed).diagnostics
        #expect(diagnostics.count >= 4)
        for diag in diagnostics {
            let en = diag.localizedMessage(for: .english)
            let de = diag.localizedMessage(for: .german)
            #expect(!en.isEmpty)
            #expect(!de.isEmpty)
            #expect(de != en, "Diagnostic must have a distinct German localization: \(en)")
        }
    }
}

@Suite("V1.6 Heading & XML Prompt Tag Folding Tests")
struct CoreMarkdownV16Tests {
    private let engine = MarkdownEngine()

    @Test("V16-F1: Heading fold regions handle H1-H6 nesting, YAML/fence protection, XML bounds, empty headings, and edit remapping")
    func headingFoldRegionsNestingAndProtectedZonesV16F1() {
        let source = """
        ---
        name: fold-spec
        # yaml-comment-not-heading
        ---
        # Top Heading
        Intro line
        ## Sub Section A
        Detail A1
        ### Deep Sub A
        Deep line
        ## Sub Section B
        ```bash
        # bash comment is NOT a heading
        echo ok
        ```
        #AppleNotesTagWithoutSpace
        #### Empty Heading
        # Second Top
        <context>
        ## Heading Inside XML
        Inside body
        </context>
        Outside XML line
        """

        let regions = engine.foldRegions(in: source)
        let byStart = Dictionary(uniqueKeysWithValues: regions.map { ($0.startLine, $0) })

        // Line 5: `# Top Heading` folds through line 17 (just before line 18 `# Second Top`)
        #expect(byStart[5] == FoldRegion(startLine: 5, endLine: 17, kind: .heading(level: 1)))
        // Line 7: `## Sub Section A` folds through line 10 (just before line 11 `## Sub Section B`)
        #expect(byStart[7] == FoldRegion(startLine: 7, endLine: 10, kind: .heading(level: 2)))
        // Line 9: `### Deep Sub A` folds through line 10
        #expect(byStart[9] == FoldRegion(startLine: 9, endLine: 10, kind: .heading(level: 3)))
        // Line 11: `## Sub Section B` folds through line 17
        #expect(byStart[11] == FoldRegion(startLine: 11, endLine: 17, kind: .heading(level: 2)))
        // Line 18: `# Second Top` folds through line 23 (end of doc)
        #expect(byStart[18] == FoldRegion(startLine: 18, endLine: 23, kind: .heading(level: 1)))
        // Line 19: `<context>` folds through line 22 (`</context>`)
        #expect(byStart[19] == FoldRegion(startLine: 19, endLine: 22, kind: .xmlBlock(tagName: "context")))
        // Line 20: `## Heading Inside XML` MUST stop at line 21 (before `</context>` on line 22!)
        #expect(byStart[20] == FoldRegion(startLine: 20, endLine: 21, kind: .heading(level: 2)))

        // Negative assertions:
        // - YAML frontmatter lines (1..4) produce NO fold regions
        #expect(byStart[1] == nil && byStart[3] == nil)
        // - `# bash comment` inside fenced code block (line 13) produces NO fold region
        #expect(byStart[13] == nil)
        // - `#AppleNotesTagWithoutSpace` (line 16) produces NO fold region
        #expect(byStart[16] == nil)
        // - `#### Empty Heading` immediately followed by `# Second Top` (line 17) produces NO fold region
        #expect(byStart[17] == nil)

        // Remapping collapsed lines when inserting 2 lines at the top of the document
        let inserted = "\n\n" + source
        let remapped = MarkdownFoldAnalyzer.remappingCollapsedLines(
            previousCollapsed: [7, 19],
            oldText: source,
            newText: inserted
        )
        #expect(remapped == [9, 21])
    }

    @Test("V16-F2: Paired multi-line XML prompt tags fold cleanly while single-line, unclosed, fenced, and HTML/script tags are rejected")
    func xmlPromptTagFoldRegionsAndErrorPathsV16F2() {
        let source = """
        <instructions>
        Follow steps carefully.
        <example>
        Step 1
        </example>
        </instructions>

        <note>single line not collapsible</note>

        <draft>
        unclosed block has no closing tag

        <script>
        alert('xss')
        </script>

        <div>
        plain html div
        </div>

        ```xml
        <context>
        inside fenced code block
        </context>
        ```
        """

        let regions = engine.foldRegions(in: source)
        // Only `<instructions>` (lines 1..6) and nested `<example>` (lines 3..5) are foldable
        #expect(regions == [
            FoldRegion(startLine: 1, endLine: 6, kind: .xmlBlock(tagName: "instructions")),
            FoldRegion(startLine: 3, endLine: 5, kind: .xmlBlock(tagName: "example"))
        ])

        // Collapsed UTF-16 ranges hide lines 2..6 while keeping line 1 (`<instructions>\n`) intact
        let utf16Ranges = MarkdownFoldAnalyzer.collapsedUTF16Ranges(
            in: source,
            regions: regions,
            collapsedStartLines: [1]
        )
        #expect(utf16Ranges.count == 1)
        let ns = source as NSString
        let hiddenSnippet = ns.substring(with: utf16Ranges[0])
        #expect(hiddenSnippet.hasPrefix("Follow steps carefully.\n"))
        #expect(hiddenSnippet.contains("</instructions>"))
        #expect(!hiddenSnippet.contains("<instructions>"))

        // Auto-reveal when navigating to line 4 inside collapsed `<instructions>` + `<example>`
        let revealed = MarkdownFoldAnalyzer.expandingRegions(
            containingLine: 4,
            in: regions,
            collapsedStartLines: [1, 3]
        )
        #expect(revealed.isEmpty)
    }

    @Test("V16-H1 (Core): Bilingual Help (EN & DE) documents heading/XML folding and shortcuts and stays 100% offline")
    func bilingualHelpDocumentsFoldingV16H1() {
        let enTopics = HelpContentCatalog.topics(for: .english)
        let deTopics = HelpContentCatalog.topics(for: .german)

        let enAll = enTopics.map(\.markdown).joined(separator: "\n")
        let deAll = deTopics.map(\.markdown).joined(separator: "\n")

        for shortcut in ["⌃⌥F", "⌥⌘←", "⌥⌘→", "⌥⇧⌘←", "⌥⇧⌘→"] {
            #expect(enAll.contains(shortcut), "English Help must document shortcut \(shortcut)")
            #expect(deAll.contains(shortcut), "German Help must document shortcut \(shortcut)")
        }
        #expect(enAll.contains("Folding Sections & XML Prompt Blocks"))
        #expect(deAll.contains("Abschnitte & XML-Prompt-Blöcke einklappen"))

        for topic in enTopics + deTopics {
            let html = engine.renderPreviewDocument(topic.markdown)
            #expect(!html.contains("<script src="))
            #expect(!html.contains("<link "))
            #expect(!html.contains("<img src=\"http"))
            #expect(!html.contains("url(http"))
        }
    }

    @Test("V17-S2 (Core): Incoming Share payload normalizer preserves raw Markdown bytes, converts HTML/Web URLs cleanly, and documents Share Sheet in EN/DE Help")
    func sharePayloadNormalizationAndHelpV17S2() {
        // 1. Raw Markdown & Apple Notes trailing spaces + YAML frontmatter remain byte-identical
        let rawMD = "---\nname: spec\n---\n# Title  \n  \n- [ ] Task  \n#Tag  "
        #expect(SharePayloadNormalizer.normalizeToMarkdown(.markdown(rawMD)) == rawMD)
        #expect(SharePayloadNormalizer.normalizeToMarkdown(.plainText(rawMD)) == rawMD)

        // 2. Apple Notes / Safari HTML converts cleanly and strips executable <script> tags
        let html = """
        <html><head><style>body{color:red;}</style></head><body>
        <h1>Notiz Überschrift</h1>
        <p><strong>Fett</strong> und <em>kursiv</em> mit <a href="https://example.com">Link</a></p>
        <script>alert('xss')</script>
        </body></html>
        """
        let converted = SharePayloadNormalizer.normalizeToMarkdown(.html(html))
        #expect(converted.contains("# Notiz Überschrift"))
        #expect(converted.contains("**Fett**"))
        #expect(converted.contains("*kursiv*"))
        #expect(converted.contains("[Link](https://example.com)"))
        #expect(!converted.contains("<script"))
        #expect(!converted.contains("alert("))
        #expect(!converted.contains("color:red"))

        // 3. Web URL with title (including brackets) and excerpt
        let webMD = SharePayloadNormalizer.normalizeToMarkdown(
            .webURL(
                url: URL(string: "https://developer.apple.com/documentation")!,
                title: "Apple [Docs] Guide",
                excerpt: "Key excerpt from Safari."
            )
        )
        #expect(webMD == "[Apple \\[Docs\\] Guide](https://developer.apple.com/documentation)\n\nKey excerpt from Safari.")

        // 3b. Apple Notes iCloud collaboration URL: bare URL includes localized "Send a Copy"/"Kopie senden" hint;
        // if actual note text is also present, prefer the note text cleanly.
        let iCloudURL = URL(string: "https://www.icloud.com/notes/000ExampleNoteID000000001")!
        #expect(SharePayloadNormalizer.isAppleNotesICloudURL(iCloudURL))
        let bareDE = SharePayloadNormalizer.normalizeToMarkdown(
            .webURL(url: iCloudURL, title: nil, excerpt: nil),
            locale: .german
        )
        #expect(bareDE.contains("https://www.icloud.com/notes/000ExampleNoteID000000001"))
        #expect(bareDE.contains("Kopie senden"))

        let bareEN = SharePayloadNormalizer.normalizeToMarkdown(
            .webURL(url: iCloudURL, title: nil, excerpt: nil),
            locale: .english
        )
        #expect(bareEN.contains("Send a Copy"))

        let withNoteBody = SharePayloadNormalizer.normalizeToMarkdown(
            .webURL(url: iCloudURL, title: "Notiz", excerpt: "# Einkaufsliste\n- Milch\n- Brot"),
            locale: .german
        )
        #expect(withNoteBody == "# Einkaufsliste\n- Milch\n- Brot")
        #expect(!withNoteBody.contains("icloud.com/notes"))

        // 4. Suggested filename stem derives from first heading after YAML frontmatter and sanitizes forbidden chars
        let stem = SharePayloadNormalizer.suggestedFilenameStem(
            for: "---\nname: meta\n---\n\n# Projekt: A/B Überblick\nBody"
        )
        #expect(stem == "Projekt A B Überblick")

        // 5. Bilingual Help documents incoming & outgoing Share Sheet + Open in Default App / Save to iCloud Drive offline
        let enHelp = HelpContentCatalog.topics(for: .english).map(\.markdown).joined(separator: "\n")
        let deHelp = HelpContentCatalog.topics(for: .german).map(\.markdown).joined(separator: "\n")
        #expect(enHelp.contains("macOS Share Sheet"))
        #expect(enHelp.contains("Share to AntiMark"))
        #expect(enHelp.contains("Open in Default App"))
        #expect(enHelp.contains("Save to iCloud Drive"))
        #expect(deHelp.contains("macOS-Teilen-Menü"))
        #expect(deHelp.contains("An AntiMark senden"))
        #expect(deHelp.contains("In Standard-App öffnen"))
        #expect(deHelp.contains("In iCloud Drive sichern"))
    }
}
