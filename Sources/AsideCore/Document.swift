import Foundation

/// Highlight color.
public enum Highlight: String, Codable, CaseIterable, Sendable {
    case yellow, green, blue, pink
}

/// Relative text size. `normal` follows the app's base size.
public enum TextSize: String, Codable, CaseIterable, Sendable {
    case small, normal, large, huge

    public var scale: Double {
        switch self {
        case .small: 0.85
        case .normal: 1
        case .large: 1.25
        case .huge: 1.6
        }
    }

    public func stepped(by delta: Int) -> TextSize {
        let all = Self.allCases
        let index = all.firstIndex(of: self)! + delta
        return all[min(max(index, 0), all.count - 1)]
    }
}

/// Style of a run of text.
public struct InlineStyle: Hashable, Codable, Sendable {
    public var bold = false
    public var italic = false
    public var underline = false
    public var strike = false
    public var highlight: Highlight?
    public var size: TextSize = .normal

    public init(bold: Bool = false, italic: Bool = false, underline: Bool = false, strike: Bool = false,
                highlight: Highlight? = nil, size: TextSize = .normal) {
        self.bold = bold; self.italic = italic; self.underline = underline; self.strike = strike
        self.highlight = highlight; self.size = size
    }

    private enum Key: String, CodingKey { case bold, italic, underline, strike, highlight, size }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        bold = try c.decodeIfPresent(Bool.self, forKey: .bold) ?? false
        italic = try c.decodeIfPresent(Bool.self, forKey: .italic) ?? false
        underline = try c.decodeIfPresent(Bool.self, forKey: .underline) ?? false
        strike = try c.decodeIfPresent(Bool.self, forKey: .strike) ?? false
        highlight = try c.decodeIfPresent(Highlight.self, forKey: .highlight)
        size = try c.decodeIfPresent(TextSize.self, forKey: .size) ?? .normal
    }

    /// Writes only non-default values, so files stay readable.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        if bold { try c.encode(true, forKey: .bold) }
        if italic { try c.encode(true, forKey: .italic) }
        if underline { try c.encode(true, forKey: .underline) }
        if strike { try c.encode(true, forKey: .strike) }
        try c.encodeIfPresent(highlight, forKey: .highlight)
        if size != .normal { try c.encode(size, forKey: .size) }
    }
}

public struct Run: Hashable, Codable, Sendable {
    public var text: String
    public var style: InlineStyle
    public var link: String?

    public init(_ text: String, _ style: InlineStyle = .init(), link: String? = nil) {
        self.text = text; self.style = style; self.link = link
    }
}

public enum BlockKind: String, Codable, Sendable {
    case body, title, heading, bullet, number, todo

    public var isList: Bool { self == .bullet || self == .number || self == .todo }
}

/// A paragraph of the memo. Lists, tasks and the editor all work on this unit.
public struct Block: Hashable, Codable, Identifiable, Sendable {
    public static let maxIndent = 4

    public var id: UUID
    public var kind: BlockKind
    public var indent: Int
    public var done: Bool
    public var completedAt: Date?
    public var runs: [Run]

    public init(id: UUID = UUID(), _ kind: BlockKind = .body, indent: Int = 0, done: Bool = false,
                completedAt: Date? = nil, runs: [Run] = []) {
        self.id = id; self.kind = kind; self.indent = indent; self.done = done
        self.completedAt = completedAt; self.runs = runs
    }

    public init(_ kind: BlockKind = .body, _ text: String, done: Bool = false, indent: Int = 0) {
        self.init(kind, indent: indent, done: done, runs: text.isEmpty ? [] : [Run(text)])
    }

    private enum Key: String, CodingKey { case id, kind, indent, done, completedAt, runs }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decode(BlockKind.self, forKey: .kind)
        indent = min(max(try c.decodeIfPresent(Int.self, forKey: .indent) ?? 0, 0), Self.maxIndent)
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        runs = try c.decodeIfPresent([Run].self, forKey: .runs) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        if indent > 0 { try c.encode(indent, forKey: .indent) }
        if done { try c.encode(true, forKey: .done) }
        try c.encodeIfPresent(completedAt, forKey: .completedAt)
        if !runs.isEmpty { try c.encode(runs, forKey: .runs) }
    }

    public var text: String { runs.map(\.text).joined() }
    public var length: Int { runs.reduce(0) { $0 + $1.text.utf16.count } }
    public var isOpenTask: Bool { kind == .todo && !done }
    public var isDoneTask: Bool { kind == .todo && done }

    /// Changes the kind and clears state that no longer makes sense for it.
    public mutating func convert(to newKind: BlockKind) {
        kind = newKind
        if newKind != .todo { done = false; completedAt = nil }
        if !newKind.isList { indent = 0 }
    }

    /// Splits the runs at a UTF-16 offset.
    public func split(at offset: Int) -> (head: [Run], tail: [Run]) {
        var head: [Run] = [], tail: [Run] = [], left = offset
        for run in runs {
            let text = run.text as NSString
            if left >= text.length { head.append(run) }
            else if left <= 0 { tail.append(run) }
            else {
                head.append(Run(text.substring(to: left), run.style, link: run.link))
                tail.append(Run(text.substring(from: left), run.style, link: run.link))
            }
            left -= text.length
        }
        return (head, tail)
    }
}

/// Pure operations on the document.
public enum BlockOps {
    /// Applies a kind to the blocks; if they all have it already, returns to plain text.
    public static func toggle(_ kind: BlockKind, in blocks: [Block]) -> [Block] {
        let target: BlockKind = blocks.allSatisfy { $0.kind == kind } ? .body : kind
        return blocks.map { var b = $0; b.convert(to: target); return b }
    }

    public static func indent(_ blocks: [Block], by delta: Int) -> [Block] {
        blocks.map { block in
            guard block.kind.isList else { return block }
            var b = block
            b.indent = min(max(b.indent + delta, 0), Block.maxIndent)
            return b
        }
    }

    /// Inserts blocks in place of the selection from `start` (in the first block) to `end` (in the last).
    /// Returns the result and the cursor position.
    public static func insert(_ pasted: [Block], into target: [Block], start: Int, end: Int)
        -> (blocks: [Block], caretBlock: Int, caretOffset: Int) {
        guard let first = target.first, let last = target.last, var head = pasted.first else {
            return (target, 0, start)
        }
        let before = first.split(at: start).head
        let after = last.split(at: end).tail
        var rest = Array(pasted.dropFirst())

        // Plain lines pasted into a list become items of that list.
        if first.kind.isList, pasted.allSatisfy({ $0.kind == .body }) {
            rest = rest.map { var b = $0; b.kind = first.kind; b.indent = first.indent; return b }
        }
        // The first block keeps its own kind only if the destination line is empty.
        if !before.isEmpty || first.kind != .body || (pasted.count == 1 && !after.isEmpty) {
            var merged = first
            merged.runs = before + head.runs
            head = merged
        }
        var result = [head] + rest
        let caret = result[result.count - 1].length
        result[result.count - 1].runs += after
        return (result, result.count - 1, caret)
    }

    /// Ordinal of a numbered item.
    public static func ordinal(of index: Int, in blocks: [Block]) -> Int {
        let level = blocks[index].indent
        var count = 1, i = index - 1
        while i >= 0, blocks[i].kind.isList, blocks[i].indent >= level {
            if blocks[i].indent == level {
                guard blocks[i].kind == .number else { break }
                count += 1
            }
            i -= 1
        }
        return count
    }

    /// Puts removed tasks back in their original position, as far as possible.
    public static func restore(_ tasks: [ArchivedTask], into blocks: [Block], keepDone: Bool) -> [Block] {
        var result = blocks
        let present = Set(blocks.map(\.id))
        for task in tasks.sorted(by: { $0.index < $1.index }) where !present.contains(task.block.id) {
            var block = task.block
            if !keepDone { block.done = false; block.completedAt = nil }
            result.insert(block, at: min(task.index, result.count))
        }
        // The empty line left by a cleared memo is no longer needed.
        if blocks.count == 1, blocks[0].kind == .body, blocks[0].runs.isEmpty, result.count > 1 {
            result.removeAll { $0.id == blocks[0].id }
        }
        return result
    }
}
