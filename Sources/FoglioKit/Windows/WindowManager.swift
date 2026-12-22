import AppKit
import FoglioCore

/// Keeps track of memo windows and decides where to open them.
@MainActor
final class WindowManager {
    let store: MemoStore
    let preferences: Preferences
    private var controllers: [MemoWindowController] = []

    init(store: MemoStore, preferences: Preferences) {
        self.store = store
        self.preferences = preferences
    }

    var hasWindows: Bool { !controllers.isEmpty }
    var frontmost: MemoWindowController? {
        NSApp.orderedWindows.lazy.compactMap { $0.windowController as? MemoWindowController }.first
    }

    func controller(for id: UUID) -> MemoWindowController? { controllers.first { $0.memoID == id } }
    func closed(_ controller: MemoWindowController) { controllers.removeAll { $0 === controller } }

    func restore() {
        for memo in store.active.reversed() where memo.window.isOpen { open(memo.id, focus: false) }
        frontmost?.show()
    }

    @discardableResult
    func newMemo(near window: NSWindow? = nil) -> MemoWindowController? {
        let memo = store.create(color: preferences.colorForNewMemo(existing: store.active))
        if preferences.floatNew { store.update(memo.id, touch: false) { $0.window.floating = true } }
        return open(memo.id, near: window ?? frontmost?.window)
    }

    @discardableResult
    func open(_ id: UUID, near other: NSWindow? = nil, focus: Bool = true) -> MemoWindowController? {
        if let existing = controller(for: id) {
            if existing.window?.isMiniaturized == true { existing.window?.deminiaturize(nil) }
            existing.show()
            return existing
        }
        guard let memo = store.memo(id), !memo.isTrashed else { return nil }
        let c = MemoWindowController(memoID: id, store: store, manager: self, frame: frame(for: memo, near: other ?? frontmost?.window))
        controllers.append(c)
        c.show(focus: focus)
        return c
    }

    func bringAllToFront() {
        NSApp.activate()
        controllers.reversed().forEach { $0.window?.orderFront(nil) }
        controllers.last?.window?.makeKey()
    }

    func applyPreferences() {
        for c in controllers where c.model.editor.textView.theme.baseSize != preferences.baseSize {
            c.model.editor.textView.apply(theme: EditorTheme(baseSize: preferences.baseSize))
        }
    }

    func languageChanged() {
        for c in controllers {
            c.model.editor.textView.languageChanged()
            if let memo = store.memo(c.memoID) { c.window?.title = memo.title }   // an empty memo shows a translated title
        }
    }

    private func frame(for memo: Memo, near other: NSWindow?) -> NSRect {
        let mouse = NSEvent.mouseLocation
        let screen = other?.screen ?? NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let w = memo.window
        if w.hasFrame { return Self.fit(NSRect(x: w.x, y: w.y, width: w.width, height: w.height), screens: NSScreen.screens.map(\.visibleFrame), fallback: visible) }

        let size = MemoWindowController.defaultSize
        guard let o = other?.frame else {
            return NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2 + 60, width: size.width, height: size.height)
        }
        // Next to the current window if there is room, otherwise cascading.
        let gap: CGFloat = 14
        let taken = controllers.compactMap { $0.window?.frame }
        for x in [o.maxX + gap, o.minX - gap - size.width] {
            let r = NSRect(x: x, y: o.maxY - size.height, width: size.width, height: size.height)
            if visible.contains(r), !taken.contains(where: { $0.intersects(r) }) { return r }
        }
        let r = NSRect(x: o.minX + 26, y: o.maxY - 26 - size.height, width: size.width, height: size.height)
        return Self.fit(r, screens: [visible], fallback: visible)
    }

    /// Brings back on screen a window saved on a display that is no longer there.
    static func fit(_ frame: NSRect, screens: [NSRect], fallback: NSRect) -> NSRect {
        func overlap(_ s: NSRect) -> CGFloat { let i = s.intersection(frame); return i.isNull ? 0 : i.width * i.height }
        let best = screens.max { overlap($0) < overlap($1) }
        let screen = best.map { overlap($0) > 0 ? $0 : fallback } ?? fallback
        var r = frame
        r.size.width = min(max(r.width, MemoWindowController.minSize.width), screen.width)
        r.size.height = min(max(r.height, MemoWindowController.minSize.height), screen.height)
        r.origin.x = min(max(r.minX, screen.minX), screen.maxX - r.width)
        r.origin.y = min(max(r.minY, screen.minY), screen.maxY - r.height)
        return r
    }
}
