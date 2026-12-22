import AppKit
import Combine
import FoglioCore
import WidgetKit

/// Unica fonte di verità per i memo. Ogni modifica passa da qui e viene salvata da sola.
@MainActor
public final class MemoStore: ObservableObject {
    @Published public private(set) var memos: [Memo] = []
    @Published public private(set) var saveError: String?
    public private(set) var loadIssues = MemoStorage.LoadResult()

    private let storage: MemoStorage
    private var dirty: Set<UUID> = []
    private var saveTimer: Timer?
    private var widgetTimer: Timer?
    private var editors: [UUID: WeakEditor] = [:]
    private struct WeakEditor { weak var value: EditorModel? }

    static let trashRetention: TimeInterval = 30 * 24 * 3600

    public init(storage: MemoStorage = MemoStorage(root: MemoStorage.defaultRoot)) {
        self.storage = storage
    }

    public func load() throws {
        let result = try storage.loadAll()
        loadIssues = result
        memos = result.memos
        for memo in memos where memo.deletedAt.map({ Date().timeIntervalSince($0) > Self.trashRetention }) == true {
            deleteForever(memo.id)
        }
    }

    // MARK: Lettura

    public func memo(_ id: UUID) -> Memo? { memos.first { $0.id == id } }
    var active: [Memo] { memos.filter { !$0.isTrashed } }
    var trashed: [Memo] { memos.filter(\.isTrashed).sorted { $0.deletedAt! > $1.deletedAt! } }

    // MARK: Modifica

    /// `touch: false` per lo stato della finestra e altri cambiamenti che non riguardano il contenuto.
    func update(_ id: UUID, touch: Bool = true, _ change: (inout Memo) -> Void) {
        guard let i = memos.firstIndex(where: { $0.id == id }) else { return }
        var memo = memos[i]
        change(&memo)
        guard memo != memos[i] else { return }
        if touch { memo.modifiedAt = .now }
        memos[i] = memo
        schedule(id)
    }

    @discardableResult
    func create(color: MemoColor, blocks: [Block] = [Block()]) -> Memo {
        var memo = Memo()
        memo.color = color
        memo.blocks = blocks
        memo.order = (memos.first?.order ?? 0) - 1
        memos.insert(memo, at: 0)
        schedule(memo.id)
        return memo
    }

    @discardableResult
    func duplicate(_ id: UUID) -> Memo? {
        syncEditors()
        guard let source = memo(id) else { return nil }
        let copy = create(color: source.color, blocks: source.blocks.map { var b = $0; b.id = UUID(); return b })
        update(copy.id) { $0.hideCompleted = source.hideCompleted }
        return memo(copy.id)
    }

    func trash(_ id: UUID) {
        syncEditors()
        guard let memo = memo(id) else { return }
        // Un memo mai usato non merita un posto nel cestino.
        if memo.isEmpty && memo.archive.isEmpty { deleteForever(id); return }
        update(id, touch: false) { $0.deletedAt = .now; $0.window.isOpen = false }
    }

    func untrash(_ id: UUID) { update(id, touch: false) { $0.deletedAt = nil } }

    func deleteForever(_ id: UUID) {
        do {
            try storage.delete(id)
            memos.removeAll { $0.id == id }
            dirty.remove(id)
            editors[id] = nil
            scheduleWidgets()
        } catch { saveError = error.localizedDescription }
    }

    func emptyTrash() { trashed.forEach { deleteForever($0.id) } }

    /// Sposta `id` subito prima (o dopo) di `target`.
    func move(_ id: UUID, onto target: UUID) {
        guard id != target, let from = memos.firstIndex(where: { $0.id == id }),
              let to = memos.firstIndex(where: { $0.id == target }) else { return }
        let item = memos.remove(at: from)
        memos.insert(item, at: to)
        for i in memos.indices where memos[i].order != Double(i) {
            memos[i].order = Double(i)
            schedule(memos[i].id)
        }
    }

    /// Usato dal widget e dalla libreria. Se il memo è aperto passa dall'editor, così resta annullabile.
    func toggleTask(_ taskID: UUID, in memoID: UUID) {
        if let editor = editors[memoID]?.value {
            editor.toggleTask(taskID)
        } else {
            update(memoID) { memo in
                guard let i = memo.blocks.firstIndex(where: { $0.id == taskID && $0.kind == .todo }) else { return }
                memo.blocks[i].done.toggle()
                memo.blocks[i].completedAt = memo.blocks[i].done ? .now : nil
            }
        }
    }

    // MARK: Salvataggio

    func register(_ editor: EditorModel) { editors[editor.memoID] = WeakEditor(value: editor) }

    func syncEditors() { editors.values.forEach { $0.value?.sync() } }

    private func schedule(_ id: UUID) {
        dirty.insert(id)
        guard saveTimer == nil else { return }
        // Il timer non riparte a ogni tasto: anche scrivendo senza pause si salva almeno ogni 0,4 s.
        startSaveTimer(after: 0.4)
    }

    private func startSaveTimer(after delay: TimeInterval) {
        saveTimer?.invalidate()
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.writePending() }
        }
        RunLoop.main.add(timer, forMode: .common)
        saveTimer = timer
    }

    /// Salva subito tutto, compreso ciò che è ancora solo nell'editor.
    @discardableResult
    public func flush() -> Bool {
        syncEditors()
        writePending()
        return dirty.isEmpty
    }

    private func writePending() {
        saveTimer?.invalidate()
        saveTimer = nil
        guard !dirty.isEmpty else { return }
        var failure: String?
        for id in dirty {
            guard let memo = memo(id) else { dirty.remove(id); continue }
            do { try storage.save(memo); dirty.remove(id) } catch { failure = error.localizedDescription }
        }
        if saveError != failure { saveError = failure }
        if failure != nil { startSaveTimer(after: 3) }   // riprova finché non riesce
        scheduleWidgets()
    }

    private func scheduleWidgets() {
        guard Bundle.main.bundleURL.pathExtension == "app", widgetTimer == nil else { return }
        let timer = Timer(timeInterval: 1.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.widgetTimer = nil
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        widgetTimer = timer
    }
}
