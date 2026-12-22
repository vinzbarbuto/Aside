import AppKit
import Combine
import FoglioCore

struct FormatState: Equatable {
    var kind: BlockKind? = .body
    var style = InlineStyle()
}

/// Collega l'editor di un memo allo store e alla barra degli strumenti.
@MainActor
final class EditorModel: NSObject, ObservableObject, NSTextViewDelegate {
    let memoID: UUID
    let textView = MemoTextView.make()
    let scrollView: NSScrollView = EditorScrollView()
    private let store: MemoStore
    private var pendingSync: Timer?
    private var removal: DispatchWorkItem?

    @Published private(set) var format = FormatState()
    /// Attività appena rimosse, finché il messaggio con "Annulla" è visibile.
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
        // Gli id delle righe semplici sono provvisori: si conservano quelli già salvati se il testo è lo stesso.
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

    // MARK: Attività

    func toggleTask(_ id: UUID) { textView.toggleTask(id: id) }

    func toggleHideCompleted() {
        let hide = !textView.hidesCompleted
        textView.setHidesCompleted(hide)
        store.update(memoID, touch: false) { $0.hideCompleted = hide }
    }

    func removeCompleted() {
        let gone = textView.removeCompleted()
        guard !gone.isEmpty else { return NSSound.beep() }
        // Testo e archivio cambiano insieme: non esiste un istante in cui le attività non siano da nessuna parte.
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

    /// `keepDone: false` le rimette tra le attività da fare.
    func restore(_ tasks: [ArchivedTask], keepDone: Bool) {
        guard !tasks.isEmpty else { return }
        textView.replaceAll(BlockOps.restore(tasks, into: textView.blocks, keepDone: keepDone))
        tasks.forEach { textView.animateAppear($0.id) }
        textChanged()
        sync()
    }

    func focus() { textView.window?.makeFirstResponder(textView) }
}

/// Il testo occupa sempre tutta la larghezza visibile, anche se l'editor nasce prima della finestra.
private final class EditorScrollView: NSScrollView {
    override func tile() {
        super.tile()
        guard let text = documentView, contentSize.width > 0, text.frame.width != contentSize.width else { return }
        text.setFrameSize(NSSize(width: contentSize.width, height: text.frame.height))
    }
}
