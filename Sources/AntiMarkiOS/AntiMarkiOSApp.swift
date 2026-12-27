import DocumentIO
import SwiftUI

@main
struct AntiMarkiOSApp: App {
    init() {
        // Purge expired outgoing share staging files left over from prior sessions (> 24 h)
        OutgoingShareStagingStore().purgeStaleSessions()
    }

    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument.makeForNewWindow()) { file in
            iOSDocumentEditorView(
                document: file.$document,
                fileURL: file.fileURL
            )
        }
    }
}
