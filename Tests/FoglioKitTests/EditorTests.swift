import AppKit
import FoglioCore
import Testing
@testable import FoglioKit

@MainActor
@Suite(.serialized) struct EditorTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("foglio-\(UUID())")

    private func make(_ blocks: [Block], hide: Bool = false) -> (MemoStore, EditorModel, MemoTextView) {
        let store = MemoStore(storage: MemoStorage(root: root))
        let memo = store.create(color: .sky, blocks: blocks)
        store.update(memo.id) { $0.hideCompleted = hide }
        let editor = EditorModel(memoID: memo.id, store: store, baseSize: 14)
        editor.scrollView.frame = NSRect(x: 0, y: 0, width: 300, height: 400)
        return (store, editor, editor.textView)
    }

    private func type(_ s: String, _ v: MemoTextView) {
        for c in s { c == "\n" ? v.insertNewline(nil) : v.insertText(String(c), replacementRange: NSRange(location: NSNotFound, length: 0)) }
    }

    private func outline(_ v: MemoTextView) -> [String] {
        v.blocks.map { "\($0.kind.rawValue)\($0.indent > 0 ? "\($0.indent)" : "")\($0.done ? "✓" : ""):\($0.text)" }
    }

    private func caret(_ v: MemoTextView, _ n: Int) { v.setSelectedRange(NSRange(location: n, length: 0)) }

    @Test func renderAndParseAreInverse() {
        let blocks = [Block(.title, "Titolo"), Block(), Block(.heading, "H"),
                      Block(.todo, indent: 2, done: true, completedAt: .now, runs: [Run("x", .init(bold: true, italic: true, size: .large)), Run(" y", link: "https://a.it/")]),
                      Block(.number, "n"), Block(.bullet, ""), Block(.body, "fine")]
        let back = DocumentCodec.parse(DocumentCodec.render(blocks, theme: EditorTheme()))
        #expect(back.map(\.kind) == blocks.map(\.kind) && back.map(\.runs) == blocks.map(\.runs))
        #expect(back[3] == blocks[3])
    }

    @Test func typingShortcutsAndLists() {
        let (_, _, v) = make([Block()])
        type("# Spesa\n[] latte\npane\n\nfine", v)
        #expect(outline(v) == ["title:Spesa", "todo:latte", "todo:pane", "body:fine"])
        type("\n- a\nb\n\n1. uno\ndue", v)
        #expect(outline(v) == ["title:Spesa", "todo:latte", "todo:pane", "body:fine",
                               "bullet:a", "bullet:b", "number:uno", "number:due"])
        #expect(v.ordinal(at: (v.string as NSString).range(of: "due").location) == 2)
    }

    @Test func enterSplitsAndInsertsBefore() {
        let (_, _, v) = make([Block(.todo, "abcd", done: true)])
        caret(v, 3); v.insertNewline(nil)
        #expect(outline(v) == ["todo✓:ab", "todo:cd"])
        caret(v, 1); v.insertNewline(nil)
        #expect(outline(v) == ["todo:", "todo✓:ab", "todo:cd"])
    }

    @Test func tabIndentsAndBackspaceExits() {
        let (_, _, v) = make([Block(.todo, "a")])
        v.insertTab(nil); #expect(outline(v) == ["todo1:a"])
        caret(v, 1)
        v.deleteBackward(nil); #expect(outline(v) == ["todo:a"])
        v.deleteBackward(nil); #expect(outline(v) == ["body:a"])
    }

    @Test func boldSurvivesTypingAndUndo() {
        let (_, _, v) = make([Block(.body, "uno due")])
        v.setSelectedRange(NSRange(location: 4, length: 3))
        v.toggleStyle(\.bold)
        #expect(v.blocks[0].runs == [Run("uno "), Run("due", .init(bold: true))])
        #expect((v.textStorage!.attribute(.font, at: 5, effectiveRange: nil) as! NSFont).fontDescriptor.symbolicTraits.contains(.bold))
        v.undoManager!.undo()
        #expect(v.blocks[0].runs == [Run("uno due")])
        #expect(!(v.textStorage!.attribute(.font, at: 5, effectiveRange: nil) as! NSFont).fontDescriptor.symbolicTraits.contains(.bold))
        caret(v, 7); v.toggleStyle(\.italic); type("xy", v)
        #expect(v.blocks[0].runs.last == Run("xy", .init(italic: true)))
    }

    @Test func toggleTaskIsUndoable() {
        let (store, e, v) = make([Block(.todo, "a"), Block(.todo, "b")])
        let id = v.blocks[1].id
        store.toggleTask(id, in: e.memoID)
        #expect(outline(v) == ["todo:a", "todo✓:b"] && v.blocks[1].completedAt != nil)
        v.undoManager!.undo()
        #expect(outline(v) == ["todo:a", "todo:b"])
        v.undoManager!.redo()
        #expect(outline(v) == ["todo:a", "todo✓:b"] && v.blocks[1].id == id)
    }

    @Test func removeRestoreAndUndoNeverLoseTasks() {
        let (store, e, v) = make([Block(.todo, "a", done: true), Block(.todo, "b"), Block(.todo, "c", done: true)])
        let memo = { store.memo(e.memoID)! }
        e.removeCompleted()
        #expect(outline(v) == ["todo:b"] && memo().recoverable.count == 2)
        v.undoManager!.undo(); e.sync()
        #expect(outline(v).count == 3 && memo().recoverable.isEmpty)
        v.undoManager!.redo(); e.sync()
        #expect(outline(v) == ["todo:b"] && memo().recoverable.count == 2)
        e.undoRemoval()
        #expect(outline(v) == ["todo✓:a", "todo:b", "todo✓:c"] && memo().recoverable.isEmpty)
        e.removeCompleted()
        e.restore(memo().recoverable, keepDone: false)
        #expect(outline(v) == ["todo:a", "todo:b", "todo:c"])
    }

    @Test func removingEverythingLeavesAnEditableMemo() {
        let (_, e, v) = make([Block(.todo, "a", done: true)])
        e.removeCompleted()
        #expect(outline(v) == ["body:"])
        type("ok", v); #expect(outline(v) == ["body:ok"])
    }

    @Test func hiddenRowsCollapseAndAreSkipped() {
        let (_, e, v) = make([Block(.todo, "a"), Block(.todo, "b", done: true), Block(.todo, "c")])
        func height() -> CGFloat { v.layoutManager!.ensureLayout(for: v.textContainer!); return v.layoutManager!.usedRect(for: v.textContainer!).height }
        let full = height()
        e.toggleHideCompleted()
        #expect(abs(height() - full * 2 / 3) < 3)
        #expect(outline(v).count == 3)
        caret(v, 2); v.moveRight(nil)
        #expect(v.selectedRange().location == 7)
        v.moveLeft(nil)
        #expect(v.selectedRange().location == 2)
        v.deleteForward(nil)
        #expect(outline(v) == ["todo:a", "todo✓:b", "todo:c"])
        e.toggleHideCompleted()
        #expect(abs(height() - full) < 1)
    }

    @Test func backspaceNeverDeletesHiddenRows() {
        let (_, _, v) = make([Block(.todo, "a"), Block(.todo, "b", done: true), Block()], hide: true)
        caret(v, v.string.utf16.count)
        v.deleteBackward(nil)
        #expect(outline(v) == ["todo:a", "todo✓:b"])
        #expect(v.selectedRange().location == 2)
    }

    @Test func hidingEverythingKeepsALine() {
        let (_, e, v) = make([Block(.todo, "a", done: true)])
        e.toggleHideCompleted()
        #expect(outline(v) == ["todo✓:a", "body:"])
    }

    @Test func joiningLinesRemovesStrayMarker() {
        let (_, _, v) = make([Block(.body, "a"), Block(.todo, "b")])
        caret(v, 1); v.deleteForward(nil)
        #expect(outline(v) == ["body:ab"] && v.string == "ab")
        v.undoManager!.undo()
        #expect(outline(v) == ["body:a", "todo:b"])
    }

    @Test func moveRows() {
        let (_, _, v) = make([Block(.todo, "a"), Block(.todo, "b"), Block(.title, "c")])
        caret(v, 2); v.moveParagraphs(up: false)
        #expect(outline(v) == ["todo:b", "todo:a", "title:c"])
        v.moveParagraphs(up: false)
        #expect(outline(v) == ["todo:b", "title:c", "todo:a"])
        v.moveParagraphs(up: true); v.moveParagraphs(up: true)
        #expect(outline(v) == ["todo:a", "todo:b", "title:c"])
        #expect(v.selectedRange().location == 2)
        v.undoManager!.undo()
    }

    @Test func copyPasteKeepsFormattingWithNewIdentity() {
        let (_, _, v) = make([Block(.todo, "a", done: true), Block(.body, runs: [Run("b", .init(bold: true))])])
        let pb = NSPasteboard(name: .init("foglio-\(UUID())")); defer { pb.releaseGlobally() }
        v.selectAll(nil)
        pb.declareTypes(v.writablePasteboardTypes, owner: nil)
        for t in v.writablePasteboardTypes { #expect(v.writeSelection(to: pb, type: t)) }
        #expect(pb.string(forType: .string) == "- [x] a\nb")
        caret(v, v.string.utf16.count); v.insertNewline(nil)
        #expect(v.readSelection(from: pb, type: .memoBlocks))
        #expect(outline(v) == ["todo✓:a", "body:b", "todo✓:a", "body:b"])
        #expect(Set(v.blocks.map(\.id)).count == 4 && v.blocks[3].runs[0].style.bold)
        #expect(v.readSelection(from: pb, type: .rtf))
    }

    @Test func importRichText() {
        let html = "<b>Forte</b> e <i>lieve</i><ul><li>uno</li><li>due</li></ul>"
        let rich = try! NSAttributedString(data: Data(html.utf8), options: [.documentType: NSAttributedString.DocumentType.html], documentAttributes: nil)
        let b = DocumentCodec.importRich(rich)
        #expect(b[0].runs.first?.style.bold == true && b[0].runs.last?.style.italic == true)
        #expect(b.dropFirst().map(\.kind) == [.bullet, .bullet] && b[1].text == "uno")
    }

    @Test func saveAndReload() throws {
        let (store, e, v) = make([Block()])
        type("[] città 🏙️", v)
        #expect(store.flush())
        let again = MemoStore(storage: MemoStorage(root: root)); try again.load()
        #expect(again.memo(e.memoID)?.tasks.first?.text == "città 🏙️")
    }

    @Test func failedSaveIsReportedAndRetried() throws {
        let (store, _, v) = make([Block()])
        try Data().write(to: root)               // a file in place of the folder
        type("x", v)
        #expect(!store.flush() && store.saveError != nil)
        try FileManager.default.removeItem(at: root)
        #expect(store.flush() && store.saveError == nil)
    }

    @Test func trashDuplicateReorder() {
        let (store, e, _) = make([Block(.body, "a")])
        let copy = store.duplicate(e.memoID)!
        #expect(copy.title == "a" && store.active.count == 2)
        store.move(copy.id, onto: e.memoID)
        #expect(store.active.map(\.id) == [e.memoID, copy.id])
        store.trash(copy.id); #expect(store.trashed.count == 1 && store.active.count == 1)
        store.untrash(copy.id); #expect(store.active.count == 2)
    }

    @Test func textWrapsToTheVisibleWidth() {
        let (_, e, v) = make([Block(.body, String(repeating: "parola ", count: 30))])
        for width in [230.0, 600, 320] {
            e.scrollView.setFrameSize(NSSize(width: width, height: 300)); e.scrollView.tile()
            #expect(v.frame.width == width && v.textContainer!.size.width == width - 36)
        }
    }

    @Test func markerIsCenteredOnTheFirstLine() {
        let (_, _, v) = make([Block(.body, "x"), Block(.todo, "abc"), Block(.todo, "")])
        let l = v.layoutManager as! MemoLayoutManager; l.ensureLayout(for: v.textContainer!)
        let m = DocumentCodec.marker(in: v.textStorage!, at: 2)!
        let g = l.glyphIndexForCharacter(at: 3), font = v.theme.font(.todo, .init())
        let baseline = l.lineFragmentRect(forGlyphAt: g, effectiveRange: nil).minY + l.location(forGlyphAt: g).y
        #expect(abs(l.markerFrame(at: 2, marker: m).midY - (baseline - font.capHeight / 2)) < 0.6)
        // An empty item keeps its checkbox at the same height as the others.
        let empty = DocumentCodec.marker(in: v.textStorage!, at: 7)!
        let a = l.lineFragmentRect(forGlyphAt: g, effectiveRange: nil), b = l.lineFragmentRect(forGlyphAt: l.glyphIndexForCharacter(at: 7), effectiveRange: nil)
        #expect(abs((l.markerFrame(at: 2, marker: m).midY - a.minY) - (l.markerFrame(at: 7, marker: empty).midY - b.minY)) < 0.6)
    }
}
