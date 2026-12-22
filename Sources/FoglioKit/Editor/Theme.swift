import AppKit
import FoglioCore
import SwiftUI

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    static func adaptive(_ light: NSColor, _ dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }
}

extension MemoColor {
    var paper: NSColor { .adaptive(NSColor(hex: hex.paper.0), NSColor(hex: hex.paper.1)) }
    var accent: NSColor { .adaptive(NSColor(hex: hex.accent.0), NSColor(hex: hex.accent.1)) }
}

extension Highlight {
    var name: String {
        switch self {
        case .yellow: tr("Yellow")
        case .green: tr("Green")
        case .blue: tr("Blue")
        case .pink: tr("Pink")
        }
    }

    var color: NSColor {
        switch self {
        case .yellow: .adaptive(NSColor(hex: 0xFFE27A, alpha: 0.75), NSColor(hex: 0xE3B93B, alpha: 0.36))
        case .green: .adaptive(NSColor(hex: 0xB9E8A2, alpha: 0.8), NSColor(hex: 0x6FBF56, alpha: 0.36))
        case .blue: .adaptive(NSColor(hex: 0xB3DAFB, alpha: 0.8), NSColor(hex: 0x4E9EE0, alpha: 0.38))
        case .pink: .adaptive(NSColor(hex: 0xFBC1D6, alpha: 0.8), NSColor(hex: 0xDE6A97, alpha: 0.38))
        }
    }
}

/// Turns meaning (block kind, style) into appearance. The only place where typography is decided.
struct EditorTheme {
    static let markerWidth: CGFloat = 25
    static let indentWidth: CGFloat = 22
    static let ink = NSColor.adaptive(NSColor(hex: 0x23232A), NSColor(hex: 0xEDEDF0))

    var baseSize: CGFloat = 14

    func font(_ kind: BlockKind, _ style: InlineStyle) -> NSFont {
        let factor: CGFloat = kind == .title ? 1.57 : kind == .heading ? 1.18 : 1
        let size = (baseSize * factor * style.size.scale).rounded()
        let weight: NSFont.Weight = kind == .title ? .bold : (kind == .heading || style.bold) ? .semibold : .regular
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        guard style.italic else { return font }
        return NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic)),
                      size: size) ?? font
    }

    func paragraphStyle(_ kind: BlockKind, indent: Int) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 2.5
        switch kind {
        case .title: p.paragraphSpacing = 7; p.lineSpacing = 1
        case .heading: p.paragraphSpacingBefore = 8; p.paragraphSpacing = 4
        case .body: p.paragraphSpacing = 5
        case .todo: p.paragraphSpacing = 5
        case .bullet, .number: p.paragraphSpacing = 3
        }
        if kind.isList {
            p.firstLineHeadIndent = CGFloat(indent) * Self.indentWidth
            p.headIndent = p.firstLineHeadIndent + Self.markerWidth
        }
        p.tabStops = []
        p.defaultTabInterval = 28
        return p
    }

    func attributes(_ kind: BlockKind, _ style: InlineStyle, indent: Int = 0, link: Any? = nil) -> [NSAttributedString.Key: Any] {
        var a: [NSAttributedString.Key: Any] = [
            .font: font(kind, style),
            .foregroundColor: Self.ink,
            .paragraphStyle: paragraphStyle(kind, indent: indent),
            .memoStyle: StyleBox(style),
        ]
        if kind == .title || kind == .heading { a[.memoBlock] = kind.rawValue }
        if style.underline { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if style.strike { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if let h = style.highlight { a[.backgroundColor] = h.color }
        if let link { a[.link] = link }
        return a
    }
}

extension NSAttributedString.Key {
    /// `StyleBox`: the style chosen by the user. Fonts and colors derive from this, never the other way round.
    static let memoStyle = NSAttributedString.Key("foglio.style")
    /// "title" or "heading". The paragraph's first character decides.
    static let memoBlock = NSAttributedString.Key("foglio.block")
}

final class StyleBox: NSObject {
    let style: InlineStyle
    init(_ style: InlineStyle) { self.style = style }
    override func isEqual(_ object: Any?) -> Bool { (object as? StyleBox)?.style == style }
    override var hash: Int { style.hashValue }
}
