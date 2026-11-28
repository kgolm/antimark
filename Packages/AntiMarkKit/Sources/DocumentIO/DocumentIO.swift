import Foundation

/// Entry point for filesystem I/O, relative attachment resolution,
/// and pluggable import/export adapters (e.g., future Pandoc support).
public struct DocumentStore: Sendable {
    public init() {}

    /// Reads UTF-8 text from disk without altering line endings or trailing whitespace.
    public func readText(at url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    /// Writes UTF-8 text atomically to disk without reformatting.
    public func writeText(_ text: String, to url: URL) throws {
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
}
