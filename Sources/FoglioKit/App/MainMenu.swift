import AppKit
import FoglioCore

/// App menus. Commands follow the responder chain: editor, memo window, app.
@MainActor
enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let m = NSMenu(title: title)
            items.forEach(m.addItem)
            let holder = NSMenuItem()
            holder.submenu = m
            main.addItem(holder)
            return m
        }
        func item(_ title: String, _ action: Selector?, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.tag = tag
            return i
        }
        func arrow(_ code: Int) -> String { String(UnicodeScalar(code)!) }
        let line = { NSMenuItem.separator() }
        typealias E = MemoTextView
        typealias W = MemoWindowController
        typealias A = AppDelegate

        _ = menu("Foglio", [
            item(tr("About Foglio"), #selector(NSApplication.orderFrontStandardAboutPanel(_:))), line(),
            item(tr("Settings…"), #selector(A.showSettings), ","), line(),
            item(tr("Hide Foglio"), #selector(NSApplication.hide), "h"),
            item(tr("Hide Others"), #selector(NSApplication.hideOtherApplications), "h", [.command, .option]),
            item(tr("Show All"), #selector(NSApplication.unhideAllApplications)), line(),
            item(tr("Quit Foglio"), #selector(NSApplication.terminate), "q"),
        ])
        _ = menu(tr("File"), [
            item(tr("New Memo"), #selector(A.newMemo), "n"),
            item(tr("Library"), #selector(A.showLibrary), "0"), line(),
            item(tr("Duplicate Memo"), #selector(W.duplicateMemo), "d"),
            item(tr("Copy as Markdown"), #selector(W.copyMarkdown), "c", [.command, .option]), line(),
            item(tr("Close"), #selector(NSWindow.performClose), "w"),
            item(tr("Move Memo to Trash"), #selector(W.trashMemo), "\u{8}", [.command, .shift]),
        ])
        let find = NSMenuItem(title: tr("Find"), action: nil, keyEquivalent: "")
        find.submenu = NSMenu(title: tr("Find"))
        for i in [item(tr("Find…"), #selector(NSTextView.performFindPanelAction), "f", tag: 1),
                  item(tr("Find Next"), #selector(NSTextView.performFindPanelAction), "g", tag: 2),
                  item(tr("Find Previous"), #selector(NSTextView.performFindPanelAction), "g", [.command, .shift], tag: 3)] { find.submenu!.addItem(i) }
        _ = menu(tr("Edit"), [
            item(tr("Undo"), #selector(E.undo(_:)), "z"), item(tr("Redo"), #selector(E.redo(_:)), "z", [.command, .shift]), line(),
            item(tr("Cut"), #selector(NSText.cut), "x"), item(tr("Copy"), #selector(NSText.copy(_:)), "c"), item(tr("Paste"), #selector(NSText.paste), "v"),
            item(tr("Paste and Match Style"), #selector(NSTextView.pasteAsPlainText), "v", [.command, .option, .shift]),
            item(tr("Select All"), #selector(NSText.selectAll), "a"), line(), find,
            item(tr("Check Spelling While Typing"), #selector(NSTextView.toggleContinuousSpellChecking)),
        ])

        let highlight = NSMenuItem(title: tr("Highlight"), action: nil, keyEquivalent: "")
        highlight.submenu = NSMenu(title: tr("Highlight"))
        for (i, h) in Highlight.allCases.enumerated() {
            let m = item(h.name, #selector(E.formatHighlight), i == 0 ? "e" : "", [.command, .shift])
            m.representedObject = h.rawValue
            highlight.submenu!.addItem(m)
        }
        _ = menu(tr("Format"), [
            item(tr("Title"), #selector(E.formatTitle), "1", [.command, .option]),
            item(tr("Heading"), #selector(E.formatHeading), "2", [.command, .option]),
            item(tr("Text"), #selector(E.formatBody), "0", [.command, .option]), line(),
            item(tr("Bold"), #selector(E.formatBold), "b"), item(tr("Italic"), #selector(E.formatItalic), "i"),
            item(tr("Underline"), #selector(E.formatUnderline), "u"), item(tr("Strikethrough"), #selector(E.formatStrike), "x", [.command, .shift]),
            highlight, line(),
            item(tr("Bigger"), #selector(E.formatBigger), "+"), item(tr("Smaller"), #selector(E.formatSmaller), "-"), line(),
            item(tr("Checklist"), #selector(E.formatChecklist), "l", [.command, .shift]),
            item(tr("Bulleted List"), #selector(E.formatBullets), "3", [.command, .option]),
            item(tr("Numbered List"), #selector(E.formatNumbers), "4", [.command, .option]), line(),
            item(tr("Increase Indent"), #selector(E.formatIndent), "]"), item(tr("Decrease Indent"), #selector(E.formatOutdent), "["),
            item(tr("Move Line Up"), #selector(E.formatMoveUp), arrow(NSUpArrowFunctionKey), [.command, .control]),
            item(tr("Move Line Down"), #selector(E.formatMoveDown), arrow(NSDownArrowFunctionKey), [.command, .control]),
        ])

        let color = NSMenuItem(title: tr("Color"), action: nil, keyEquivalent: "")
        color.submenu = NSMenu(title: tr("Color"))
        for (i, c) in MemoColor.allCases.enumerated() {
            let m = item(c.name, #selector(W.pickColor), "\(i + 1)", [.command])
            m.representedObject = c.rawValue
            color.submenu!.addItem(m)
        }
        _ = menu(tr("Memo"), [
            item(tr("Mark as Completed"), #selector(E.formatToggleDone), "u", [.command, .shift]),
            item(tr("Hide Completed Tasks"), #selector(W.toggleHideCompleted), "j", [.command, .shift]),
            item(tr("Remove Completed Tasks"), #selector(W.removeCompleted), "k", [.command, .shift]),
            item(tr("Removed Tasks…"), #selector(W.showArchive)), line(), color,
            item(tr("Keep on Top"), #selector(W.toggleFloating), "p", [.command, .option]),
            item(tr("Show on All Spaces"), #selector(W.toggleAllSpaces)),
            item(tr("Show in Widget"), #selector(W.toggleInWidget)), line(),
            item(tr("Next Memo"), #selector(W.nextMemo), "\t", .control),
            item(tr("Previous Memo"), #selector(W.previousMemo), "\t", [.control, .shift]),
        ])
        NSApp.windowsMenu = menu(tr("Window"), [
            item(tr("Collapse to Bar"), #selector(W.toggleCollapse), "m", [.command, .option]),
            item(tr("Minimize to Dock"), #selector(NSWindow.performMiniaturize), "m"), line(),
            item(tr("Bring All Memos to Front"), #selector(A.bringAllToFront)),
        ])
        return main
    }
}

// Formatting commands exposed to the menus.
extension MemoTextView {
    @objc func formatTitle(_ s: Any?) { setKind(.title) }
    @objc func formatHeading(_ s: Any?) { setKind(.heading) }
    @objc func formatBody(_ s: Any?) { if format.kind != .body { setKind(.body) } }
    @objc func formatChecklist(_ s: Any?) { setKind(.todo) }
    @objc func formatBullets(_ s: Any?) { setKind(.bullet) }
    @objc func formatNumbers(_ s: Any?) { setKind(.number) }
    @objc func formatBold(_ s: Any?) { toggleStyle(\.bold) }
    @objc func formatItalic(_ s: Any?) { toggleStyle(\.italic) }
    @objc func formatUnderline(_ s: Any?) { toggleStyle(\.underline) }
    @objc func formatStrike(_ s: Any?) { toggleStyle(\.strike) }
    @objc func formatBigger(_ s: Any?) { updateStyle { $0.size = $0.size.stepped(by: 1) } }
    @objc func formatSmaller(_ s: Any?) { updateStyle { $0.size = $0.size.stepped(by: -1) } }
    @objc func formatIndent(_ s: Any?) { indentSelection(by: 1) }
    @objc func formatOutdent(_ s: Any?) { indentSelection(by: -1) }
    @objc func formatMoveUp(_ s: Any?) { moveParagraphs(up: true) }
    @objc func formatMoveDown(_ s: Any?) { moveParagraphs(up: false) }
    @objc func formatToggleDone(_ s: Any?) { toggleSelectedTasks() }
    @objc func formatHighlight(_ s: NSMenuItem) { setHighlight((s.representedObject as? String).flatMap(Highlight.init(rawValue:))) }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        guard let menuItem = item as? NSMenuItem, let action = item.action else { return super.validateUserInterfaceItem(item) }
        if action == #selector(undo(_:)) { return undoManager?.canUndo == true }
        if action == #selector(redo(_:)) { return undoManager?.canRedo == true }
        let f = format
        let on: Bool? = switch action {
        case #selector(formatTitle): f.kind == .title
        case #selector(formatHeading): f.kind == .heading
        case #selector(formatBody): f.kind == .body
        case #selector(formatChecklist): f.kind == .todo
        case #selector(formatBullets): f.kind == .bullet
        case #selector(formatNumbers): f.kind == .number
        case #selector(formatBold): f.style.bold
        case #selector(formatItalic): f.style.italic
        case #selector(formatUnderline): f.style.underline
        case #selector(formatStrike): f.style.strike
        case #selector(formatHighlight): f.style.highlight != nil && f.style.highlight?.rawValue == menuItem.representedObject as? String
        case #selector(formatToggleDone), #selector(formatBigger), #selector(formatSmaller), #selector(formatIndent),
             #selector(formatOutdent), #selector(formatMoveUp), #selector(formatMoveDown): false
        default: nil
        }
        guard let on else { return super.validateUserInterfaceItem(item) }
        menuItem.state = on ? .on : .off
        return true
    }
}
