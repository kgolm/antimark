import AppKit
import DocumentIO

/// Forwarding `NSMenuDelegate` proxy on macOS `DocumentGroup`'s **File** menu.
/// Ensures AntiMark's custom **Save As…** (`⇧⌘S`, with optional `Attachments/` copy)
/// ALWAYS sits directly below **Save** (`⌘S`) and **Duplicate** sits directly below it (`⌥⇧⌘S`),
/// even after SwiftUI or `NSDocumentController` dynamically updates the File menu.
@MainActor
final class FileMenuOrganizer: NSObject, NSMenuDelegate {
    static let shared = FileMenuOrganizer()
    static var customSaveAsTitle: String { L10n.string("menu.file.saveAs") }

    private var isInstalled = false
    private weak var observedFileMenu: NSMenu?
    private weak var originalDelegate: (any NSMenuDelegate)?

    func install() {
        guard !isInstalled else { return }
        isInstalled = true

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLifecycleEvent(_:)),
            name: NSMenu.didBeginTrackingNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLifecycleEvent(_:)),
            name: NSWindow.didBecomeKeyNotification,
            object: nil
        )

        attachAndOrganizeMainFileMenu()
        DispatchQueue.main.async { [weak self] in
            self?.attachAndOrganizeMainFileMenu()
        }
    }

    @objc private func handleLifecycleEvent(_ notification: Notification) {
        if let menu = notification.object as? NSMenu, Self.isFileMenu(menu) {
            attachDelegateIfNeeded(to: menu)
            Self.organize(fileMenu: menu)
        } else {
            attachAndOrganizeMainFileMenu()
        }
    }

    func attachAndOrganizeMainFileMenu() {
        guard let mainMenu = NSApp.mainMenu else { return }
        for item in mainMenu.items {
            if let submenu = item.submenu, Self.isFileMenu(submenu) {
                attachDelegateIfNeeded(to: submenu)
                Self.organize(fileMenu: submenu)
                return
            }
        }
    }

    private func attachDelegateIfNeeded(to fileMenu: NSMenu) {
        observedFileMenu = fileMenu
        if fileMenu.delegate !== self {
            originalDelegate = fileMenu.delegate
            fileMenu.delegate = self
        }
    }

    // MARK: - Forwarding NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        originalDelegate?.menuNeedsUpdate?(menu)
        if Self.isFileMenu(menu) {
            Self.organize(fileMenu: menu)
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        originalDelegate?.menuWillOpen?(menu)
        if Self.isFileMenu(menu) {
            Self.organize(fileMenu: menu)
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        originalDelegate?.menuDidClose?(menu)
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        originalDelegate?.menu?(menu, willHighlight: item)
    }

    func menuHasKeyEquivalent(
        _ menu: NSMenu,
        for event: NSEvent,
        target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
        action: UnsafeMutablePointer<Selector?>
    ) -> Bool {
        if Self.isFileMenu(menu) {
            originalDelegate?.menuNeedsUpdate?(menu)
            Self.organize(fileMenu: menu)
        }
        if let forward = originalDelegate?.menuHasKeyEquivalent {
            return forward(menu, event, target, action)
        }
        return false
    }

    // MARK: - Menu Organization

    static func isFileMenu(_ menu: NSMenu) -> Bool {
        menu.items.contains { $0.action == #selector(NSDocument.save(_:)) }
    }

    /// Idempotently places AntiMark's custom `Save As…` item (`⇧⌘S`) immediately after `Save` (`⌘S`),
    /// removes AppKit's built-in `saveDocumentAs:` item, and keeps `Duplicate` directly below it (`⌥⇧⌘S`).
    static func organize(fileMenu: NSMenu) {
        let saveSelector = #selector(NSDocument.save(_:))
        let saveAsSelector = #selector(NSDocument.saveAs(_:))
        let duplicateSelector = #selector(NSDocument.duplicate(_:))

        // 1. Remove AppKit's built-in `saveDocumentAs:` item (whether visible or hidden alternate)
        let builtInSaveAsItems = fileMenu.items.filter { item in
            item.action == saveAsSelector || (item.isAlternate && isSaveAsTitle(item.title))
        }
        for item in builtInSaveAsItems {
            fileMenu.removeItem(item)
        }

        // 2. Locate Save, Duplicate, and AntiMark's custom Save As… item
        guard let saveIndex = fileMenu.items.firstIndex(where: { $0.action == saveSelector }) else {
            return
        }

        if let duplicateItem = fileMenu.items.first(where: { $0.action == duplicateSelector }) {
            duplicateItem.isAlternate = false
            duplicateItem.isHidden = false
            duplicateItem.keyEquivalent = "s"
            duplicateItem.keyEquivalentModifierMask = [.command, .shift, .option]
        }

        guard let customSaveAsIndex = fileMenu.items.firstIndex(where: {
            isSaveAsTitle($0.title) && $0.action != saveAsSelector
        }) else {
            return
        }

        let customSaveAsItem = fileMenu.items[customSaveAsIndex]
        customSaveAsItem.isAlternate = false
        customSaveAsItem.isHidden = false
        customSaveAsItem.keyEquivalent = "s"
        customSaveAsItem.keyEquivalentModifierMask = [.command, .shift]

        let targetIndex = saveIndex + 1
        if customSaveAsIndex != targetIndex {
            fileMenu.removeItem(at: customSaveAsIndex)
            let adjustedTarget = customSaveAsIndex < targetIndex ? targetIndex - 1 : targetIndex
            fileMenu.insertItem(customSaveAsItem, at: adjustedTarget)
        }

        // 3. Clean up any consecutive separators left behind after moving Save As…
        collapseDuplicateSeparators(in: fileMenu)
    }

    private static func isSaveAsTitle(_ title: String) -> Bool {
        let knownTitles: Set<String> = [
            customSaveAsTitle,
            "Save As…",
            "Save As...",
            "Sichern unter…",
            "Sichern unter..."
        ]
        return knownTitles.contains(title)
    }

    private static func collapseDuplicateSeparators(in menu: NSMenu) {
        var index = menu.items.count - 1
        while index > 0 {
            if menu.items[index].isSeparatorItem && menu.items[index - 1].isSeparatorItem {
                menu.removeItem(at: index)
            }
            index -= 1
        }
    }
}

final class AntiMarkAppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Intercept `antimark://` custom URL Apple Events directly before SwiftUI DocumentGroup
        // can swallow or misroute them as unsupported document URLs (works even with 0 open windows).
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        FileMenuOrganizer.shared.install()
        ShareHandoffStore().purgeStaleFiles()
        OutgoingShareStagingStore().purgeStaleSessions()
    }

    @MainActor
    @objc private func handleGetURLEvent(
        _ event: NSAppleEventDescriptor,
        withReplyEvent replyEvent: NSAppleEventDescriptor
    ) {
        guard let urlString = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: urlString),
              url.scheme?.lowercased() == ShareHandoffStore.urlScheme
        else {
            return
        }
        ShareHandoffCoordinator.shared.handleIncomingURL(url)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.scheme?.lowercased() == ShareHandoffStore.urlScheme {
                ShareHandoffCoordinator.shared.handleIncomingURL(url)
            } else if url.isFileURL {
                NSDocumentController.shared.openDocument(
                    withContentsOf: url,
                    display: true
                ) { _, _, _ in }
            }
        }
    }
}
