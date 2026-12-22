import AppKit
import Carbon.HIToolbox
import Combine
import FoglioCore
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
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    // MARK: Ciclo di vita

    public func applicationWillFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(preferences.showInDock ? .regular : .accessory)
        NSApp.mainMenu = MainMenu.build()
    }

    public func applicationDidFinishLaunching(_ n: Notification) {
        do { try store.load() } catch {
            // Senza accesso ai dati è meglio fermarsi che rischiare di sovrascriverli.
            let alert = NSAlert(error: error)
            alert.messageText = "Impossibile leggere i memo"
            alert.runModal()
            return NSApp.terminate(nil)
        }
        setUpStatusItem()
        observePreferences()
        if store.memos.isEmpty && store.loadIssues.damaged.isEmpty && store.loadIssues.newer.isEmpty { createWelcome() }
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
        alert.messageText = "Alcune modifiche non sono state salvate"
        alert.informativeText = store.saveError ?? ""
        alert.addButton(withTitle: "Resta in Foglio")
        alert.addButton(withTitle: "Esci comunque")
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
        menu.addItem(withTitle: "Nuovo memo", action: #selector(newMemo), keyEquivalent: "")
        menu.addItem(withTitle: "Libreria", action: #selector(showLibrary), keyEquivalent: "")
        return menu
    }

    private func reportLoadIssues() {
        let issues = store.loadIssues
        guard !issues.damaged.isEmpty || !issues.newer.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Alcuni memo non sono stati aperti"
        var lines: [String] = []
        if !issues.damaged.isEmpty { lines.append("\(issues.damaged.count) file non leggibili. Quelli danneggiati sono conservati nella cartella «Danneggiati».") }
        if !issues.newer.isEmpty { lines.append("\(issues.newer.count) file creati da una versione più recente di Foglio, lasciati intatti.") }
        alert.informativeText = lines.joined(separator: "\n")
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Mostra nel Finder")
        if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.open(MemoStorage.defaultRoot) }
    }

    private func createWelcome() {
        let memo = store.create(color: .sand, blocks: [
            Block(.title, "Benvenuto in Foglio"),
            Block(.body, "Scrivi, spunta, dimentica il resto: si salva da solo."),
            Block(.todo, "Clicca il cerchio per completare", done: true),
            Block(.todo, "Scrivi [] e uno spazio per una nuova attività"),
            Block(.todo, "Premi la puntina per restare in primo piano"),
            Block(.todo, "Doppio clic in alto per ridurre a barra"),
        ])
        store.update(memo.id, touch: false) { $0.window.isOpen = true }
    }

    // MARK: Preferenze

    private func observePreferences() {
        preferences.$showInDock.dropFirst().removeDuplicates().sink { show in
            NSApp.setActivationPolicy(show ? .regular : .accessory)
            // Cambiando modalità macOS toglie il fuoco all'app.
            DispatchQueue.main.async { NSApp.activate() }
        }.store(in: &subscriptions)
        preferences.$hotKeys.removeDuplicates().sink { [weak self] on in
            guard on else { return HotKeys.shared.unregister() }
            HotKeys.shared.register([
                (kVK_ANSI_N, { self?.newMemo(nil) }),
                (kVK_ANSI_M, { self?.togglePopover(nil) }),
            ])
        }.store(in: &subscriptions)
        preferences.$appearance.sink { NSApp.appearance = $0.value }.store(in: &subscriptions)
        preferences.$baseSize.dropFirst().removeDuplicates().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.windows.applyPreferences() }.store(in: &subscriptions)
    }

    // MARK: Barra dei menu

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "note.text", accessibilityDescription: "Foglio")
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

    // MARK: Comandi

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
            w.title = "Libreria"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 290, height: 320)
            w.contentView = NSHostingView(rootView: LibraryView(store: store, compact: false,
                                                                open: { [weak self] in self?.openMemo($0) },
                                                                create: { [weak self] in self?.newMemo(nil) })
                .background { ZStack { Material(material: .sidebar); Color(nsColor: .textBackgroundColor).opacity(0.5) }.ignoresSafeArea() })
            w.center()
            w.setFrameAutosaveName("Libreria")
            library = w
        }
        store.syncEditors()
        NSApp.activate()
        library?.makeKeyAndOrderFront(nil)
    }

    @objc func showSettings(_ sender: Any?) {
        if settings == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(preferences: preferences)))
            w.title = "Impostazioni"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            settings = w
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    // MARK: Collegamenti dal widget (foglio://)

    public func application(_ application: NSApplication, open urls: [URL]) {
        if ready { urls.forEach(handle) } else { pendingURLs += urls }
    }

    private func handle(_ url: URL) {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func id(_ name: String) -> UUID? { query.first { $0.name == name }?.value.flatMap(UUID.init(uuidString:)) }
        switch url.host {
        case "new": newMemo(nil)
        case "open": if let memo = id("memo") { openMemo(memo) } else { showLibrary(nil) }
        case "toggle":
            guard let memo = id("memo"), let task = id("task") else { return }
            store.toggleTask(task, in: memo)
            store.flush()
        default: break
        }
    }
}
