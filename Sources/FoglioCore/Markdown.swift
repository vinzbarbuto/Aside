import Foundation

public enum Markdown {
    public static func export(_ blocks: [Block]) -> String {
        blocks.indices.map { i in
            let b = blocks[i]
            let pad = String(repeating: "    ", count: b.indent)
            let text = b.runs.map(inline).joined()
            return switch b.kind {
            case .body: text
            case .title: "# " + b.text
            case .heading: "## " + b.text
            case .bullet: pad + "- " + text
            case .number: pad + "\(BlockOps.ordinal(of: i, in: blocks)). " + text
            case .todo: pad + (b.done ? "- [x] " : "- [ ] ") + text
            }
        }.joined(separator: "\n")
    }

    private static func inline(_ run: Run) -> String {
        // I marcatori non possono toccare spazi, quindi restano attaccati al testo.
        let core = run.text.trimmingCharacters(in: .whitespaces)
        guard !core.isEmpty, let range = run.text.range(of: core) else { return run.text }
        var s = core
        if run.style.bold { s = "**\(s)**" }
        if run.style.italic { s = "*\(s)*" }
        if run.style.strike { s = "~~\(s)~~" }
        if let link = run.link, link != core { s = "[\(s)](\(link))" }
        return run.text[..<range.lowerBound] + s + run.text[range.upperBound...]
    }

    /// Riconosce il prefisso di una riga ("- ", "1. ", "[ ] ", "# "…). Usato mentre si scrive e quando si incolla.
    public static func prefix(of line: String) -> (kind: BlockKind, done: Bool, length: Int)? {
        let patterns: [(String, BlockKind, Bool)] = [
            (#"^[-*•] \[ ?\] "#, .todo, false), (#"^[-*•] \[[xX]\] "#, .todo, true),
            (#"^\[ ?\] "#, .todo, false), (#"^\[[xX]\] "#, .todo, true),
            (#"^[-*•] "#, .bullet, false), (#"^\d{1,3}[.)] "#, .number, false),
            (#"^# "#, .title, false), (#"^##+ "#, .heading, false),
        ]
        for (pattern, kind, done) in patterns {
            if let r = line.range(of: pattern, options: .regularExpression) {
                return (kind, done, line[r].utf16.count)
            }
        }
        return nil
    }

    /// Testo semplice in blocchi, riconoscendo liste e checklist.
    public static func parse(_ text: String) -> [Block] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\u{2029}", with: "\n")
        return normalized.components(separatedBy: "\n").map { line in
            let body = line.drop { $0 == " " || $0 == "\t" }
            let lead = line[..<body.startIndex].reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            guard let p = prefix(of: String(body)) else { return Block(.body, line) }
            var b = Block(p.kind, String(body.utf16.dropFirst(p.length)) ?? "", done: p.done)
            if p.kind.isList { b.indent = min(lead / 2 > 0 ? max(1, lead / 4) : 0, Block.maxIndent) }
            return b
        }
    }
}
