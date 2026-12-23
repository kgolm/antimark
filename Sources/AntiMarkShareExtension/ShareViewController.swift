import AppKit
import DocumentIO
import Foundation
import os

/// Direct 1-click macOS Share Extension controller (`com.apple.share-services`).
/// Extracts shared text, Markdown, HTML/RTF/RTFD, Web URLs, or file URLs, writes a structured
/// handoff envelope inside the extension's sandbox temp folder, awaits `NSWorkspace.shared.open(_:configuration:)`
/// so LaunchServices delivers `antimark://share?...` reliably before completing, and shows a clear
/// localized error view (EN/DE) if any step fails.
@MainActor
final class ShareViewController: NSViewController {
    private static let logger = Logger(subsystem: "de.antimark.app", category: "ShareExtension")

    private var hasStartedHandoff = false
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(wrappingLabelWithString: "")
    private let detailLabel = NSTextField(wrappingLabelWithString: "")
    private let closeButton = NSButton(title: "", target: nil, action: nil)

    override func loadView() {
        preferredContentSize = NSSize(width: 300, height: 96)
        let container = NSView(frame: NSRect(origin: .zero, size: preferredContentSize))

        iconView.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: nil)
        iconView.contentTintColor = .secondaryLabelColor
        iconView.isHidden = true
        iconView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.alignment = .center
        titleLabel.stringValue = localized("shareExtension.sending")
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        detailLabel.font = .systemFont(ofSize: 11)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.alignment = .center
        detailLabel.isHidden = true
        detailLabel.translatesAutoresizingMaskIntoConstraints = false

        closeButton.title = localized("shareExtension.close")
        closeButton.bezelStyle = .rounded
        closeButton.keyEquivalent = "\r"
        closeButton.target = self
        closeButton.action = #selector(closeExtension)
        closeButton.isHidden = true
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [iconView, titleLabel, detailLabel, closeButton])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)

        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 24),
            iconView.heightAnchor.constraint(equalToConstant: 24),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -18),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor)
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
                    let types = ShareExtensionPayloadExtractor.registeredTypeIdentifiers(in: items)
                    let detail = types.isEmpty
                        ? localized("shareExtension.error.emptyDetail")
                        : String(format: localized("shareExtension.error.unsupportedTypes.format"), types.joined(separator: ", "))
                    Self.logger.error("Share handoff aborted (no supported payload): \(detail, privacy: .public)")
                    showFailure(title: localized("shareExtension.error.empty"), detail: detail)
                    return
                }

                let payloadFileURL = try store.writePayload(payload)
                guard let handoffURL = store.makeHandoffURL(for: payloadFileURL) else {
                    Self.logger.error("Failed to construct handoff URL for \(payloadFileURL.path, privacy: .public)")
                    showFailure(
                        title: localized("shareExtension.error.openFailed"),
                        detail: localized("shareExtension.error.invalidHandoffURL")
                    )
                    return
                }

                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                _ = try await NSWorkspace.shared.open(handoffURL, configuration: config)
                Self.logger.info("Handoff delivered to AntiMark: kind=\(payload.kind.rawValue, privacy: .public)")
                extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
            } catch {
                Self.logger.error("Share handoff failed: \(error.localizedDescription, privacy: .public)")
                showFailure(
                    title: localized("shareExtension.error.openFailed"),
                    detail: error.localizedDescription
                )
            }
        }
    }

    private func showFailure(title: String, detail: String) {
        preferredContentSize = NSSize(width: 360, height: 164)
        view.setFrameSize(preferredContentSize)
        iconView.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
        iconView.contentTintColor = .systemOrange
        iconView.isHidden = false
        titleLabel.stringValue = title
        detailLabel.stringValue = detail
        detailLabel.isHidden = detail.isEmpty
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
