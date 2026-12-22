import Foundation
import Testing
@testable import AsideCore

@Suite struct WidgetTests {
    private func memo(_ title: String, open: Int, done: Int = 0) -> Memo {
        var m = Memo()
        m.blocks = [Block(.title, title)] + (0..<done).map { Block(.todo, "Done \($0)", done: true) } + (0..<open).map { Block(.todo, "Open \($0)") }
        return m
    }

    @Test func requestsAreAppliedInOrder() throws {
        let inbox = WidgetInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent("aside-\(UUID())"))
        var m = memo("A", open: 1)
        let task = m.openTasks[0].id
        try inbox.add(TaskRequest(memo: m.id, task: task, done: false, date: .init(timeIntervalSince1970: 20)))
        try inbox.add(TaskRequest(memo: m.id, task: task, done: true, date: .init(timeIntervalSince1970: 10)))
        try Data("broken".utf8).write(to: inbox.folder.appendingPathComponent("x.json"))
        let pending = inbox.pending()
        #expect(pending.map(\.request.done) == [true, false])
        m.apply(pending[0].request)
        #expect(m.openTasks.isEmpty && m.tasks[0].completedAt == .init(timeIntervalSince1970: 10))
        m.apply(pending[1].request)
        #expect(m.openTasks.count == 1 && m.tasks[0].completedAt == nil)
        inbox.remove(pending.map(\.file))
        #expect(inbox.pending().isEmpty)
    }

    @Test func rowsLeaveOutCompletedTasks() {
        var m = memo("A", open: 6, done: 3)
        var r = WidgetContent.rows(of: m, limit: 5)
        #expect(r.shown.count == 4 && r.hidden == 2 && r.shown.allSatisfy { !$0.done })
        m.apply(TaskRequest(memo: m.id, task: m.openTasks[0].id, done: true))
        r = WidgetContent.rows(of: m, limit: 5)
        #expect(r.shown.count == 5 && r.hidden == 0 && r.shown[0].text == "Open 1")
        // Without a title, the first task must still be tickable.
        m.blocks = [Block(.todo, "Only")]
        #expect(WidgetContent.rows(of: m, limit: 5).shown.count == 1)
    }

    @Test func scopeSelectsMemos() {
        var a = memo("A", open: 1), b = memo("B", open: 1)
        a.color = .sky; b.color = .rose
        func titles(_ s: WidgetContent.Scope) -> [String] { [a, b].filter(s.includes).map(\.title) }
        #expect(titles(.all) == ["A", "B"] && titles(.memos([])) == ["A", "B"])
        #expect(titles(.memos([b.id])) == ["B"] && titles(.color(.sky)) == ["A"] && titles(.color(.teal)) == [])
    }

    @Test func choicesAreKeptPerSize() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("aside-\(UUID())")
        var a = memo("A", open: 1), b = memo("B", open: 1), c = memo("C", open: 1)
        a.order = 1; b.order = 2; c.order = 3
        a.modifiedAt = .distantPast; b.modifiedAt = .distantPast
        let memos = [c, a, b]
        var choices = WidgetChoices.load(root: root)
        #expect(choices.featured(.small, in: memos)?.title == "C")
        choices.showNext(.small, in: memos)
        #expect(choices.featured(.small, in: memos)?.title == "A" && choices.featured(.large, in: memos)?.title == "C")
        choices.showNext(.small, in: memos)
        choices[tasks: .large] = .color(.sky)
        choices[tasks: .medium] = .memos([a.id])
        try choices.save(root: root)
        let again = WidgetChoices.load(root: root)
        #expect(again == choices && again.featured(.small, in: memos)?.title == "B" && again[tasks: .large] == .color(.sky))
        #expect(WidgetInbox(root: root).pending().isEmpty)
        // A deleted memo falls back to the automatic choice.
        #expect(again.featured(.small, in: [a, c])?.title == "C")
    }

    @Test func dataOfTheOldAppIsCopiedOnce() throws {
        let files = FileManager.default
        let base = files.temporaryDirectory.appendingPathComponent("aside-\(UUID())")
        let old = base.appendingPathComponent("Foglio"), new = base.appendingPathComponent("Aside")
        #expect(try !Migration.copyData(from: old, to: new) && !files.fileExists(atPath: new.path))
        try MemoStorage(root: old).save(memo("A", open: 2))
        let saved = try MemoStorage(root: old).loadAll().memos
        #expect(try saved.count == 1 && Migration.copyData(from: old, to: new))
        #expect(try MemoStorage(root: new).loadAll().memos == saved && MemoStorage(root: old).loadAll().memos == saved)
        #expect(try files.contentsOfDirectory(atPath: base.path).sorted() == ["Aside", "Foglio"])
        // From here on the two folders are independent.
        try MemoStorage(root: old).save(memo("B", open: 1))
        #expect(try !Migration.copyData(from: old, to: new) && MemoStorage(root: new).loadAll().memos == saved)
    }

    @Test func mixedTakesFromEveryMemo() {
        let memos = [memo("A", open: 5), memo("B", open: 1), memo("C", open: 3)]
        #expect(WidgetContent.mixed(memos, limit: 4).map(\.memo.title) == ["A", "A", "B", "C"])
        #expect(WidgetContent.mixed(memos, limit: 20).count == 9)
    }

    @Test func groupsAlwaysFitAndLoseNothing() {
        for a in 0...9 { for b in 0...9 { for c in 0...4 { for lines in 3...12 {
            let memos = [memo("A", open: a), memo("B", open: b), memo("C", open: c), memo("D", open: 1)]
            let r = WidgetContent.groups(memos, lines: lines)
            let used = r.groups.reduce(0) { $0 + 1 + $1.shown.count + ($1.hidden > 0 ? 1 : 0) } + (r.hiddenMemos > 0 ? 1 : 0)
            #expect(used <= lines)
            #expect(r.groups.count + r.hiddenMemos == memos.filter { !$0.openTasks.isEmpty }.count)
            #expect(r.groups.allSatisfy { $0.shown.count + $0.hidden == $0.memo.openTasks.count && $0.hidden != 1 })
        } } } }
    }
}
