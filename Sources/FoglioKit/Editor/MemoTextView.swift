import AppKit
import FoglioCore

extension NSPasteboard.PasteboardType {
    static let memoBlocks = NSPasteboard.PasteboardType("app.foglio.blocks")
}

/// The memo editor. All structural changes read paragraphs as `Block`s, transform them with
/// pure functions and rewrite the range through `shouldChangeText`, so Undo always works.
@MainActor
final class MemoTextView: NSTextView, @preconcurrency NSTextStorageDelegate {
    weak var model: EditorModel?
    lazy var animator: TaskAnimator = {
        let a = TaskAnimator(view: self)
        a.onFrame = { [weak self] resized in self?.animationFrame(resized) }
        return a
    }()

    var theme = EditorTheme()
    var accent: NSColor = .controlAccentColor { didSet { insertionPointColor = accent; needsDisplay = true } }
    private(set) var hidesCompleted = false
    private(set) var hoveredMarker: UUID?
    /// Kind chosen for a last line that is still empty and has no characters to store it on.
    private var pendingKind: BlockKind?
    private var isCleaning = false
    private let ownUndoManager = UndoManager()

    static func make() -> MemoTextView {
        let storage = NSTextStorage()
        let layout = MemoLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        let view = MemoTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 200), textContainer: container)
        view.retainedStorage = storage
        layout.editor = view
        storage.delegate = view
        view.configure()
        return view
    }

    // NSTextView does not retain the storage when the TextKit chain is built by hand.
    private var retainedStorage: NSTextStorage?

    private func configure() {
        isRichText = true
        allowsUndo = true
        importsGraphics = false
        usesFontPanel = false
        usesRuler = false
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        drawsBackground = false
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = .width
        minSize = .zero
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textContainerInset = NSSize(width: 18, height: 4)
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticLinkDetectionEnabled = true
        linkTextAttributes = [.underlineStyle: NSUnderlineStyle.single.rawValue, .cursor: NSCursor.pointingHand]
        insertionPointColor = accent
        typingAttributes = theme.attributes(.body, .init())
        languageChanged()
    }

    override var undoManager: UndoManager? { ownUndoManager }

    // Without these, the menu would ask the window to undo, and it does not know the editor's undo manager.
    @objc func undo(_ sender: Any?) { breakUndoCoalescing(); ownUndoManager.undo() }
    @objc func redo(_ sender: Any?) { ownUndoManager.redo() }

    private var text: NSTextStorage { textStorage! }
    private var plain: NSString { text.string as NSString }

    func languageChanged() {
        setAccessibilityLabel(tr("Memo content"))
        needsDisplay = true   // the placeholder
    }

    // MARK: Content

    func load(_ blocks: [Block], hidesCompleted: Bool) {
        self.hidesCompleted = hidesCompleted
        text.setAttributedString(DocumentCodec.render(blocks, theme: theme))
        ownUndoManager.removeAllActions()
        setSelectedRange(NSRange(location: text.length, length: 0))
        refreshTyping()
    }

    var blocks: [Block] { DocumentCodec.parse(text) }

    func apply(theme new: EditorTheme) {
        theme = new
        text.beginEditing()
        restyle(DocumentCodec.allParagraphs(of: plain))
        text.endEditing()
        refreshTyping()
    }

    private func paragraph(at location: Int) -> NSRange {
        plain.paragraphRange(for: NSRange(location: min(location, text.length), length: 0))
    }

    private func marker(_ p: NSRange) -> MarkerAttachment? { DocumentCodec.marker(in: text, at: p.location) }
    private func content(_ p: NSRange) -> NSRange { DocumentCodec.content(of: p, in: text) }
    private var selectedParagraphs: [NSRange] { DocumentCodec.paragraphs(of: plain, in: selectedRange()) }

    func ordinal(at location: Int) -> Int {
        let ps = DocumentCodec.paragraphs(of: plain, in: NSRange(location: 0, length: location + 1))
        let items = ps.map { p in marker(p).map { Block($0.kind, "", indent: $0.indent) } ?? Block() }
        return BlockOps.ordinal(of: items.count - 1, in: items)
    }

    private func location(of id: UUID) -> Int? {
        var found: Int?
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, r, stop in
            if (value as? MarkerAttachment)?.id == id { found = r.location; stop.pointee = true }
        }
        return found
    }

    // MARK: Derived style

    func textStorage(_ storage: NSTextStorage, willProcessEditing mask: NSTextStorageEditActions,
                     range: NSRange, changeInLength delta: Int) {
        // One more paragraph: splitting an item also changes the next line.
        restyle(DocumentCodec.paragraphs(of: storage.string as NSString,
                                         in: NSRange(location: range.location, length: range.length + 1)))
    }

    private func restyle(_ paragraphs: [NSRange]) {
        for p in paragraphs where p.length > 0 {
            let kind = DocumentCodec.kind(of: text, paragraph: p)
            let head = marker(p)
            text.enumerateAttributes(in: p) { old, r, _ in
                let style = (old[.memoStyle] as? StyleBox)?.style ?? .init()
                var new = theme.attributes(kind, style, indent: head?.indent ?? 0, link: old[.link])
                // `memoBlock` stays the character's own: after joining and splitting two lines, each gets its kind back.
                new[.memoBlock] = old[.memoBlock]
                if let a = old[.attachment] as? MarkerAttachment, r.length == 1 { new[.attachment] = a }
                text.setAttributes(new, range: r)
            }
        }
    }

    /// The style that typing will use at the current position.
    private func refreshTyping() {
        let caret = selectedRange().location
        let p = paragraph(at: caret), c = content(p)
        var style = InlineStyle()
        if c.length > 0 {
            let source = selectedRange().length > 0 || caret <= c.location ? max(caret, c.location) : caret - 1
            style = (text.attribute(.memoStyle, at: min(source, NSMaxRange(c) - 1), effectiveRange: nil) as? StyleBox)?.style ?? .init()
        }
        setTyping(style)
    }

    private func setTyping(_ style: InlineStyle) {
        let p = paragraph(at: selectedRange().location)
        let kind = p.length == 0 ? pendingKind ?? .body : DocumentCodec.kind(of: text, paragraph: p)
        typingAttributes = theme.attributes(kind, style, indent: marker(p)?.indent ?? 0)
        model?.refreshFormat()
    }

    private var typingStyle: InlineStyle { (typingAttributes[.memoStyle] as? StyleBox)?.style ?? .init() }

    var format: FormatState {
        let ps = selectedParagraphs
        let kinds = Set(ps.map { $0.length == 0 ? pendingKind ?? .body : DocumentCodec.kind(of: text, paragraph: $0) })
        return FormatState(kind: kinds.count == 1 ? kinds.first : nil, style: selectionStyle)
    }

    private var selectionStyle: InlineStyle {
        let styles = styledRanges.map(\.1)
        guard var result = styles.first else { return typingStyle }
        for s in styles.dropFirst() {
            result.bold = result.bold && s.bold
            result.italic = result.italic && s.italic
            result.underline = result.underline && s.underline
            result.strike = result.strike && s.strike
            if s.highlight != result.highlight { result.highlight = nil }
        }
        return result
    }

    private var styledRanges: [(NSRange, InlineStyle)] {
        guard selectedRange().length > 0 else { return [] }
        var out: [(NSRange, InlineStyle)] = []
        for p in selectedParagraphs {
            let r = NSIntersectionRange(content(p), selectedRange())
            guard r.length > 0 else { continue }
            text.enumerateAttribute(.memoStyle, in: r) { v, sub, _ in out.append((sub, (v as? StyleBox)?.style ?? .init())) }
        }
        return out
    }

    // MARK: Editing

    private func edit(_ range: NSRange, with new: NSAttributedString, selection: NSRange) {
        breakUndoCoalescing()
        guard shouldChangeText(in: range, replacementString: new.string) else { return }
        text.replaceCharacters(in: range, with: new)
        didChangeText()
        setSelectedRange(selection)
        refreshTyping()
    }

    /// Rewrites the paragraphs touched by the selection. The cursor stays on the same text.
    private func rewrite(_ ps: [NSRange]? = nil, _ transform: ([Block]) -> [Block]) {
        let ps = ps ?? selectedParagraphs
        guard let first = ps.first, let last = ps.last else { return }
        let range = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
        let old = DocumentCodec.parse(text, paragraphs: ps)
        let new = transform(old)
        let endsWithBreak = range.length > 0 && DocumentCodec.isBreak(plain.character(at: NSMaxRange(range) - 1))
        let rendered = DocumentCodec.render(new, theme: theme, trailingNewline: endsWithBreak)

        func map(_ position: Int) -> Int {
            let i = ps.lastIndex { $0.location <= position } ?? 0
            let offset = max(0, position - content(ps[i]).location)
            let target = min(i, new.count - 1)
            var location = first.location
            for b in new[..<target] { location += b.length + (b.kind.isList ? 1 : 0) + 1 }
            return location + (new[target].kind.isList ? 1 : 0) + min(offset, new[target].length)
        }
        let sel = selectedRange()
        let start = map(sel.location)
        let end = sel.length == 0 ? start : max(start, map(NSMaxRange(sel)))
        edit(range, with: rendered, selection: NSRange(location: start, length: end - start))

        // The last empty line cannot carry its kind: remember it until something is typed.
        if let b = new.last, !b.kind.isList, b.runs.isEmpty, paragraph(at: selectedRange().location).length == 0 {
            pendingKind = b.kind
            refreshTyping()
        }
    }

    override func didChangeText() {
        super.didChangeText()
        if !isCleaning, !ownUndoManager.isUndoing, !ownUndoManager.isRedoing, !hasMarkedText() { removeStrayMarkers() }
        model?.textChanged()
        needsDisplay = true
    }

    /// Joining two lines can leave a checkbox mid-text: remove it, in the same Undo step.
    private func removeStrayMarkers() {
        var stray: [NSRange] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { v, r, _ in
            guard v is MarkerAttachment else { return }
            for i in r.location..<NSMaxRange(r) where paragraph(at: i).location != i { stray.append(NSRange(location: i, length: 1)) }
        }
        guard !stray.isEmpty else { return }
        isCleaning = true
        defer { isCleaning = false }
        for r in stray.reversed() where shouldChangeText(in: r, replacementString: "") {
            text.replaceCharacters(in: r, with: "")
            didChangeText()
        }
    }

    func setKind(_ kind: BlockKind) {
        let before = Set(selectedParagraphs.compactMap { marker($0)?.id })
        rewrite { BlockOps.toggle(kind, in: $0) }
        for p in selectedParagraphs { if let m = marker(p), !before.contains(m.id) { animateAppear(m.id) } }
    }

    func updateStyle(_ change: (inout InlineStyle) -> Void) {
        let ranges = styledRanges
        guard !ranges.isEmpty else {
            var s = typingStyle
            change(&s)
            setTyping(s)
            return
        }
        let sel = selectedRange()
        breakUndoCoalescing()
        guard shouldChangeText(in: sel, replacementString: nil) else { return }
        text.beginEditing()
        for (r, old) in ranges {
            var s = old
            change(&s)
            text.addAttribute(.memoStyle, value: StyleBox(s), range: r)
        }
        text.endEditing()
        didChangeText()
        refreshTyping()
    }

    func toggleStyle(_ key: WritableKeyPath<InlineStyle, Bool>) {
        let on = !selectionStyle[keyPath: key]
        updateStyle { $0[keyPath: key] = on }
    }

    func setHighlight(_ h: Highlight?) {
        let value = h == selectionStyle.highlight ? nil : h
        updateStyle { $0.highlight = value }
    }

    func indentSelection(by delta: Int) { rewrite { BlockOps.indent($0, by: delta) } }

    func moveParagraphs(up: Bool) {
        let ps = selectedParagraphs
        guard let first = ps.first, let last = ps.last else { return }
        let all = DocumentCodec.allParagraphs(of: plain)
        guard let i = all.firstIndex(of: first), let j = all.firstIndex(of: last) else { return }
        // Skip over hidden lines, otherwise it would look as if nothing happened.
        let range = up ? Array(all[..<i].reversed()) : Array(all[(j + 1)...])
        guard let hop = range.firstIndex(where: { !isHidden($0) }) else { return NSSound.beep() }
        let lo = up ? i - 1 - hop : i, hi = up ? j : j + 1 + hop
        let sel = selectedRange()
        let blocks = DocumentCodec.parse(text, paragraphs: Array(all[lo...hi]))
        let count = j - i + 1
        let moved = up ? Array(blocks.suffix(count)) + blocks.dropLast(count) : Array(blocks.dropFirst(count)) + blocks.prefix(count)
        let full = NSRange(location: all[lo].location, length: NSMaxRange(all[hi]) - all[lo].location)
        let ends = full.length > 0 && DocumentCodec.isBreak(plain.character(at: NSMaxRange(full) - 1))
        let rendered = DocumentCodec.render(moved, theme: theme, trailingNewline: ends)
        let head = up ? full.location : full.location + DocumentCodec.render(Array(moved.dropLast(count)), theme: theme, trailingNewline: true).length
        let start = head + (sel.location - first.location)
        edit(full, with: rendered, selection: NSRange(location: start, length: min(sel.length, full.location + rendered.length - start)))
        scrollRangeToVisible(selectedRange())
    }

    // MARK: Tasks

    func toggleTask(id: UUID) {
        guard let location = location(of: id), let old = DocumentCodec.marker(in: text, at: location), old.kind == .todo else { return }
        let new = old.toggled()
        let r = NSRange(location: location, length: 1)
        breakUndoCoalescing()
        guard shouldChangeText(in: r, replacementString: nil) else { return }
        text.addAttribute(.attachment, value: new, range: r)
        // Must start before `didChangeText`, so the first frame is already the starting one.
        animator.run(id, .check, from: old.done ? 1 : 0, to: new.done ? 1 : 0, duration: new.done ? 0.42 : 0.22)
        if hidesCompleted {
            // Time to see the tick, then the line closes.
            if new.done { animator.run(id, .visibility, from: 1, to: 0, duration: 0.28, delay: 0.7) }
            else { animator.run(id, .visibility, from: 0, to: 1, duration: 0.24) }
            layoutManager?.invalidateLayout(forCharacterRange: paragraph(at: location), actualCharacterRange: nil)
        }
        didChangeText()
        if hidesCompleted { ensureVisibleLine() }
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }

    /// Completes the selected tasks; if they are all done, reopens them.
    func toggleSelectedTasks() {
        let tasks = selectedParagraphs.compactMap(marker).filter { $0.kind == .todo }
        guard !tasks.isEmpty else { return setKind(.todo) }
        let target = !tasks.allSatisfy(\.done)
        for t in tasks where t.done != target { toggleTask(id: t.id) }
    }

    func setHidesCompleted(_ hide: Bool) {
        guard hide != hidesCompleted else { return }
        hidesCompleted = hide
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { v, _, _ in
            guard let m = v as? MarkerAttachment, m.kind == .todo, m.done else { return }
            animator.run(m.id, .visibility, from: hide ? 1 : 0, to: hide ? 0 : 1, duration: 0.28)
        }
        invalidateAllLayout()
        if hide { ensureVisibleLine() }
    }

    /// Removes completed tasks from the text and returns them with their position.
    func removeCompleted() -> [ArchivedTask] {
        let all = blocks
        let gone = all.enumerated().filter { $0.element.isDoneTask }.map { ArchivedTask(block: $0.element, index: $0.offset) }
        guard !gone.isEmpty else { return [] }
        let left = all.filter { !$0.isDoneTask }
        replaceAll(left.isEmpty ? [Block()] : left)
        return gone
    }

    func replaceAll(_ new: [Block]) {
        let caret = min(selectedRange().location, text.length)
        let rendered = DocumentCodec.render(new, theme: theme)
        edit(NSRange(location: 0, length: text.length), with: rendered,
             selection: NSRange(location: min(caret, rendered.length), length: 0))
    }

    func animateAppear(_ id: UUID) { animator.run(id, .appear, from: 0, to: 1, duration: 0.26) }

    func checkProgress(of m: MarkerAttachment) -> CGFloat { animator.value(m.id, .check) ?? (m.done ? 1 : 0) }

    func visibility(of m: MarkerAttachment) -> CGFloat {
        guard m.kind == .todo else { return 1 }
        return animator.value(m.id, .visibility) ?? (m.done && hidesCompleted ? 0 : 1)
    }

    private func isHidden(_ p: NSRange) -> Bool {
        guard hidesCompleted, let m = marker(p) else { return false }
        return m.kind == .todo && m.done
    }

    /// If every line is hidden there would be nowhere to put the cursor.
    private func ensureVisibleLine() {
        if DocumentCodec.allParagraphs(of: plain).allSatisfy(isHidden) {
            edit(NSRange(location: text.length, length: 0),
                 with: NSAttributedString(string: "\n", attributes: theme.attributes(.body, .init())),
                 selection: NSRange(location: text.length + 1, length: 0))
        } else {
            setSelectedRange(selectedRange())
        }
    }

    private func animationFrame(_ resized: Set<UUID>) {
        if !resized.isEmpty { invalidateAllLayout() }
        needsDisplay = true
    }

    private func invalidateAllLayout() {
        layoutManager?.invalidateLayout(forCharacterRange: NSRange(location: 0, length: text.length), actualCharacterRange: nil)
        if let c = textContainer { layoutManager?.ensureLayout(for: c) }
        sizeToFit()
        needsDisplay = true
    }

    // MARK: Keyboard

    override func insertNewline(_ sender: Any?) {
        let sel = selectedRange()
        let p = paragraph(at: sel.location), c = content(p)
        guard let m = marker(p) else { return super.insertNewline(sender) }
        if sel.length == 0 && c.length == 0 {
            // Return on an empty item: first leave the indent, then the list.
            return rewrite { m.indent > 0 ? BlockOps.indent($0, by: -1) : BlockOps.toggle(m.kind, in: $0) }
        }
        let fresh = Block(m.kind, "", indent: m.indent)
        let piece = NSMutableAttributedString()
        if sel.length == 0 && sel.location == c.location {
            piece.append(DocumentCodec.render([fresh], theme: theme, trailingNewline: true))
            edit(NSRange(location: p.location, length: 0), with: piece, selection: NSRange(location: sel.location + piece.length, length: 0))
        } else {
            piece.append(NSAttributedString(string: "\n", attributes: theme.attributes(m.kind, .init(), indent: m.indent)))
            piece.append(DocumentCodec.marker(for: fresh, theme: theme))
            edit(sel, with: piece, selection: NSRange(location: sel.location + piece.length, length: 0))
        }
        animateAppear(fresh.id)
        scrollRangeToVisible(selectedRange())
    }

    override func deleteBackward(_ sender: Any?) {
        let sel = selectedRange()
        guard sel.length == 0, !hasMarkedText() else { return super.deleteBackward(sender) }
        let p = paragraph(at: sel.location), c = content(p)
        guard sel.location == c.location else { return super.deleteBackward(sender) }
        if let m = marker(p) {
            return rewrite { m.indent > 0 ? BlockOps.indent($0, by: -1) : BlockOps.toggle(m.kind, in: $0) }
        }
        let kind = DocumentCodec.kind(of: text, paragraph: p)
        if c.length == 0, kind != .body || pendingKind != nil { pendingKind = nil; if p.length > 0 { return setKind(kind) } }
        if p.location > 0, isHidden(paragraph(at: p.location - 1)) { return joinPastHidden(p) }
        super.deleteBackward(sender)
    }

    /// Backspace after hidden lines: it must never delete what cannot be seen.
    private func joinPastHidden(_ p: NSRange) {
        let all = DocumentCodec.allParagraphs(of: plain)
        guard content(p).length == 0, let previous = all.last(where: { $0.location < p.location && !isHidden($0) }) else {
            return NSSound.beep()
        }
        let caret = NSMaxRange(content(previous))
        // The empty line is the last one: remove the line break before it. Otherwise its own.
        let r = p.length == 0 ? NSRange(location: p.location - 1, length: 1) : p
        edit(r, with: NSAttributedString(), selection: NSRange(location: caret, length: 0))
    }

    override func deleteForward(_ sender: Any?) {
        let sel = selectedRange()
        let p = paragraph(at: sel.location)
        if sel.length == 0, sel.location == NSMaxRange(content(p)), NSMaxRange(p) < text.length, isHidden(paragraph(at: NSMaxRange(p))) {
            return NSSound.beep()
        }
        super.deleteForward(sender)
    }

    override func insertTab(_ sender: Any?) {
        if selectedParagraphs.contains(where: { marker($0) != nil }) { indentSelection(by: 1) } else { super.insertTab(sender) }
    }

    override func insertBacktab(_ sender: Any?) {
        if selectedParagraphs.contains(where: { marker($0) != nil }) { indentSelection(by: -1) }
    }

    /// Before an item's text there is only the checkbox: the cursor goes to the line above.
    private func leaveLineBackward() -> Bool {
        let sel = selectedRange()
        let p = paragraph(at: sel.location)
        guard sel.length == 0, marker(p) != nil, sel.location <= content(p).location else { return false }
        if p.location > 0 { setSelectedRange(NSRange(location: p.location - 1, length: 0)); scrollRangeToVisible(selectedRange()) }
        return true
    }

    override func moveLeft(_ sender: Any?) { if !leaveLineBackward() { super.moveLeft(sender) } }
    override func moveBackward(_ sender: Any?) { if !leaveLineBackward() { super.moveBackward(sender) } }
    override func moveWordLeft(_ sender: Any?) { if !leaveLineBackward() { super.moveWordLeft(sender) } }
    override func moveWordBackward(_ sender: Any?) { if !leaveLineBackward() { super.moveWordBackward(sender) } }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        super.insertText(string, replacementRange: replacementRange)
        if string as? String == " ", !hasMarkedText(), selectedRange().length == 0 { convertShortcut() }
    }

    /// "- ", "1. ", "[] ", "# " at the start of a line become lists and titles.
    private func convertShortcut() {
        let caret = selectedRange().location
        let p = paragraph(at: caret), c = content(p)
        guard caret > p.location, DocumentCodec.kind(of: text, paragraph: p) == .body else { return }
        let typed = plain.substring(with: NSRange(location: p.location, length: caret - p.location))
        guard let match = Markdown.prefix(of: typed), match.length == typed.utf16.count, c.location == p.location else { return }
        rewrite([p]) { old in
            var b = old[0]
            b.runs = b.split(at: match.length).tail
            b.kind = match.kind
            b.done = match.done
            b.completedAt = match.done ? .now : nil
            return [b]
        }
        let q = paragraph(at: p.location)
        setSelectedRange(NSRange(location: content(q).location, length: 0))
        if q.length == 0 { pendingKind = match.kind }
        refreshTyping()
        if let m = marker(q) { animateAppear(m.id) }
    }

    // MARK: Selection

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        guard textStorage != nil, ranges.count == 1, let r = ranges.first?.rangeValue, NSMaxRange(r) <= text.length else {
            return super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        }
        super.setSelectedRanges([NSValue(range: adjusted(r))], affinity: affinity, stillSelecting: stillSelecting)
    }

    /// The cursor cannot sit before the checkbox or inside a hidden line.
    private func adjusted(_ r: NSRange) -> NSRange {
        var p = paragraph(at: r.location)
        if r.length > 0 {
            let c = content(p)
            let inside = marker(p) != nil && r.location == p.location && r.length > 1 && NSMaxRange(r) <= NSMaxRange(c)
            return inside ? NSRange(location: r.location + 1, length: r.length - 1) : r
        }
        guard isHidden(p) else { return NSRange(location: max(r.location, content(p).location), length: 0) }
        let forward = r.location >= selectedRange().location
        let all = DocumentCodec.allParagraphs(of: plain)
        let after = all.first { $0.location > p.location && !isHidden($0) }
        let before = all.last { $0.location < p.location && !isHidden($0) }
        if let next = forward ? after ?? before : before ?? after {
            p = next
            return NSRange(location: p.location > r.location ? content(p).location : NSMaxRange(content(p)), length: 0)
        }
        return r
    }

    /// Triple click: only the item's text, without checkbox or line break.
    override func selectionRange(forProposedRange range: NSRange, granularity: NSSelectionGranularity) -> NSRange {
        let r = super.selectionRange(forProposedRange: range, granularity: granularity)
        guard granularity == .selectByParagraph, r.location < text.length else { return r }
        let p = paragraph(at: r.location), c = content(p)
        return NSEqualRanges(r, p) && c.length > 0 ? c : r
    }

    func selectionChanged() {
        pendingKind = nil
        refreshTyping()
    }

    // MARK: Mouse

    private func task(at point: NSPoint) -> MarkerAttachment? {
        guard let layoutManager = layoutManager as? MemoLayoutManager, let container = textContainer, text.length > 0 else { return nil }
        let local = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = layoutManager.glyphIndex(for: NSPoint(x: max(local.x, 0), y: local.y), in: container)
        let p = paragraph(at: layoutManager.characterIndexForGlyph(at: glyph))
        guard let m = marker(p), m.kind == .todo, visibility(of: m) > 0.5 else { return nil }
        return layoutManager.markerFrame(at: p.location, marker: m).insetBy(dx: -5, dy: -4).contains(local) ? m : nil
    }

    override func mouseDown(with event: NSEvent) {
        if let m = task(at: convert(event.locationInWindow, from: nil)) {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            toggleTask(id: m.id)
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        let hit = task(at: convert(event.locationInWindow, from: nil))
        setHover(hit?.id)
        if hit != nil { NSCursor.pointingHand.set() } else { super.mouseMoved(with: event) }
    }

    override func mouseExited(with event: NSEvent) {
        setHover(nil)
        super.mouseExited(with: event)
    }

    private func setHover(_ id: UUID?) {
        guard id != hoveredMarker else { return }
        hoveredMarker = id
        needsDisplay = true
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard text.length == 0 else { return }
        NSAttributedString(string: tr("Write something…"), attributes: [
            .font: theme.font(pendingKind ?? .body, .init()), .foregroundColor: EditorTheme.ink.withAlphaComponent(0.32),
        ]).draw(at: NSPoint(x: textContainerOrigin.x, y: textContainerOrigin.y))
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { animator.stop() }
    }

    // MARK: Clipboard

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.memoBlocks, .rtf, .string] }
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.memoBlocks, .rtf, .html, .string] }

    private func selectedBlocks() -> [Block] {
        let sel = selectedRange()
        let ps = selectedParagraphs
        return zip(ps, DocumentCodec.parse(text, paragraphs: ps)).map { p, block in
            var b = block
            let r = NSIntersectionRange(content(p), sel)
            b.runs = r.length > 0 ? DocumentCodec.runs(in: text, range: r) : []
            // A fragment of a line is copied as plain text.
            if ps.count == 1, r.length < content(p).length || sel.location > p.location { b.convert(to: .body) }
            return b
        }
    }

    override func writeSelection(to pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        let blocks = selectedBlocks()
        switch type {
        case .memoBlocks:
            guard let data = try? JSONEncoder().encode(blocks) else { return false }
            return pasteboard.setData(data, forType: type)
        case .string:
            return pasteboard.setString(Self.plainText(blocks), forType: type)
        case .rtf:
            let rich = NSMutableAttributedString()
            for (i, b) in blocks.enumerated() {
                let prefix = Self.prefix(i, blocks)
                if !prefix.isEmpty { rich.append(NSAttributedString(string: prefix, attributes: [.font: theme.font(.body, .init())])) }
                var plainBlock = b
                plainBlock.kind = b.kind.isList ? .body : b.kind
                rich.append(DocumentCodec.render([plainBlock], theme: theme, trailingNewline: i < blocks.count - 1))
            }
            // Outside the app, the receiver decides the color.
            rich.removeAttribute(.foregroundColor, range: NSRange(location: 0, length: rich.length))
            guard let data = rich.rtf(from: NSRange(location: 0, length: rich.length)) else { return false }
            return pasteboard.setData(data, forType: type)
        default: return super.writeSelection(to: pasteboard, type: type)
        }
    }

    private static func prefix(_ i: Int, _ blocks: [Block]) -> String {
        let pad = String(repeating: "    ", count: blocks[i].indent)
        return switch blocks[i].kind {
        case .todo: pad + (blocks[i].done ? "- [x] " : "- [ ] ")
        case .bullet: pad + "- "
        case .number: pad + "\(BlockOps.ordinal(of: i, in: blocks)). "
        default: ""
        }
    }

    static func plainText(_ blocks: [Block]) -> String {
        blocks.indices.map { prefix($0, blocks) + blocks[$0].text }.joined(separator: "\n")
    }

    override func preferredPasteboardType(from available: [NSPasteboard.PasteboardType],
                                          restrictedToTypesFrom allowed: [NSPasteboard.PasteboardType]?) -> NSPasteboard.PasteboardType? {
        readablePasteboardTypes.first { available.contains($0) && (allowed?.contains($0) ?? true) }
            ?? super.preferredPasteboardType(from: available, restrictedToTypesFrom: allowed)
    }

    override func readSelection(from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        var pasted: [Block]
        switch type {
        case .memoBlocks:
            guard let data = pasteboard.data(forType: type), let b = try? JSONDecoder().decode([Block].self, from: data) else { return false }
            pasted = b.map { var c = $0; c.id = UUID(); return c }   // a copy is a new task
        case .rtf, .html:
            guard let data = pasteboard.data(forType: type) else { return false }
            let options: [NSAttributedString.DocumentReadingOptionKey: Any] = type == .rtf
                ? [.documentType: NSAttributedString.DocumentType.rtf]
                : [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue]
            guard let rich = try? NSAttributedString(data: data, options: options, documentAttributes: nil) else { return false }
            pasted = DocumentCodec.importRich(rich)
        case .string:
            guard let s = pasteboard.string(forType: .string) else { return false }
            pasted = Markdown.parse(s)
        default: return super.readSelection(from: pasteboard, type: type)
        }
        insert(pasted)
        return true
    }

    override func pasteAsPlainText(_ sender: Any?) {
        guard let s = NSPasteboard.general.string(forType: .string) else { return }
        insert(s.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").map { Block(.body, $0) })
    }

    func insert(_ pasted: [Block]) {
        guard !pasted.isEmpty else { return }
        let sel = selectedRange(), ps = selectedParagraphs
        guard let first = ps.first, let last = ps.last else { return }
        let start = max(0, sel.location - content(first).location)
        let end = max(0, min(NSMaxRange(sel), NSMaxRange(content(last))) - content(last).location)
        let result = BlockOps.insert(pasted, into: DocumentCodec.parse(text, paragraphs: ps), start: start, end: end)
        let range = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
        let ends = range.length > 0 && DocumentCodec.isBreak(plain.character(at: NSMaxRange(range) - 1))
        var caret = first.location + result.caretOffset
        for b in result.blocks[..<result.caretBlock] { caret += b.length + (b.kind.isList ? 1 : 0) + 1 }
        if result.blocks[result.caretBlock].kind.isList { caret += 1 }
        edit(range, with: DocumentCodec.render(result.blocks, theme: theme, trailingNewline: ends),
             selection: NSRange(location: caret, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    // MARK: Accessibility

    /// Checkboxes are drawn by hand: VoiceOver sees them as real checkboxes.
    override func accessibilityChildren() -> [Any]? {
        guard let layout = layoutManager as? MemoLayoutManager, let window else { return super.accessibilityChildren() }
        var boxes: [Any] = []
        for p in DocumentCodec.allParagraphs(of: plain) {
            guard let m = marker(p), m.kind == .todo, visibility(of: m) > 0 else { continue }
            let frame = layout.markerFrame(at: p.location, marker: m).offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
            let box = CheckboxElement()
            box.press = { [weak self] in self?.toggleTask(id: m.id) }
            box.setAccessibilityRole(.checkBox)
            box.setAccessibilityLabel(plain.substring(with: content(p)))
            box.setAccessibilityValue(m.done ? 1 : 0)
            box.setAccessibilityParent(self)
            box.setAccessibilityFrame(window.convertToScreen(convert(frame, to: nil)))
            boxes.append(box)
        }
        return (super.accessibilityChildren() ?? []) + boxes
    }
}

private final class CheckboxElement: NSAccessibilityElement {
    var press: (() -> Void)?
    override func accessibilityPerformPress() -> Bool { press?(); return true }
}
