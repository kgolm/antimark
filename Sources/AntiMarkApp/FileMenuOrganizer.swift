import AppKit

/// Reorganizes macOS `DocumentGroup`'s File menu so AntiMark's custom **Save As…**
/// (with optional `Attachments/` folder copy) sits directly below **Save** with `⇧⌘S`,
/// while keeping **Duplicate** accessible directly underneath with `⌥⇧⌘S`.
@MainActor
final class FileMenuOrganizer: NSObject {
    static let shared = FileMenuOrganizer()
    static let customSaveAsTitle = "Save As…"

    private var isInstalled = false

    func install() {
        guard !isInstalled else { return }
        isInstalled = true

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleMenuOrWindowEvent(_:)),
            name: NSMenu.didBeginTrackingNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleMenuOrWindowEvent(_:)),
            name: NSWindow.didBecomeKeyNotification,
            object: nil
        )

        DispatchQueue.main.async { [weak self] in
            self?.organizeMainFileMenu()
        }
    }

    @objc private func handleMenuOrWindowEvent(_ notification: Notification) {
        if let menu = notification.object as? NSMenu {
            if Self.isFileMenu(menu) {
                Self.organize(fileMenu: menu)
            }
        } else {
            organizeMainFileMenu()
        }
    }

    func organizeMainFileMenu() {
        guard let mainMenu = NSApp.mainMenu else { return }
        for item in mainMenu.items {
            if let submenu = item.submenu, Self.isFileMenu(submenu) {
                Self.organize(fileMenu: submenu)
                return
            }
        }
    }

    static func isFileMenu(_ menu: NSMenu) -> Bool {
        menu.items.contains { $0.action == #selector(NSDocument.save(_:)) }
    }

    /// Idempotently places AntiMark's custom `Save As…` item (`⇧⌘S`) immediately after `Save` (`⌘S`),
    /// removes AppKit's hidden alternate `saveDocumentAs:` item, and assigns `⌥⇧⌘S` to `Duplicate`.
    static func organize(fileMenu: NSMenu) {
        let saveSelector = #selector(NSDocument.save(_:))
        let saveAsSelector = #selector(NSDocument.saveAs(_:))
        let duplicateSelector = #selector(NSDocument.duplicate(_:))

        // 1. Remove AppKit's built-in hidden alternate "Save As…" item so it cannot steal shortcuts
        let builtInSaveAsItems = fileMenu.items.filter { item in
            item.action == saveAsSelector || (item.isAlternate && item.title == customSaveAsTitle)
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
            duplicateItem.keyEquivalent = "s"
            duplicateItem.keyEquivalentModifierMask = [.command, .shift, .option]
        }

        guard let customSaveAsIndex = fileMenu.items.firstIndex(where: {
            $0.title == customSaveAsTitle && $0.action != saveAsSelector
        }) else {
            return
        }

        let customSaveAsItem = fileMenu.items[customSaveAsIndex]
        customSaveAsItem.isAlternate = false
        customSaveAsItem.keyEquivalent = "s"
        customSaveAsItem.keyEquivalentModifierMask = [.command, .shift]

        let targetIndex = saveIndex + 1
        if customSaveAsIndex != targetIndex {
            fileMenu.removeItem(at: customSaveAsIndex)
            let adjustedTarget = customSaveAsIndex < targetIndex ? targetIndex - 1 : targetIndex
            fileMenu.insertItem(customSaveAsItem, at: adjustedTarget)
        }

        // 3. Clean up any consecutive separators created by moving the item
        collapseDuplicateSeparators(in: fileMenu)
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
    func applicationDidFinishLaunching(_ notification: Notification) {
        FileMenuOrganizer.shared.install()
    }
}
