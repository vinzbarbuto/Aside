import AppKit
import FoglioCore

/// Menu dell'app. I comandi seguono la catena dei responder: editor, finestra del memo, app.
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
            item("Informazioni su Foglio", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), line(),
            item("Impostazioni…", #selector(A.showSettings), ","), line(),
            item("Nascondi Foglio", #selector(NSApplication.hide), "h"),
            item("Nascondi altre", #selector(NSApplication.hideOtherApplications), "h", [.command, .option]),
            item("Mostra tutte", #selector(NSApplication.unhideAllApplications)), line(),
            item("Esci da Foglio", #selector(NSApplication.terminate), "q"),
        ])
        _ = menu("File", [
            item("Nuovo memo", #selector(A.newMemo), "n"),
            item("Libreria", #selector(A.showLibrary), "0"), line(),
            item("Duplica memo", #selector(W.duplicateMemo), "d"),
            item("Copia come Markdown", #selector(W.copyMarkdown), "c", [.command, .option]), line(),
            item("Chiudi", #selector(NSWindow.performClose), "w"),
            item("Sposta memo nel cestino", #selector(W.trashMemo), "\u{8}", [.command, .shift]),
        ])
        let find = NSMenuItem(title: "Trova", action: nil, keyEquivalent: "")
        find.submenu = NSMenu(title: "Trova")
        for i in [item("Trova…", #selector(NSTextView.performFindPanelAction), "f", tag: 1),
                  item("Trova successivo", #selector(NSTextView.performFindPanelAction), "g", tag: 2),
                  item("Trova precedente", #selector(NSTextView.performFindPanelAction), "g", [.command, .shift], tag: 3)] { find.submenu!.addItem(i) }
        _ = menu("Modifica", [
            item("Annulla", #selector(E.undo(_:)), "z"), item("Ripristina", #selector(E.redo(_:)), "z", [.command, .shift]), line(),
            item("Taglia", #selector(NSText.cut), "x"), item("Copia", #selector(NSText.copy(_:)), "c"), item("Incolla", #selector(NSText.paste), "v"),
            item("Incolla senza formattazione", #selector(NSTextView.pasteAsPlainText), "v", [.command, .option, .shift]),
            item("Seleziona tutto", #selector(NSText.selectAll), "a"), line(), find,
            item("Controlla ortografia durante la digitazione", #selector(NSTextView.toggleContinuousSpellChecking)),
        ])

        let highlight = NSMenuItem(title: "Evidenzia", action: nil, keyEquivalent: "")
        highlight.submenu = NSMenu(title: "Evidenzia")
        for (i, h) in Highlight.allCases.enumerated() {
            let m = item(h.name, #selector(E.formatHighlight), i == 0 ? "e" : "", [.command, .shift])
            m.representedObject = h.rawValue
            highlight.submenu!.addItem(m)
        }
        _ = menu("Formato", [
            item("Titolo", #selector(E.formatTitle), "1", [.command, .option]),
            item("Intestazione", #selector(E.formatHeading), "2", [.command, .option]),
            item("Testo", #selector(E.formatBody), "0", [.command, .option]), line(),
            item("Grassetto", #selector(E.formatBold), "b"), item("Corsivo", #selector(E.formatItalic), "i"),
            item("Sottolineato", #selector(E.formatUnderline), "u"), item("Barrato", #selector(E.formatStrike), "x", [.command, .shift]),
            highlight, line(),
            item("Più grande", #selector(E.formatBigger), "+"), item("Più piccolo", #selector(E.formatSmaller), "-"), line(),
            item("Checklist", #selector(E.formatChecklist), "l", [.command, .shift]),
            item("Elenco puntato", #selector(E.formatBullets), "3", [.command, .option]),
            item("Elenco numerato", #selector(E.formatNumbers), "4", [.command, .option]), line(),
            item("Aumenta rientro", #selector(E.formatIndent), "]"), item("Riduci rientro", #selector(E.formatOutdent), "["),
            item("Sposta riga su", #selector(E.formatMoveUp), arrow(NSUpArrowFunctionKey), [.command, .control]),
            item("Sposta riga giù", #selector(E.formatMoveDown), arrow(NSDownArrowFunctionKey), [.command, .control]),
        ])

        let color = NSMenuItem(title: "Colore", action: nil, keyEquivalent: "")
        color.submenu = NSMenu(title: "Colore")
        for (i, c) in MemoColor.allCases.enumerated() {
            let m = item(c.name, #selector(W.pickColor), "\(i + 1)", [.command])
            m.representedObject = c.rawValue
            color.submenu!.addItem(m)
        }
        _ = menu("Memo", [
            item("Segna come completata", #selector(E.formatToggleDone), "u", [.command, .shift]),
            item("Nascondi attività completate", #selector(W.toggleHideCompleted), "j", [.command, .shift]),
            item("Rimuovi attività completate", #selector(W.removeCompleted), "k", [.command, .shift]),
            item("Attività rimosse…", #selector(W.showArchive)), line(), color,
            item("Tieni in primo piano", #selector(W.toggleFloating), "p", [.command, .option]),
            item("Mostra su tutti gli spazi", #selector(W.toggleAllSpaces)),
            item("Mostra nel widget", #selector(W.toggleInWidget)), line(),
            item("Memo successivo", #selector(W.nextMemo), "\t", .control),
            item("Memo precedente", #selector(W.previousMemo), "\t", [.control, .shift]),
        ])
        NSApp.windowsMenu = menu("Finestra", [
            item("Riduci a barra", #selector(W.toggleCollapse), "m", [.command, .option]),
            item("Contrai nel Dock", #selector(NSWindow.performMiniaturize), "m"), line(),
            item("Porta tutti i memo in primo piano", #selector(A.bringAllToFront)),
        ])
        return main
    }
}

// Comandi di formattazione esposti ai menu.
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
