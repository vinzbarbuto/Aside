import Foundation

/// A task completed or reopened from the widget, waiting for the app to update the memo.
public struct TaskRequest: Codable, Hashable, Sendable {
    public var memo: UUID
    public var task: UUID
    public var done: Bool
    public var date: Date

    public init(memo: UUID, task: UUID, done: Bool, date: Date = .now) {
        self.memo = memo; self.task = task; self.done = done; self.date = date
    }
}

/// The widget never writes to memos: it leaves requests here, and the app, the only one to change the files, applies them.
/// If the app is closed they wait, and meanwhile the widget shows them as already applied.
public struct WidgetInbox: Sendable {
    public let folder: URL

    public init(root: URL) { folder = root.appendingPathComponent("Widget", isDirectory: true) }

    public func prepare() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    public func add(_ request: TaskRequest) throws {
        try prepare()
        try JSONEncoder().encode(request).write(to: folder.appendingPathComponent("\(UUID().uuidString).json"), options: .atomic)
    }

    /// Oldest to newest: the last one wins.
    public func pending() -> [(file: URL, request: TaskRequest)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { url in
                (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(TaskRequest.self, from: $0) }.map { (url, $0) }
            }
            .sorted { $0.request.date < $1.request.date }
    }

    public func remove(_ files: [URL]) { files.forEach { try? FileManager.default.removeItem(at: $0) } }
}

extension Memo {
    public mutating func apply(_ request: TaskRequest) {
        guard request.memo == id, let i = blocks.firstIndex(where: { $0.id == request.task && $0.kind == .todo }),
              blocks[i].done != request.done else { return }
        blocks[i].done = request.done
        blocks[i].completedAt = request.done ? request.date : nil
    }
}
