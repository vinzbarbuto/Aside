import AppKit
import Combine
import FoglioCore
import SwiftUI

final class MemoWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// State observed by a window's view.
@MainActor
final class MemoWindowModel: ObservableObject {
    @Published var editor: EditorModel
    @Published var isKey = false
    @Published var isHovering = false
    @Published var isCollapsed = false
    @Published var showsArchive = false
    /// Transition direction when switching memo: 1 forward, -1 back.
    @Published var direction: CGFloat = 1
    var memoID: UUID { editor.memoID }
    init(editor: EditorModel) { self.editor = editor }
}

@MainActor
final class MemoWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    static let headerHeight: CGFloat = 38
    static let minSize = NSSize(width: 230, height: 170)
    static let defaultSize = NSSize(width: 320, height: 380)

    let model: MemoWindowModel
    private let store: MemoStore
    private weak var manager: WindowManager?
    private var expandedHeight: CGFloat = defaultSize.height
    private var restoring = true
    private var subscription: AnyCancellable?

    var memoID: UUID { model.memoID }
    private var memo: Memo? { store.memo(memoID) }

    init(memoID: UUID, store: MemoStore, manager: WindowManager, frame: NSRect) {
        self.store = store
        self.manager = manager
        model = MemoWindowModel(editor: EditorModel(memoID: memoID, store: store, baseSize: manager.preferences.baseSize))
        let window = MemoWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                backing: .buffered, defer: false)
        super.init(window: window)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { window.standardWindowButton(b)?.isHidden = true }
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.animationBehavior = .documentWindow
        window.minSize = Self.minSize
        window.delegate = self

        let host = NSHostingView(rootView: MemoView(window: model, store: store, actions: self))
        host.safeAreaRegions = []
        host.sizingOptions = []
        window.contentView = host
        window.setFrame(frame, display: false)
        expandedHeight = frame.height

        applyLevel()
        if memo?.window.collapsed == true { setCollapsed(true, animated: false) }
        // Title for the Window menu, Mission Control and VoiceOver.
        subscription = store.$memos.sink { [weak self] memos in
            guard let self, let memo = memos.first(where: { $0.id == self.memoID }) else { return }
            if window.title != memo.title { window.title = memo.title }
        }
        restoring = false
        saveState()
    }

    required init?(coder: NSCoder) { nil }

    func show(focus: Bool = true) {
        window?.makeKeyAndOrderFront(nil)
        if focus, !model.isCollapsed { model.editor.focus() }
    }

    // MARK: Window state

    private func saveState() {
        guard !restoring, let window else { return }
        let f = window.frame
        store.update(memoID, touch: false) { m in
            m.window.x = f.minX
            m.window.width = f.width
            m.window.height = model.isCollapsed ? expandedHeight : f.height
            m.window.y = f.maxY - m.window.height
            m.window.collapsed = model.isCollapsed
            m.window.isOpen = true
        }
    }

    private func applyLevel() {
        let state = memo?.window ?? WindowState()
        window?.level = state.floating ? .floating : .normal
        window?.collectionBehavior = state.allSpaces ? [.canJoinAllSpaces, .fullScreenAuxiliary] : [.managed, .fullScreenAuxiliary]
    }

    func setCollapsed(_ collapse: Bool, animated: Bool = true) {
        guard let window, collapse != model.isCollapsed else { return }
        let top = window.frame.maxY
        if collapse { expandedHeight = window.frame.height }
        let height = collapse ? Self.headerHeight : max(expandedHeight, Self.minSize.height)
        window.minSize = NSSize(width: Self.minSize.width, height: collapse ? height : Self.minSize.height)
        window.maxSize = NSSize(width: 10_000, height: collapse ? height : 10_000)
        let frame = NSRect(x: window.frame.minX, y: top - height, width: window.frame.width, height: height)
        withAnimation(animated ? .smooth(duration: 0.22) : nil) { model.isCollapsed = collapse }
        window.setFrame(frame, display: true, animate: animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        if !collapse { model.editor.focus() } else { window.makeFirstResponder(nil) }
        saveState()
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { model.editor.textView.undoManager }
    func windowDidMove(_ n: Notification) { if window?.inLiveResize != true { saveState() } }
    func windowDidEndLiveResize(_ n: Notification) { saveState() }
    func windowDidBecomeKey(_ n: Notification) { withAnimation(.easeOut(duration: 0.18)) { model.isKey = true } }
    func windowDidResignKey(_ n: Notification) {
        withAnimation(.easeOut(duration: 0.25)) { model.isKey = false }
        store.flush()
    }

    func windowWillClose(_ n: Notification) {
        model.editor.sync()
        let id = memoID
        store.update(id, touch: false) { $0.window.isOpen = false }
        manager?.closed(self)
        // A memo left empty must not pile up in the library.
        if let m = store.memo(id), m.isEmpty, m.archive.isEmpty, !m.isTrashed { store.deleteForever(id) }
        store.flush()
        // Views retain the controller until closing is over; then the cycle is broken.
        let closing = window
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { closing?.contentView = nil }
    }

    // MARK: Switching memo in the same window

    func switchTo(_ id: UUID, direction: CGFloat = 1) {
        guard id != memoID else { return }
        if let other = manager?.controller(for: id) { return other.show() }
        let old = memoID
        model.editor.sync()
        store.update(old, touch: false) { $0.window.isOpen = false }
        model.direction = direction
        let next = EditorModel(memoID: id, store: store, baseSize: manager?.preferences.baseSize ?? 14)
        withAnimation(.smooth(duration: 0.32)) { model.editor = next }
        if let m = store.memo(old), m.isEmpty, m.archive.isEmpty { store.deleteForever(old) }
        window?.title = store.memo(id)?.title ?? ""
        applyLevel()
        saveState()
        if model.isCollapsed { setCollapsed(false) }
        DispatchQueue.main.async { self.model.editor.focus() }
    }

    private func cycle(_ step: Int) {
        let choices = store.active.filter { $0.id == memoID || manager?.controller(for: $0.id) == nil }
        guard choices.count > 1, let i = choices.firstIndex(where: { $0.id == memoID }) else { return NSSound.beep() }
        switchTo(choices[(i + step + choices.count) % choices.count].id, direction: CGFloat(step))
    }

    // MARK: Commands

    @objc func toggleFloating(_ sender: Any?) {
        store.update(memoID, touch: false) { $0.window.floating.toggle() }
        applyLevel()
    }

    @objc func toggleAllSpaces(_ sender: Any?) {
        store.update(memoID, touch: false) { $0.window.allSpaces.toggle() }
        applyLevel()
    }

    @objc func toggleCollapse(_ sender: Any?) { setCollapsed(!model.isCollapsed) }
    @objc func toggleHideCompleted(_ sender: Any?) { model.editor.toggleHideCompleted() }
    @objc func removeCompleted(_ sender: Any?) { model.editor.removeCompleted() }
    @objc func showArchive(_ sender: Any?) { setCollapsed(false); model.showsArchive.toggle() }
    @objc func nextMemo(_ sender: Any?) { cycle(1) }
    @objc func previousMemo(_ sender: Any?) { cycle(-1) }

    /// The memo shown in the widget by default: at most one.
    @objc func toggleInWidget(_ sender: Any?) {
        let on = memo?.inWidget != true
        for m in store.memos where m.inWidget && m.id != memoID { store.update(m.id, touch: false) { $0.inWidget = false } }
        store.update(memoID, touch: false) { $0.inWidget = on }
        if on { store.widgetChoices.clearMemos() }   // otherwise a size with its own memo would not follow
    }

    @objc func copyMarkdown(_ sender: Any?) {
        model.editor.sync()
        guard let memo else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Markdown.export(memo.blocks), forType: .string)
    }

    @objc func duplicateMemo(_ sender: Any?) {
        if let copy = store.duplicate(memoID) { manager?.open(copy.id, near: window) }
    }

    @objc func trashMemo(_ sender: Any?) {
        let id = memoID
        store.trash(id)
        window?.close()
    }

    func setColor(_ color: MemoColor) {
        withAnimation(.easeInOut(duration: 0.3)) { store.update(memoID, touch: false) { $0.color = color } }
        model.editor.textView.accent = color.accent
    }

    @objc func pickColor(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let c = MemoColor(rawValue: raw) { setColor(c) }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let memo else { return false }
        switch item.action {
        case #selector(toggleFloating): item.state = memo.window.floating ? .on : .off
        case #selector(toggleAllSpaces): item.state = memo.window.allSpaces ? .on : .off
        case #selector(toggleInWidget): item.state = memo.inWidget ? .on : .off
        case #selector(toggleCollapse): item.title = model.isCollapsed ? tr("Expand Memo") : tr("Collapse to Bar")
        case #selector(toggleHideCompleted): item.title = memo.hideCompleted ? tr("Show Completed Tasks") : tr("Hide Completed Tasks")
        case #selector(removeCompleted): return memo.blocks.contains { $0.isDoneTask }
        case #selector(pickColor): item.state = item.representedObject as? String == memo.color.rawValue ? .on : .off
        default: break
        }
        return true
    }
}
