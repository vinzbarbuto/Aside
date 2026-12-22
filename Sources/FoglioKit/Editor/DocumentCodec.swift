import AppKit
import FoglioCore

/// Il segno a inizio riga (casella, punto o numero). È un carattere del testo, quindi
/// Annulla, selezione e cancellazione funzionano da soli; il disegno è in `MemoLayoutManager`.
/// Il valore è immutabile: per spuntare un'attività si sostituisce l'allegato.
final class MarkerAttachment: NSTextAttachment {
    let id: UUID
    let kind: BlockKind
    let indent: Int
    let done: Bool
    let completedAt: Date?

    init(id: UUID = UUID(), kind: BlockKind, indent: Int = 0, done: Bool = false, completedAt: Date? = nil) {
        self.id = id; self.kind = kind; self.indent = indent; self.done = done; self.completedAt = completedAt
        super.init(data: nil, ofType: nil)
        attachmentCell = MarkerCell()
    }

    required init?(coder: NSCoder) { nil }

    func toggled() -> MarkerAttachment {
        MarkerAttachment(id: id, kind: kind, indent: indent, done: !done, completedAt: done ? nil : .now)
    }
}

/// Riserva lo spazio del segno con l'altezza di una riga normale.
private final class MarkerCell: NSTextAttachmentCell {
    private static func font(_ container: NSTextContainer?, _ index: Int) -> NSFont {
        let storage = container?.layoutManager?.textStorage
        guard let storage, index < storage.length else { return .systemFont(ofSize: 14) }
        return storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont ?? .systemFont(ofSize: 14)
    }

    override func cellFrame(for container: NSTextContainer, proposedLineFragment: NSRect,
                            glyphPosition: NSPoint, characterIndex: Int) -> NSRect {
        let f = Self.font(container, characterIndex)
        return NSRect(x: 0, y: f.descender, width: EditorTheme.markerWidth, height: f.ascender - f.descender)
    }

    override func draw(withFrame frame: NSRect, in view: NSView?, characterIndex: Int, layoutManager: NSLayoutManager) {}
    override func draw(withFrame frame: NSRect, in view: NSView?) {}
}

/// Conversione tra il modello a blocchi e il testo dell'editor.
enum DocumentCodec {
    static let markerCharacter = "\u{FFFC}"

    static func render(_ blocks: [Block], theme: EditorTheme, trailingNewline: Bool = false) -> NSMutableAttributedString {
        let out = NSMutableAttributedString()
        for (i, block) in blocks.enumerated() {
            if block.kind.isList { out.append(marker(for: block, theme: theme)) }
            for run in block.runs {
                out.append(NSAttributedString(string: run.text, attributes: theme.attributes(
                    block.kind, run.style, indent: block.indent, link: run.link.flatMap(URL.init(string:)))))
            }
            if i < blocks.count - 1 || trailingNewline {
                out.append(NSAttributedString(string: "\n", attributes: theme.attributes(block.kind, .init(), indent: block.indent)))
            }
        }
        return out
    }

    static func marker(for block: Block, theme: EditorTheme) -> NSAttributedString {
        var a = theme.attributes(block.kind, .init(), indent: block.indent)
        a[.attachment] = MarkerAttachment(id: block.id, kind: block.kind, indent: block.indent,
                                          done: block.done, completedAt: block.completedAt)
        return NSAttributedString(string: markerCharacter, attributes: a)
    }

    static func marker(in text: NSAttributedString, at location: Int) -> MarkerAttachment? {
        guard location < text.length else { return nil }
        return text.attribute(.attachment, at: location, effectiveRange: nil) as? MarkerAttachment
    }

    static func kind(of text: NSAttributedString, paragraph: NSRange) -> BlockKind {
        guard paragraph.length > 0 else { return .body }
        if let m = marker(in: text, at: paragraph.location) { return m.kind }
        let raw = text.attribute(.memoBlock, at: paragraph.location, effectiveRange: nil) as? String
        return raw.flatMap(BlockKind.init(rawValue:)) ?? .body
    }

    /// Intervalli dei paragrafi, a capo incluso. Comprende l'ultima riga vuota.
    static func paragraphs(of text: NSString, in range: NSRange) -> [NSRange] {
        var result: [NSRange] = []
        var p = text.paragraphRange(for: NSRange(location: min(range.location, text.length), length: 0))
        while true {
            result.append(p)
            let next = NSMaxRange(p)
            let endsWithBreak = p.length > 0 && isBreak(text.character(at: next - 1))
            // Una selezione che finisce a inizio riga non include quella riga.
            guard endsWithBreak, next < NSMaxRange(range) || (next == text.length && NSMaxRange(range) > next) else { break }
            p = text.paragraphRange(for: NSRange(location: next, length: 0))
        }
        return result
    }

    static func allParagraphs(of text: NSString) -> [NSRange] {
        paragraphs(of: text, in: NSRange(location: 0, length: text.length + 1))
    }

    static func isBreak(_ c: unichar) -> Bool { c == 10 || c == 13 || c == 0x2029 }

    /// Contenuto del paragrafo, senza segno iniziale né a capo.
    static func content(of p: NSRange, in text: NSAttributedString) -> NSRange {
        var r = p
        if r.length > 0, isBreak((text.string as NSString).character(at: NSMaxRange(r) - 1)) { r.length -= 1 }
        if r.length > 0, marker(in: text, at: r.location) != nil { r.location += 1; r.length -= 1 }
        return r
    }

    static func parse(_ text: NSAttributedString, paragraphs: [NSRange]) -> [Block] {
        paragraphs.map { p in
            var block = Block(kind(of: text, paragraph: p))
            if p.length > 0, let m = marker(in: text, at: p.location) {
                block = Block(id: m.id, m.kind, indent: m.indent, done: m.done, completedAt: m.completedAt)
            }
            block.runs = runs(in: text, range: content(of: p, in: text))
            return block
        }
    }

    static func parse(_ text: NSAttributedString) -> [Block] {
        parse(text, paragraphs: allParagraphs(of: text.string as NSString))
    }

    static func runs(in text: NSAttributedString, range: NSRange) -> [Run] {
        var runs: [Run] = []
        guard range.length > 0 else { return runs }
        text.enumerateAttributes(in: range) { attributes, r, _ in
            let s = (text.string as NSString).substring(with: r).replacingOccurrences(of: markerCharacter, with: "")
            guard !s.isEmpty else { return }
            let style = (attributes[.memoStyle] as? StyleBox)?.style ?? .init()
            let link = (attributes[.link] as? URL)?.absoluteString ?? attributes[.link] as? String
            if let last = runs.last, last.style == style, last.link == link { runs[runs.count - 1].text += s }
            else { runs.append(Run(s, style, link: link)) }
        }
        return runs
    }

    /// Testo formattato proveniente da altre app: si tengono solo gli stili che il memo conosce.
    static func importRich(_ source: NSAttributedString) -> [Block] {
        let text = NSMutableAttributedString(attributedString: source)
        for (from, to) in [("\r\n", "\n"), ("\r", "\n"), ("\u{2029}", "\n"), (markerCharacter, "")] {
            text.mutableString.replaceOccurrences(of: from, with: to, range: NSRange(location: 0, length: text.length))
        }
        let full = NSRange(location: 0, length: text.length)
        text.enumerateAttributes(in: full) { a, r, _ in
            var style = InlineStyle()
            if let font = a[.font] as? NSFont {
                let traits = font.fontDescriptor.symbolicTraits
                style.bold = traits.contains(.bold)
                style.italic = traits.contains(.italic)
            }
            style.underline = (a[.underlineStyle] as? Int ?? 0) != 0 && a[.link] == nil
            style.strike = (a[.strikethroughStyle] as? Int ?? 0) != 0
            text.addAttribute(.memoStyle, value: StyleBox(style), range: r)
        }
        var blocks = parse(text)
        while blocks.count > 1, blocks.last?.runs.isEmpty == true { blocks.removeLast() }
        return blocks.map { block in
            // AppKit scrive le liste come "\t•\tvoce".
            let line = block.text
            let trimmed = line.replacingOccurrences(of: #"^\t([•◦⁃▪\-*]|\d+[.)]?)\t"#, with: "", options: .regularExpression)
            guard trimmed.utf16.count < line.utf16.count else { return block }
            let cut = line.utf16.count - trimmed.utf16.count
            var item = Block(line.dropFirst().first?.isNumber == true ? .number : .bullet)
            item.runs = block.split(at: cut).tail
            return item
        }
    }
}
