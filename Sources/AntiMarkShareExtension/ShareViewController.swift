import AppKit
import DocumentIO
import Foundation

/// Direct 1-click macOS Share Extension controller (`com.apple.share-services`).
/// Extracts shared text, Markdown, HTML/RTF, Web URLs, or file URLs, writes a structured
/// handoff envelope inside the extension's sandbox temp folder, launches `antimark://share?...`,
/// and immediately completes without an intermediate confirmation dialog.
@MainActor
final class ShareViewController: NSViewController {
    private var hasStartedHandoff = false
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let closeButton = NSButton(title: "", target: nil, action: nil)

    override func loadView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 96))

        statusLabel.font = .systemFont(ofSize: 13)
        statusLabel.alignment = .center
        statusLabel.stringValue = localized("shareExtension.sending")
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        closeButton.title = localized("shareExtension.close")
        closeButton.bezelStyle = .rounded
        closeButton.target = self
        closeButton.action = #selector(closeExtension)
        closeButton.isHidden = true
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(statusLabel)
        container.addSubview(closeButton)

        NSLayoutConstraint.activate([
            statusLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            statusLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            statusLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 18),

            closeButton.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 12),
            closeButton.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            closeButton.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -12)
        ])

        self.view = container
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        guard !hasStartedHandoff else { return }
        hasStartedHandoff = true
        performImmediateHandoff()
    }

    private func performImmediateHandoff() {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let store = ShareHandoffStore()

        Task { @MainActor in
            do {
                guard let payload = try await ShareExtensionPayloadExtractor.extractPayload(
                    from: items,
                    stagingStore: store
                ) else {
                    showFailure(localized("shareExtension.error.empty"))
                    return
                }

                let payloadFileURL = try store.writePayload(payload)
                guard let handoffURL = store.makeHandoffURL(for: payloadFileURL) else {
                    showFailure(localized("shareExtension.error.openFailed"))
                    return
                }

                let opened = NSWorkspace.shared.open(handoffURL)
                guard opened else {
                    showFailure(localized("shareExtension.error.openFailed"))
                    return
                }

                extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
            } catch {
                showFailure(error.localizedDescription)
            }
        }
    }

    private func showFailure(_ message: String) {
        statusLabel.stringValue = message
        closeButton.isHidden = false
    }

    @objc private func closeExtension() {
        let error = NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
        extensionContext?.cancelRequest(withError: error)
    }

    private func localized(_ key: String) -> String {
        NSLocalizedString(key, tableName: "Localizable", bundle: Bundle(for: ShareViewController.self), value: key, comment: "")
    }
}
