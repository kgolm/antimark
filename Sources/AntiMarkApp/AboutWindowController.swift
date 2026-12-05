import AppKit
import CoreMarkdown
import SwiftUI

/// Pure, testable metadata model for AntiMark's About window.
struct AboutPanelModel: Sendable, Equatable {
    static let englishTagline = "A lean, native Markdown editor built for agentic workflows."
    static let defaultCopyright = "© 2026 Kilian Golm"

    let appName: String
    let version: String
    let build: String
    let tagline: String
    let copyright: String

    init(
        appName: String = "AntiMark",
        version: String,
        build: String,
        tagline: String = AboutPanelModel.englishTagline,
        copyright: String = AboutPanelModel.defaultCopyright
    ) {
        self.appName = appName
        self.version = version
        self.build = build
        self.tagline = tagline
        self.copyright = copyright
    }

    static func fromBundle(_ bundle: Bundle = .main) -> AboutPanelModel {
        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? "AntiMark"
        let version = (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.5.0"
        let build = (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "6"
        let copyright = (bundle.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String) ?? defaultCopyright
        return AboutPanelModel(
            appName: name,
            version: version,
            build: build,
            tagline: englishTagline,
            copyright: copyright
        )
    }

    var formattedVersionLine: String {
        L10n.format("about.version.format", version, build)
    }
}

/// Compact native macOS About window displaying AppIcon, Version/Build, English tagline, and copyright.
@MainActor
final class AboutWindowController: NSObject {
    static let shared = AboutWindowController()

    private var window: NSWindow?

    func showAboutWindow() {
        if let existing = window {
            existing.title = L10n.string("about.window.title")
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let model = AboutPanelModel.fromBundle(.main)
        let hostingController = NSHostingController(rootView: AboutWindowView(model: model))

        let aboutWindow = NSWindow(contentViewController: hostingController)
        aboutWindow.title = L10n.string("about.window.title")
        aboutWindow.identifier = NSUserInterfaceItemIdentifier("antiMarkAboutWindow")
        aboutWindow.styleMask = [.titled, .closable]
        aboutWindow.setContentSize(NSSize(width: 390, height: 248))
        aboutWindow.isReleasedWhenClosed = false
        aboutWindow.center()

        self.window = aboutWindow
        aboutWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct AboutWindowView: View {
    let model: AboutPanelModel

    var body: some View {
        VStack(spacing: 10) {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 72, height: 72)
                    .padding(.top, 6)
            }

            Text(model.appName)
                .font(.title2.weight(.bold))
                .accessibilityIdentifier("aboutAppName")

            Text(model.formattedVersionLine)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("aboutVersion")

            Text(model.tagline)
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 18)
                .padding(.top, 2)
                .accessibilityIdentifier("aboutTagline")

            Spacer(minLength: 4)

            Text(model.copyright)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.bottom, 6)
                .accessibilityIdentifier("aboutCopyright")
        }
        .padding(18)
        .frame(width: 390, height: 248)
    }
}
