import DocumentIO
import Foundation
import os
import UIKit

/// Direct 1-tap iOS/iPadOS Share Extension controller (`com.apple.share-services`).
/// Extracts shared text, Markdown, HTML, Web URLs, `.md`/`.txt` files, or `.pdf` payloads,
/// stages them inside the shared App Group (`group.de.antimark.shared`), opens `AntiMarkiOS`
/// via `antimark://share?file=...`, and presents localized EN/DE feedback on errors.
@MainActor
final class iOSShareViewController: UIViewController {
    private static let logger = Logger(subsystem: "de.antimark.ios", category: "ShareExtension")

    private var hasStartedHandoff = false
    private let activityIndicator = UIActivityIndicatorView(style: .medium)
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let closeButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        activityIndicator.startAnimating()

        iconView.image = UIImage(systemName: "exclamationmark.triangle.fill")
        iconView.tintColor = .systemOrange
        iconView.contentMode = .scaleAspectFit
        iconView.isHidden = true
        iconView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0
        titleLabel.text = localized("shareExtension.sending")

        detailLabel.font = .preferredFont(forTextStyle: .footnote)
        detailLabel.textColor = .secondaryLabel
        detailLabel.textAlignment = .center
        detailLabel.numberOfLines = 0
        detailLabel.isHidden = true

        var closeConfig = UIButton.Configuration.borderedProminent()
        closeConfig.title = localized("shareExtension.close")
        closeButton.configuration = closeConfig
        closeButton.isHidden = true
        closeButton.addAction(UIAction { [weak self] _ in
            self?.closeExtension()
        }, for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [activityIndicator, iconView, titleLabel, detailLabel, closeButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 32),
            iconView.heightAnchor.constraint(equalToConstant: 32),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor)
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasStartedHandoff else { return }
        hasStartedHandoff = true
        performImmediateHandoff()
    }

    private enum HandoffUIError: LocalizedError {
        case openHostAppFailed(String)

        var errorDescription: String? {
            switch self {
            case .openHostAppFailed(let message):
                return message
            }
        }
    }

    private func performImmediateHandoff() {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []

        Task { @MainActor in
            let store: ShareHandoffStore
            do {
                store = try ShareHandoffStore.requireAppGroup()
            } catch {
                Self.logger.error("iOS share handoff aborted: shared App Group container unavailable: \(error.localizedDescription, privacy: .public)")
                showFailure(
                    title: localized("shareExtension.error.appGroupTitle"),
                    detail: localized("shareExtension.error.appGroupDetail")
                )
                return
            }

            do {
                guard let payload = try await iOSShareExtensionPayloadExtractor.extractPayload(
                    from: items,
                    stagingStore: store
                ) else {
                    let types = iOSShareExtensionPayloadExtractor.registeredTypeIdentifiers(in: items)
                    let detail = types.isEmpty
                        ? localized("shareExtension.error.emptyDetail")
                        : String(format: localized("shareExtension.error.unsupportedTypes.format"), types.joined(separator: ", "))
                    Self.logger.error("iOS share handoff aborted (no supported payload): \(detail, privacy: .public)")
                    showFailure(title: localized("shareExtension.error.empty"), detail: detail)
                    return
                }

                try await iOSShareExtensionPayloadExtractor.writeAndDeliverPayload(
                    payload,
                    stagingStore: store
                ) { [weak self] handoffURL in
                    guard let self else { return }
                    try await self.openHostApp(with: handoffURL)
                }

                Self.logger.debug(
                    "iOS share handoff delivered to AntiMark: kind=\(payload.kind.rawValue, privacy: .public) filename=\(payload.originalFilename ?? "nil", privacy: .public) textChars=\(payload.text?.count ?? -1, privacy: .public)"
                )
                extensionContext?.completeRequest(returningItems: nil)
            } catch {
                Self.logger.error("iOS share handoff failed: \(error.localizedDescription, privacy: .public)")
                showFailure(
                    title: localized("shareExtension.error.openFailed"),
                    detail: error.localizedDescription
                )
            }
        }
    }

    private func openHostApp(with url: URL) async throws {
        // Walk the responder chain to locate UIApplication (standard iOS Share Extension handoff pattern)
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                let opened = await application.open(url)
                Self.logger.debug(
                    "openHostApp via UIApplication host=\(url.host ?? "nil", privacy: .public) opened=\(opened, privacy: .public)"
                )
                if opened { return }
                break
            }
            responder = current.next
        }
        Self.logger.debug("openHostApp UIApplication not found or open returned false; trying extensionContext")

        // Fallback via NSExtensionContext.open
        let openedViaContext: Bool = await withCheckedContinuation { continuation in
            if let extensionContext {
                extensionContext.open(url) { success in
                    continuation.resume(returning: success)
                }
            } else {
                continuation.resume(returning: false)
            }
        }
        Self.logger.debug(
            "openHostApp via extensionContext host=\(url.host ?? "nil", privacy: .public) opened=\(openedViaContext, privacy: .public)"
        )
        guard openedViaContext else {
            throw HandoffUIError.openHostAppFailed(localized("shareExtension.error.openFailedDetail"))
        }
    }

    private func showFailure(title: String, detail: String) {
        activityIndicator.stopAnimating()
        activityIndicator.isHidden = true
        iconView.isHidden = false
        titleLabel.text = title
        detailLabel.text = detail
        detailLabel.isHidden = detail.isEmpty
        closeButton.isHidden = false
    }

    private func closeExtension() {
        let error = NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
        extensionContext?.cancelRequest(withError: error)
    }

    private func localized(_ key: String) -> String {
        NSLocalizedString(key, tableName: "Localizable", bundle: Bundle(for: iOSShareViewController.self), value: key, comment: "")
    }
}
