import Foundation

/// Pure UTF-16 offset <-> 1-based line number mapping used for synchronized scrolling
/// between `NSTextView` and DOM `[data-line]` anchors in `WKWebView`.
public enum MarkdownLineMapper {
    /// Returns the 1-based line number containing `utf16Offset` in `text`.
    public static func lineNumber(atUTF16Offset utf16Offset: Int, in text: String) -> Int {
        guard !text.isEmpty, utf16Offset > 0 else { return 1 }
        let utf16 = text.utf16
        let limit = min(utf16Offset, utf16.count)
        var line = 1
        var count = 0
        for codeUnit in utf16 {
            if count >= limit { break }
            if codeUnit == 0x000A { // '\n'
                line += 1
            }
            count += 1
        }
        return line
    }

    /// Returns the total number of lines (minimum 1) in `text`.
    public static func totalLineCount(in text: String) -> Int {
        guard !text.isEmpty else { return 1 }
        var lines = 1
        for codeUnit in text.utf16 where codeUnit == 0x000A {
            lines += 1
        }
        return lines
    }
}
