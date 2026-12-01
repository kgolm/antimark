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
