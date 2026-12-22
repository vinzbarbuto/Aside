import AppKit
import Carbon.HIToolbox
import Combine
import AsideCore
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let store = MemoStore()
    private let preferences = Preferences()
    private lazy var windows = WindowManager(store: store, preferences: preferences)
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var library: NSWindow?
    private var settings: NSWindow?
    private var subscriptions: Set<AnyCancellable> = []
    private var ready = false
    private var pendingURLs: [URL] = []

    public static func main() {
        let app = NSApplication.shared
        do { try Migration.run() } catch {
            // Starting empty would hide the memos and prevent another attempt.
            Localization.use(Preferences.resolved(Preferences().language))
            let alert = NSAlert(error: error)
            alert.messageText = tr("Couldn't read your memos")
            alert.runModal()
            return
        }
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    // MARK: Life cycle

    public func applicationWillFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(preferences.showInDock ? .regular : .accessory)
        applyLanguage(preferences.language)
    }

    public func applicationDidFinishLaunching(_ n: Notification) {
        do { try store.load() } catch {
            // Without access to the data, stopping is better than risking overwriting it.
            let alert = NSAlert(error: error)
            alert.messageText = tr("Couldn't read your memos")
            alert.runModal()
            return NSApp.terminate(nil)
        }
        setUpStatusItem()
        observePreferences()
        if store.memos.isEmpty && store.loadIssues.damaged.isEmpty && store.loadIssues.newer.isEmpty { createWelcome() }
        store.watchWidget()
        windows.restore()
        ready = true
        if pendingURLs.isEmpty { if !windows.hasWindows { showLibrary(nil) } } else { pendingURLs.forEach(handle) }
        pendingURLs = []
        NSApp.activate()
        reportLoadIssues()
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard ready, !store.flush() else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = tr("Some changes weren't saved")
        alert.informativeText = store.saveError ?? ""
        alert.addButton(withTitle: tr("Stay in Aside"))
        alert.addButton(withTitle: tr("Quit Anyway"))
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }

    public func applicationDidResignActive(_ n: Notification) { store.flush() }
    public func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    public func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    public func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if windows.hasWindows { windows.bringAllToFront() } else { showLibrary(nil) }
        return false
    }

    public func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: tr("New Memo"), action: #selector(newMemo), keyEquivalent: "")
        menu.addItem(withTitle: tr("Library"), action: #selector(showLibrary), keyEquivalent: "")
        return menu
    }

    private func reportLoadIssues() {
        let issues = store.loadIssues
        guard !issues.damaged.isEmpty || !issues.newer.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = tr("Some memos weren't opened")
        var lines: [String] = []
        if !issues.damaged.isEmpty { lines.append(tr("Unreadable files: \(issues.damaged.count). Damaged ones are kept in the “Damaged” folder.")) }
        if !issues.newer.isEmpty { lines.append(tr("Files created by a newer version of Aside, left untouched: \(issues.newer.count).")) }
        alert.informativeText = lines.joined(separator: "\n")
        alert.addButton(withTitle: tr("OK"))
        alert.addButton(withTitle: tr("Show in Finder"))
        if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.open(MemoStorage.defaultRoot) }
    }

    private func createWelcome() {
        let memo = store.create(color: .sand, blocks: [
            Block(.title, tr("Welcome to Aside")),
            Block(.body, tr("Write, tick, forget the rest: it saves itself.")),
            Block(.todo, tr("Click the circle to complete a task"), done: true),
            Block(.todo, tr("Type [] and a space for a new task")),
            Block(.todo, tr("Press the pin to stay on top")),
            Block(.todo, tr("Double-click the top to collapse to a bar")),
        ])
        store.update(memo.id, touch: false) { $0.window.isOpen = true }
    }

    // MARK: Preferences

    private func observePreferences() {
        preferences.$showInDock.dropFirst().removeDuplicates().sink { show in
            NSApp.setActivationPolicy(show ? .regular : .accessory)
            // When the mode changes, macOS takes focus away from the app.
            DispatchQueue.main.async { NSApp.activate() }
        }.store(in: &subscriptions)
        preferences.$hotKeys.removeDuplicates().sink { [weak self] on in
            guard on else { return HotKeys.shared.unregister() }
            HotKeys.shared.register([
                (kVK_ANSI_N, { self?.newMemo(nil) }),
                (kVK_ANSI_M, { self?.togglePopover(nil) }),
            ])
        }.store(in: &subscriptions)
        preferences.$language.dropFirst().removeDuplicates().sink { [weak self] in self?.applyLanguage($0) }.store(in: &subscriptions)
        preferences.$appearance.sink { NSApp.appearance = $0.value }.store(in: &subscriptions)
        preferences.$baseSize.dropFirst().removeDuplicates().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.windows.applyPreferences() }.store(in: &subscriptions)
    }

    /// Takes effect at once, without restarting. The widget reads the choice from the data folder.
    private func applyLanguage(_ choice: Language?) {
        LanguageState.shared.change(to: Preferences.resolved(choice))
        NSApp.mainMenu = MainMenu.build()
        library?.title = tr("Library")
        settings?.title = tr("Settings")
        windows.languageChanged()
        Localization.share(choice, root: MemoStorage.defaultRoot)
        if ready { store.scheduleWidgets() }
    }

    // MARK: Menu bar

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "note.text", accessibilityDescription: "Aside")
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        statusItem = item
        popover.behavior = .transient
        popover.delegate = self
    }

    @objc func togglePopover(_ sender: Any?) {
        if popover.isShown { return popover.performClose(nil) }
        guard let button = statusItem?.button else { return }
        store.syncEditors()
        let view = LibraryView(store: store, compact: true,
                               open: { [weak self] id in self?.popover.performClose(nil); self?.openMemo(id) },
                               create: { [weak self] in self?.popover.performClose(nil); self?.newMemo(nil) },
                               showLibrary: { [weak self] in self?.popover.performClose(nil); self?.showLibrary(nil) },
                               showSettings: { [weak self] in self?.popover.performClose(nil); self?.showSettings(nil) })
            .frame(width: 320, height: 420)
        popover.contentViewController = NSHostingController(rootView: view)
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    public func popoverDidClose(_ n: Notification) { popover.contentViewController = nil }

    // MARK: Commands

    private func openMemo(_ id: UUID) {
        NSApp.activate()
        windows.open(id)
    }

    @objc func newMemo(_ sender: Any?) {
        NSApp.activate()
        windows.newMemo()
    }

    @objc func bringAllToFront(_ sender: Any?) { windows.bringAllToFront() }

    @objc func trashFromLibrary(_ sender: Any?) {
        guard let id = (sender as? NSUUID).map({ $0 as UUID }) else { return }
        if let c = windows.controller(for: id) { c.trashMemo(nil) } else { store.trash(id) }
    }

    @objc func showLibrary(_ sender: Any?) {
        if library == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 520),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = tr("Library")
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 290, height: 320)
            w.contentView = NSHostingView(rootView: LibraryView(store: store, compact: false,
                                                                open: { [weak self] in self?.openMemo($0) },
                                                                create: { [weak self] in self?.newMemo(nil) })
                .followsLanguage()
                .background { ZStack { Material(material: .sidebar); Color(nsColor: .textBackgroundColor).opacity(0.5) }.ignoresSafeArea() })
            w.center()
            w.setFrameAutosaveName("Library")
            library = w
        }
        store.syncEditors()
        NSApp.activate()
        library?.makeKeyAndOrderFront(nil)
    }

    @objc func showSettings(_ sender: Any?) {
        if settings == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(preferences: preferences, store: store)))
            w.title = tr("Settings")
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            settings = w
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    // MARK: Links from the widget (aside://)

    public func application(_ application: NSApplication, open urls: [URL]) {
        if ready { urls.forEach(handle) } else { pendingURLs += urls }
    }

    private func handle(_ url: URL) {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func id(_ name: String) -> UUID? { query.first { $0.name == name }?.value.flatMap(UUID.init(uuidString:)) }
        switch url.host {
        case "new": newMemo(nil)
        case "open": if let memo = id("memo") { openMemo(memo) } else { showLibrary(nil) }
        default: break
        }
    }
}
