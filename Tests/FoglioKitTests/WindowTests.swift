import AppKit
import FoglioCore
import Testing
@testable import FoglioKit

/// Eventi reali di mouse e tastiera, inviati alla finestra come fa AppKit.
@MainActor
@Suite(.serialized) struct WindowTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("foglio-\(UUID())")

    private func open(_ blocks: [Block]) -> (MemoStore, WindowManager, MemoWindowController) {
        _ = NSApplication.shared
        let store = MemoStore(storage: MemoStorage(root: root))
        let manager = WindowManager(store: store, preferences: Preferences(defaults: UserDefaults(suiteName: "foglio-test")!))
        let memo = store.create(color: .teal, blocks: blocks)
        let c = manager.open(memo.id)!
        c.window!.contentView!.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.1)
        return (store, manager, c)
    }

    private func click(_ c: MemoWindowController, _ p: NSPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            c.window!.sendEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: c.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
    }

    private func key(_ c: MemoWindowController, _ s: String, _ code: UInt16) {
        c.window!.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: c.window!.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!)
    }

    private func checkbox(_ v: MemoTextView, _ location: Int) -> NSPoint {
        let l = v.layoutManager as! MemoLayoutManager
        let f = l.markerFrame(at: location, marker: DocumentCodec.marker(in: v.textStorage!, at: location)!)
        return v.convert(NSPoint(x: f.midX + v.textContainerOrigin.x, y: f.midY + v.textContainerOrigin.y), to: nil)
    }

    @Test func clickingTheCircleTogglesOnlyThatTask() {
        let (store, _, c) = open([Block(.todo, "a"), Block(.todo, "b")]); defer { c.window!.close() }
        let v = c.model.editor.textView
        click(c, checkbox(v, 3))
        #expect(v.blocks.map(\.done) == [false, true])
        RunLoop.main.run(until: .now + 0.7)
        #expect(v.animator.value(v.blocks[1].id, .check) == nil)
        #expect(store.memo(c.memoID)!.openTasks.map(\.text) == ["a"])
        click(c, checkbox(v, 3))
        #expect(v.blocks.map(\.done) == [false, false])
        NSApp.mainMenu = MainMenu.build()
        c.window!.makeFirstResponder(v)
        let undo = NSApp.mainMenu!.items[2].submenu!.items[0]
        #expect(v.validateUserInterfaceItem(undo))
        #expect(NSApp.sendAction(undo.action!, to: v, from: undo))
        #expect(v.blocks.map(\.done) == [false, true])
    }

    @Test func completingWithHideOnCollapsesAfterTheTick() {
        let (_, _, c) = open([Block(.todo, "a"), Block(.todo, "b")]); defer { c.window!.close() }
        let v = c.model.editor.textView
        c.toggleHideCompleted(nil)
        let m = { DocumentCodec.marker(in: v.textStorage!, at: 0)! }
        click(c, checkbox(v, 0))
        #expect(v.visibility(of: m()) == 1 || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        RunLoop.main.run(until: .now + 1.3)
        #expect(v.visibility(of: m()) == 0)
        #expect(v.layoutManager!.usedRect(for: v.textContainer!).height < 30)
    }

    @Test func realKeysTypeAndSplit() {
        let (_, _, c) = open([Block(.todo, "")]); defer { c.window!.close() }
        let v = c.model.editor.textView
        c.window!.makeFirstResponder(v)
        key(c, "a", 0); key(c, "\r", 36); key(c, "b", 11); key(c, "\t", 48)
        #expect(v.blocks.map(\.text) == ["a", "b"] && v.blocks.map(\.indent) == [0, 1])
    }

    @Test func checkboxesAreAccessible() {
        let (_, _, c) = open([Block(.todo, "latte", done: true), Block(.todo, "pane")]); defer { c.window!.close() }
        let v = c.model.editor.textView
        let boxes = (v.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }.filter { $0.accessibilityRole() == .checkBox }
        #expect(boxes.map { $0.accessibilityLabel() } == ["latte", "pane"])
        #expect(boxes.last?.accessibilityPerformPress() == true && v.blocks[1].done)
    }

    @Test func headerButtonsReceiveClicks() {
        let (store, _, c) = open([Block(.body, "x")])
        let h = c.window!.frame.height, w = c.window!.frame.width, id = c.memoID
        c.model.isHovering = true; RunLoop.main.run(until: .now + 0.1)   // i pulsanti compaiono col mouse sopra
        click(c, NSPoint(x: w - 48, y: h - 19)); RunLoop.main.run(until: .now + 0.2)
        #expect(store.memo(id)!.window.floating && c.window!.level == .floating)
        click(c, NSPoint(x: 21, y: h - 19)); RunLoop.main.run(until: .now + 0.4)
        #expect(!store.memo(id)!.window.isOpen && store.memo(id) != nil)
    }

    @Test func collapseSwitchAndRestoreFrame() {
        let (store, manager, c) = open([Block(.body, "x")])
        let first = c.memoID, frame = c.window!.frame
        c.setCollapsed(true, animated: false)
        #expect(c.window!.frame.height == 38 && c.window!.frame.maxY == frame.maxY)
        #expect(CGFloat(store.memo(first)!.window.height) == frame.height)
        c.setCollapsed(false, animated: false)
        #expect(c.window!.frame == frame)
        let second = store.create(color: .rose, blocks: [Block(.body, "y")])
        c.switchTo(second.id)
        #expect(c.memoID == second.id && manager.controller(for: first) == nil)
        #expect(!store.memo(first)!.window.isOpen && store.memo(second.id)!.window.isOpen)
        c.window!.close()
        let again = manager.open(first)!
        #expect(again.window!.frame == frame)
        again.window!.close()
    }

    @Test func emptyMemosAreDiscardedOnClose() {
        let (store, _, c) = open([Block()])
        c.window!.close()
        #expect(store.memos.isEmpty)
    }

    @Test func framesReturnOnScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1000, height: 800)
        let r = WindowManager.fit(NSRect(x: 5000, y: -900, width: 300, height: 300), screens: [screen], fallback: screen)
        #expect(screen.contains(r))
        #expect(WindowManager.fit(NSRect(x: 10, y: 10, width: 300, height: 300), screens: [screen], fallback: screen).origin == NSPoint(x: 10, y: 10))
    }

    @Test func closedWindowsAreReleased() async throws {
        weak var controller: MemoWindowController?
        weak var editor: MemoTextView?
        autoreleasepool {
            let (_, _, c) = open([Block(.body, "x")])
            controller = c; editor = c.model.editor.textView
            c.window!.close()
        }
        for _ in 0..<30 where controller != nil || editor != nil { try await Task.sleep(for: .milliseconds(100)) }
        let released = controller == nil && editor == nil
        #expect(released, "controller \(controller == nil) editor \(editor == nil)")
    }
}
