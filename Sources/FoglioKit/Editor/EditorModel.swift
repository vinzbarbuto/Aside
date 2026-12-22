import AppKit
import Combine
import FoglioCore

struct FormatState: Equatable {
    var kind: BlockKind? = .body
    var style = InlineStyle()
}

/// Connects a memo's editor to the store and the toolbar.
@MainActor
final class EditorModel: NSObject, ObservableObject, NSTextViewDelegate {
    let memoID: UUID
    let textView = MemoTextView.make()
    let scrollView: NSScrollView = EditorScrollView()
    private let store: MemoStore
    private var pendingSync: Timer?
    private var removal: DispatchWorkItem?

    @Published private(set) var format = FormatState()
    /// Tasks just removed, while the message with "Undo" is visible.
    @Published private(set) var justRemoved: [ArchivedTask] = []

    init(memoID: UUID, store: MemoStore, baseSize: CGFloat) {
        self.memoID = memoID
        self.store = store
        super.init()
        textView.model = self
        textView.delegate = self
        textView.theme.baseSize = baseSize
        scrollView.documentView = textView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.findBarPosition = .aboveContent
        if let memo = store.memo(memoID) {
            textView.accent = memo.color.accent
            textView.load(memo.blocks, hidesCompleted: memo.hideCompleted)
        }
        store.register(self)
    }

    // MARK: Editor → store

    func textChanged() {
        guard pendingSync == nil else { return }
        let timer = Timer(timeInterval: 0.15, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.sync() } }
        RunLoop.main.add(timer, forMode: .common)
        pendingSync = timer
    }

    func sync() {
        guard pendingSync != nil else { return }
        pendingSync?.invalidate()
        pendingSync = nil
        // Ids of plain lines are temporary: keep the saved ones if the text is the same.
        var new = textView.blocks
        store.update(memoID) { memo in
            for i in new.indices where !new[i].kind.isList && i < memo.blocks.count && !memo.blocks[i].kind.isList {
                new[i].id = memo.blocks[i].id
            }
            memo.blocks = new
        }
    }

    func refreshFormat() {
        let new = textView.format
        if new != format { format = new }
    }

    func textViewDidChangeSelection(_ notification: Notification) { textView.selectionChanged() }

    // MARK: Tasks

    func toggleTask(_ id: UUID) { textView.toggleTask(id: id) }

    func toggleHideCompleted() {
        let hide = !textView.hidesCompleted
        textView.setHidesCompleted(hide)
        store.update(memoID, touch: false) { $0.hideCompleted = hide }
    }

    func removeCompleted() {
        let gone = textView.removeCompleted()
        guard !gone.isEmpty else { return NSSound.beep() }
        // Text and archive change together: there is never a moment when the tasks are nowhere.
        pendingSync?.invalidate()
        pendingSync = nil
        let new = textView.blocks
        store.update(memoID) { memo in
            let ids = Set(gone.map(\.id))
            memo.archive.removeAll { ids.contains($0.id) }
            memo.archive.append(contentsOf: gone)
            memo.blocks = new
        }
        justRemoved = gone
        removal?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.justRemoved = [] }
        removal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    func undoRemoval() {
        restore(justRemoved, keepDone: true)
        justRemoved = []
    }

    /// `keepDone: false` puts them back among the tasks to do.
    func restore(_ tasks: [ArchivedTask], keepDone: Bool) {
        guard !tasks.isEmpty else { return }
        textView.replaceAll(BlockOps.restore(tasks, into: textView.blocks, keepDone: keepDone))
        tasks.forEach { textView.animateAppear($0.id) }
        textChanged()
        sync()
    }

    func focus() { textView.window?.makeFirstResponder(textView) }
}

/// The text always fills the visible width, even if the editor is created before the window.
private final class EditorScrollView: NSScrollView {
    override func tile() {
        super.tile()
        guard let text = documentView, contentSize.width > 0, text.frame.width != contentSize.width else { return }
        text.setFrameSize(NSSize(width: contentSize.width, height: text.frame.height))
    }
}
