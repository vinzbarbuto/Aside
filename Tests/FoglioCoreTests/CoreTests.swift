import Foundation
import Testing
@testable import FoglioCore

private func tempStorage() -> MemoStorage {
    MemoStorage(root: FileManager.default.temporaryDirectory.appendingPathComponent("foglio-\(UUID())"))
}

@Suite struct StorageTests {
    @Test func roundTripPreservesEverything() throws {
        let s = tempStorage(); defer { try? FileManager.default.removeItem(at: s.root) }
        var m = Memo()
        m.color = .teal; m.hideCompleted = true; m.inWidget = true; m.window.floating = true; m.order = -3
        m.blocks = [Block(.title, "Perché 👩‍👩‍👧"),
                    Block(.todo, indent: 2, done: true, completedAt: Date(timeIntervalSince1970: 1000),
                          runs: [Run("a", .init(bold: true, highlight: .pink, size: .huge)), Run("b", link: "https://x.it")])]
        m.archive = [ArchivedTask(block: Block(.todo, "via", done: true), index: 1, removedAt: Date(timeIntervalSince1970: 5))]
        m.createdAt = Date(timeIntervalSince1970: 10); m.modifiedAt = Date(timeIntervalSince1970: 20)
        try s.save(m)
        #expect(try s.loadAll().memos == [m])
    }

    @Test func damagedFileIsSetAsideNotLost() throws {
        let s = tempStorage(); defer { try? FileManager.default.removeItem(at: s.root) }
        try s.save(Memo())
        let bad = s.root.appendingPathComponent("Memos/bad.json")
        try Data("{rotto".utf8).write(to: bad)
        let readOnly = try s.loadAll(quarantine: false)
        #expect(readOnly.damaged == ["bad.json"] && FileManager.default.fileExists(atPath: bad.path))
        let r = try s.loadAll()
        #expect(r.memos.count == 1 && r.damaged == ["bad.json"])
        let kept = try FileManager.default.contentsOfDirectory(atPath: s.root.appendingPathComponent("Danneggiati").path)
        #expect(kept.count == 1)
    }

    @Test func newerFormatIsLeftUntouched() throws {
        let s = tempStorage(); defer { try? FileManager.default.removeItem(at: s.root) }
        var m = Memo(); m.version = 99
        try s.save(m)
        let r = try s.loadAll()
        #expect(r.memos.isEmpty && r.newer.count == 1)
        #expect(try s.loadAll().newer.count == 1)
    }

    @Test func deleteIsIdempotent() throws {
        let s = tempStorage(); defer { try? FileManager.default.removeItem(at: s.root) }
        let m = Memo(); try s.save(m); try s.delete(m.id); try s.delete(m.id)
        #expect(try s.loadAll().memos.isEmpty)
    }
}

@Suite struct BlockTests {
    @Test func toggleKind() {
        let a = [Block(.body, "a"), Block(.todo, "b", done: true)]
        let t = BlockOps.toggle(.bullet, in: a)
        #expect(t.map(\.kind) == [.bullet, .bullet] && !t[1].done)
        #expect(BlockOps.toggle(.bullet, in: t).map(\.kind) == [.body, .body])
    }

    @Test func numberingRestartsAndNests() {
        let b = [Block(.number, "1"), Block(.number, "1.1", indent: 1), Block(.number, "1.2", indent: 1),
                 Block(.number, "2"), Block(.body, "x"), Block(.number, "1")]
        #expect([0, 1, 2, 3, 5].map { BlockOps.ordinal(of: $0, in: b) } == [1, 1, 2, 2, 1])
    }

    @Test func pasteInsideList() {
        let r = BlockOps.insert([Block(.body, "x"), Block(.body, "y")], into: [Block(.todo, "ab")], start: 1, end: 1)
        #expect(r.blocks.map(\.text) == ["ax", "yb"] && r.blocks.map(\.kind) == [.todo, .todo])
        #expect(r.caretBlock == 1 && r.caretOffset == 1)
    }

    @Test func pasteIntoEmptyLineKeepsKinds() {
        let r = BlockOps.insert([Block(.title, "T"), Block(.todo, "y")], into: [Block()], start: 0, end: 0)
        #expect(r.blocks.map(\.kind) == [.title, .todo])
    }

    @Test func restoreGoesBackInPlace() {
        let all = [Block(.todo, "a", done: true), Block(.todo, "b"), Block(.todo, "c", done: true)]
        let gone = [ArchivedTask(block: all[2], index: 2), ArchivedTask(block: all[0], index: 0)]
        #expect(BlockOps.restore(gone, into: [all[1]], keepDone: true) == all)
        #expect(BlockOps.restore(gone, into: all, keepDone: true) == all)
        #expect(BlockOps.restore(gone, into: [Block()], keepDone: false).map(\.done) == [false, false])
    }

    @Test func markdown() {
        let b = [Block(.title, "T"), Block(.todo, "fatto", done: true), Block(.todo, "sub", indent: 1), Block(.number, "n"),
                 Block(runs: [Run("ciao "), Run("mondo ", .init(bold: true)), Run("!")])]
        #expect(Markdown.export(b) == "# T\n- [x] fatto\n    - [ ] sub\n1. n\nciao **mondo** !")
        let p = Markdown.parse("# T\r\n- [x] fatto\n    - [ ] sub\n1. n\nciao")
        #expect(p.map(\.kind) == [.title, .todo, .todo, .number, .body])
        #expect(p.map(\.indent) == [0, 0, 1, 0, 0] && p[1].done && p[1].text == "fatto")
    }

    @Test func titleAndSearch() {
        var m = Memo()
        #expect(m.title == "Nuovo memo" && m.isEmpty)
        m.blocks = [Block(), Block(.title, "Caffè"), Block(.todo, "Comprare latte")]
        #expect(m.title == "Caffè" && m.preview == "Comprare latte")
        #expect(m.matches("caffe LATTE") && !m.matches("tè verde"))
    }
}
