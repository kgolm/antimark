import Foundation
import Markdown

/// Entry point and namespace for AntiMark's Markdown parsing, rendering,
/// editing transformations, and Apple Notes compatibility layer.
public struct MarkdownEngine: Sendable {
    public init() {}

    /// Parses Markdown source into a swift-markdown AST document.
    public func parse(_ source: String) -> Document {
        Document(parsing: source)
    }

    /// Returns a quick structural summary of top-level blocks for verification and diagnostics.
    public func topLevelBlockCount(in source: String) -> Int {
        let document = parse(source)
        return Array(document.children).count
    }
}
