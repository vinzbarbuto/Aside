import Foundation

public enum MemoColor: String, Codable, CaseIterable, Sendable, Identifiable {
    case sand, peach, rose, lavender, sky, teal, sage, graphite

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .sand: tr("Sand")
        case .peach: tr("Peach")
        case .rose: tr("Rose")
        case .lavender: tr("Lavender")
        case .sky: tr("Sky")
        case .teal: tr("Lagoon")
        case .sage: tr("Sage")
        case .graphite: tr("Graphite")
        }
    }

    /// Paper (light, dark) and accent (light, dark) as 0xRRGGBB.
    public var hex: (paper: (UInt32, UInt32), accent: (UInt32, UInt32)) {
        switch self {
        case .sand: ((0xFFFAEB, 0x2A2721), (0xD6951A, 0xE8B54A))
        case .peach: ((0xFFF5EF, 0x2C2522), (0xDD6E3B, 0xF08E5E))
        case .rose: ((0xFFF3F6, 0x2C2327), (0xD5507A, 0xEE7C9C))
        case .lavender: ((0xF8F5FF, 0x27252E), (0x7F5FD0, 0xA58BEE))
        case .sky: ((0xF2F7FF, 0x21262E), (0x3477D4, 0x6AA5F2))
        case .teal: ((0xEFF9F7, 0x202928), (0x1E8F84, 0x4FC0B3))
        case .sage: ((0xF4F9EF, 0x252A22), (0x5A8F36, 0x8ABF63))
        case .graphite: ((0xF8F8F9, 0x262628), (0x6A6A72, 0xA0A0A8))
        }
    }
}

/// A completed task removed from the memo, still recoverable.
public struct ArchivedTask: Codable, Hashable, Identifiable, Sendable {
    public var block: Block
    public var index: Int
    public var removedAt: Date
    public var id: UUID { block.id }

    public init(block: Block, index: Int, removedAt: Date = .now) {
        self.block = block; self.index = index; self.removedAt = removedAt
    }
}

public struct WindowState: Codable, Hashable, Sendable {
    public var x = 0.0, y = 0.0, width = 0.0, height = 0.0
    public var isOpen = false
    public var floating = false
    public var allSpaces = false
    public var collapsed = false

    public init() {}
    public var hasFrame: Bool { width > 0 && height > 0 }
}

public struct Memo: Codable, Identifiable, Hashable, Sendable {
    public static let currentVersion = 1

    public var version = Memo.currentVersion
    public var id = UUID()
    public var createdAt = Date()
    public var modifiedAt = Date()
    public var deletedAt: Date?
    public var order = 0.0
    public var color = MemoColor.sand
    public var blocks: [Block] = [Block()]
    public var archive: [ArchivedTask] = []
    public var hideCompleted = false
    public var inWidget = false
    public var window = WindowState()

    public init() {}

    private enum Key: String, CodingKey {
        case version, id, createdAt, modifiedAt, deletedAt, order, color, blocks, archive, hideCompleted, inWidget, window
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        version = try c.decode(Int.self, forKey: .version)
        id = try c.decode(UUID.self, forKey: .id)
        blocks = try c.decode([Block].self, forKey: .blocks)
        if blocks.isEmpty { blocks = [Block()] }
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now
        modifiedAt = try c.decodeIfPresent(Date.self, forKey: .modifiedAt) ?? createdAt
        deletedAt = try c.decodeIfPresent(Date.self, forKey: .deletedAt)
        order = try c.decodeIfPresent(Double.self, forKey: .order) ?? 0
        color = (try? c.decodeIfPresent(MemoColor.self, forKey: .color)) ?? .sand
        archive = try c.decodeIfPresent([ArchivedTask].self, forKey: .archive) ?? []
        hideCompleted = try c.decodeIfPresent(Bool.self, forKey: .hideCompleted) ?? false
        inWidget = try c.decodeIfPresent(Bool.self, forKey: .inWidget) ?? false
        window = (try? c.decodeIfPresent(WindowState.self, forKey: .window)) ?? WindowState()
    }

    private var lines: [String] {
        blocks.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    public var title: String { lines.first.map { String($0.prefix(80)) } ?? tr("New Memo") }
    public var preview: String { lines.dropFirst().prefix(3).joined(separator: " · ") }
    public var isEmpty: Bool { lines.isEmpty }
    public var isTrashed: Bool { deletedAt != nil }
    public var tasks: [Block] { blocks.filter { $0.kind == .todo && !$0.runs.isEmpty } }
    public var openTasks: [Block] { tasks.filter { !$0.done } }

    /// Removed tasks that are not already back in the text, for example through Undo.
    public var recoverable: [ArchivedTask] {
        let present = Set(blocks.map(\.id))
        return archive.filter { !present.contains($0.id) }.sorted { $0.removedAt > $1.removedAt }
    }

    public func matches(_ query: String) -> Bool {
        let words = query.split(separator: " ")
        guard !words.isEmpty else { return true }
        let text = blocks.map(\.text).joined(separator: "\n")
        return words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}
