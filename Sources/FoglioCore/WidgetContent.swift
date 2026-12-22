import Foundation

/// What goes into a widget, separate from how it is drawn.
public enum WidgetContent {
    /// Which memos the "To Do" widget draws tasks from.
    public enum Scope: Codable, Hashable, Sendable {
        case all, memos(Set<UUID>), color(MemoColor)

        public func includes(_ memo: Memo) -> Bool {
            switch self {
            case .all: true
            case .memos(let ids): ids.isEmpty || ids.contains(memo.id)   // nothing chosen yet: show everything
            case .color(let color): memo.color == color
            }
        }
    }

    /// Lines after the title, without completed tasks. `hidden` counts those left out for lack of space.
    public static func rows(of memo: Memo, limit: Int) -> (shown: [Block], hidden: Int) {
        let filled = memo.blocks.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        // A memo that starts with a task uses it as its title, but it must still be possible to tick it.
        let rest = (filled.first?.kind == .todo ? filled : Array(filled.dropFirst()))
        let all = rest.filter { !$0.isDoneTask }
        // The "+N" notice takes up a line.
        let shown = all.count > limit ? Array(all.prefix(max(0, limit - 1))) : all
        return (shown, all.count - shown.count)
    }

    /// The first tasks of each memo, taken in turn and then put back in memo order.
    public static func mixed(_ memos: [Memo], limit: Int) -> [(memo: Memo, task: Block)] {
        var counts = memos.map { _ in 0 }, left = limit, grew = true
        while grew && left > 0 {
            grew = false
            for i in memos.indices where left > 0 && counts[i] < memos[i].openTasks.count {
                counts[i] += 1; left -= 1; grew = true
            }
        }
        return zip(memos, counts).flatMap { memo, n in memo.openTasks.prefix(n).map { (memo, $0) } }
    }

    public struct Group: Identifiable, Sendable {
        public let memo: Memo
        public let shown: [Block]
        public let hidden: Int
        public var id: UUID { memo.id }
    }

    /// Shares `lines` lines among memos with open tasks, in turn, so the first does not take all the space.
    public static func groups(_ memos: [Memo], lines: Int) -> (groups: [Group], hiddenMemos: Int) {
        let source = memos.filter { !$0.openTasks.isEmpty }
        // Title, tasks and, if needed, a "+N" line.
        func cost(_ shown: Int, of total: Int) -> Int { 1 + shown + (shown < total ? 1 : 0) }

        func fit(_ budget: Int) -> [Int] {
            var counts: [Int] = [], used = 0
            for memo in source {
                let c = cost(1, of: memo.openTasks.count)
                guard used + c <= budget else { break }
                counts.append(1); used += c
            }
            var grew = true
            while grew {
                grew = false
                for i in counts.indices where counts[i] < source[i].openTasks.count {
                    let total = source[i].openTasks.count
                    let extra = cost(counts[i] + 1, of: total) - cost(counts[i], of: total)
                    if used + extra <= budget { counts[i] += 1; used += extra; grew = true }
                }
            }
            return counts
        }

        var counts = fit(lines)
        if counts.count < source.count { counts = fit(lines - 1) }   // room for "more memos"
        let groups = zip(source, counts).map { memo, n in
            Group(memo: memo, shown: Array(memo.openTasks.prefix(n)), hidden: memo.openTasks.count - n)
        }
        return (groups, source.count - groups.count)
    }
}
