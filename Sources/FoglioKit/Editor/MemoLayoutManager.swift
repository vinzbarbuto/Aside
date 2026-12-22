import AppKit
import FoglioCore

/// Disegna caselle, punti, numeri e barratura, e comprime a zero le righe nascoste.
/// Il testo resta sempre intero: nascondere le attività completate è solo una questione di layout.
@MainActor
final class MemoLayoutManager: NSLayoutManager, NSLayoutManagerDelegate {
    weak var editor: MemoTextView?

    override init() {
        super.init()
        delegate = self
        allowsNonContiguousLayout = false
    }

    required init?(coder: NSCoder) { nil }

    // MARK: Layout

    nonisolated func layoutManager(_ layoutManager: NSLayoutManager,
                                   shouldSetLineFragmentRect rect: UnsafeMutablePointer<NSRect>,
                                   lineFragmentUsedRect used: UnsafeMutablePointer<NSRect>,
                                   baselineOffset: UnsafeMutablePointer<CGFloat>,
                                   in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange) -> Bool {
        MainActor.assumeIsolated {
            guard let editor, let storage = textStorage, storage.length > 0 else { return false }
            let location = characterIndexForGlyph(at: glyphRange.location)
            guard location < storage.length else { return false }
            let p = (storage.string as NSString).paragraphRange(for: NSRange(location: location, length: 0))
            guard let marker = DocumentCodec.marker(in: storage, at: p.location) else { return false }
            let visible = editor.visibility(of: marker)
            guard visible < 1 else { return false }
            rect.pointee.size.height *= visible
            used.pointee.size.height *= visible
            baselineOffset.pointee *= visible
            return true
        }
    }

    // MARK: Disegno

    private func eachParagraph(_ glyphs: NSRange, _ body: (_ paragraph: NSRange, _ glyphs: NSRange, _ marker: MarkerAttachment?) -> Void) {
        guard let storage = textStorage else { return }
        let chars = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        for p in DocumentCodec.paragraphs(of: storage.string as NSString, in: chars) {
            let part = NSIntersectionRange(p, chars)
            guard part.length > 0 else { continue }
            body(p, glyphRange(forCharacterRange: part, actualCharacterRange: nil), DocumentCodec.marker(in: storage, at: p.location))
        }
    }

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: NSPoint) {
        eachParagraph(glyphs) { _, range, marker in
            if let marker, let editor, editor.visibility(of: marker) < 0.6 { return }
            super.drawBackground(forGlyphRange: range, at: origin)
        }
    }

    override func drawGlyphs(forGlyphRange glyphs: NSRange, at origin: NSPoint) {
        guard let editor, let context = NSGraphicsContext.current?.cgContext else {
            return super.drawGlyphs(forGlyphRange: glyphs, at: origin)
        }
        eachParagraph(glyphs) { p, range, marker in
            guard let marker else { return super.drawGlyphs(forGlyphRange: range, at: origin) }
            let visible = editor.visibility(of: marker)
            guard visible > 0.02 else { return }
            let progress = editor.checkProgress(of: marker)
            context.saveGState()
            context.setAlpha(visible * (1 - 0.56 * progress))
            super.drawGlyphs(forGlyphRange: range, at: origin)
            if progress > 0 { drawStrike(paragraph: p, visible: range, progress: progress, at: origin) }
            context.restoreGState()

            if NSLocationInRange(glyphIndexForCharacter(at: p.location), range) {
                context.saveGState()
                context.setAlpha(visible)
                drawMarker(marker, paragraph: p, progress: progress, at: origin)
                context.restoreGState()
            }
        }
    }

    /// La barratura avanza riga per riga, come un tratto di penna.
    private func drawStrike(paragraph p: NSRange, visible: NSRange, progress: CGFloat, at origin: NSPoint) {
        guard let storage = textStorage else { return }
        let content = DocumentCodec.content(of: p, in: storage)
        guard content.length > 0 else { return }
        let glyphs = glyphRange(forCharacterRange: content, actualCharacterRange: nil)
        var lines: [(x: CGFloat, y: CGFloat, width: CGFloat)] = []
        enumerateLineFragments(forGlyphRange: glyphs) { rect, used, _, line, _ in
            let first = max(line.location, glyphs.location)
            let start = self.location(forGlyphAt: first)
            let char = self.characterIndexForGlyph(at: first)
            let font = storage.attribute(.font, at: char, effectiveRange: nil) as? NSFont ?? .systemFont(ofSize: 14)
            lines.append((rect.minX + start.x, rect.minY + start.y - font.xHeight / 2, used.maxX - rect.minX - start.x))
        }
        var left = lines.reduce(0) { $0 + $1.width } * progress
        EditorTheme.ink.setStroke()
        for line in lines where left > 0 {
            let width = min(line.width, left)
            left -= line.width
            let path = NSBezierPath()
            path.lineWidth = 1.2
            path.lineCapStyle = .round
            path.move(to: NSPoint(x: origin.x + line.x, y: origin.y + line.y))
            path.line(to: NSPoint(x: origin.x + line.x + width, y: origin.y + line.y))
            path.stroke()
        }
    }

    /// Posizione del segno rispetto al contenitore del testo.
    func markerFrame(at location: Int, marker: MarkerAttachment) -> NSRect {
        let glyph = glyphIndexForCharacter(at: location)
        let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let point = self.location(forGlyphAt: glyph)
        let font = textStorage?.attribute(.font, at: location, effectiveRange: nil) as? NSFont ?? .systemFont(ofSize: 14)
        let side = (font.pointSize * 1.15).rounded()
        // `location` di un allegato è il suo bordo inferiore, cioè il fondo della riga: si risale alla linea di base.
        let baseline = line.minY + point.y + font.descender
        return NSRect(x: line.minX + CGFloat(marker.indent) * EditorTheme.indentWidth + 0.5,
                      y: baseline - font.capHeight / 2 - side / 2, width: side, height: side)
    }

    private func drawMarker(_ marker: MarkerAttachment, paragraph p: NSRange, progress: CGFloat, at origin: NSPoint) {
        guard let editor, let storage = textStorage else { return }
        let appear = editor.animator.value(marker.id, .appear) ?? 1
        var frame = markerFrame(at: p.location, marker: marker).offsetBy(dx: origin.x, dy: origin.y)
        if appear < 1 { let d = frame.width * (1 - appear) * 0.35; frame = frame.insetBy(dx: d, dy: d) }
        let accent = editor.accent

        switch marker.kind {
        case .todo:
            drawCheckbox(frame, progress: progress, animating: editor.animator.value(marker.id, .check) != nil && marker.done,
                         hovered: editor.hoveredMarker == marker.id, accent: accent)
        case .bullet:
            let side: CGFloat = 5
            let dot = NSRect(x: frame.midX - side / 2 - 1, y: frame.midY - side / 2, width: side, height: side)
            let path = NSBezierPath(ovalIn: marker.indent % 2 == 0 ? dot : dot.insetBy(dx: 0.5, dy: 0.5))
            if marker.indent % 2 == 0 { accent.setFill(); path.fill() } else { accent.setStroke(); path.lineWidth = 1.2; path.stroke() }
        case .number:
            let font = storage.attribute(.font, at: p.location, effectiveRange: nil) as? NSFont ?? .systemFont(ofSize: 14)
            let label = NSAttributedString(string: "\(editor.ordinal(at: p.location)).", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: font.pointSize * 0.94, weight: .medium), .foregroundColor: accent,
            ])
            let size = label.size()
            label.draw(at: NSPoint(x: frame.minX, y: frame.midY - size.height / 2))
        default: break
        }
    }

    private func drawCheckbox(_ frame: NSRect, progress: CGFloat, animating: Bool, hovered: Bool, accent: NSColor) {
        let box = frame.insetBy(dx: 0.75, dy: 0.75)
        let ring = NSBezierPath(ovalIn: box)
        ring.lineWidth = 1.4
        if progress < 1 {
            if hovered { accent.withAlphaComponent(0.14).setFill(); ring.fill() }
            (hovered ? accent : EditorTheme.ink.withAlphaComponent(0.36)).setStroke()
            ring.stroke()
        }
        guard progress > 0 else { return }

        // Un leggero rimbalzo del riempimento, poi il segno di spunta si traccia.
        let grow = min(progress / 0.6, 1)
        let overshoot = animating ? sin(progress * .pi) * 0.1 : 0
        let inset = box.width / 2 * (1 - grow) - box.width / 2 * overshoot
        accent.setFill()
        NSBezierPath(ovalIn: box.insetBy(dx: inset - 0.6, dy: inset - 0.6)).fill()
        if animating {
            let spread = 6 * progress
            accent.withAlphaComponent(0.35 * (1 - progress)).setStroke()
            let halo = NSBezierPath(ovalIn: box.insetBy(dx: -spread, dy: -spread))
            halo.lineWidth = 1.5
            halo.stroke()
        }
        let draw = max(0, (progress - 0.35) / 0.65)
        guard draw > 0 else { return }
        let a = NSPoint(x: frame.minX + frame.width * 0.29, y: frame.minY + frame.height * 0.52)
        let b = NSPoint(x: frame.minX + frame.width * 0.44, y: frame.minY + frame.height * 0.67)
        let c = NSPoint(x: frame.minX + frame.width * 0.72, y: frame.minY + frame.height * 0.35)
        func mix(_ p: NSPoint, _ q: NSPoint, _ t: CGFloat) -> NSPoint { NSPoint(x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t) }
        let tick = NSBezierPath()
        tick.lineWidth = 1.7
        tick.lineCapStyle = .round
        tick.lineJoinStyle = .round
        tick.move(to: a)
        tick.line(to: mix(a, b, min(draw / 0.35, 1)))
        if draw > 0.35 { tick.line(to: mix(b, c, (draw - 0.35) / 0.65)) }
        NSColor.white.setStroke()
        tick.stroke()
    }
}
