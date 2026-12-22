import Foundation
import FoglioCore
import Testing

/// Reads the sources: every text in the interface must have an Italian translation.
@Suite struct LocalizationTests {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Replaces `\(…)` and format specifiers with the same placeholder.
    private func normalized(_ s: String) -> String {
        var out = "", rest = Substring(s)
        while let c = rest.first {
            if rest.hasPrefix("\\(") {
                rest = rest.dropFirst(2)
                var depth = 1
                while depth > 0, let d = rest.popFirst() { depth += d == "(" ? 1 : d == ")" ? -1 : 0 }
                out += "%"
            } else if rest.hasPrefix("%lld") { out += "%"; rest = rest.dropFirst(4) }
            else if rest.hasPrefix("%@") { out += "%"; rest = rest.dropFirst(2) }
            else { out.append(c); rest = rest.dropFirst() }
        }
        return out
    }

    /// The literals that follow `prefix`, up to the closing quote, skipping over interpolations.
    private func literals(in code: String, after prefix: String) -> [String] {
        code.components(separatedBy: prefix + "\"").dropFirst().map { tail in
            var text = "", depth = 0, last: Character = " "
            for c in tail {
                if c == "\"" && depth == 0 { break }
                if c == "(" && (depth > 0 || last == "\\") { depth += 1 } else if c == ")" && depth > 0 { depth -= 1 }
                text.append(c); last = c
            }
            return text
        }
    }

    private func check(_ folders: [String], _ table: String, prefixes: [String]) throws {
        let url = root.appendingPathComponent("Resources/\(table)/it.lproj/Localizable.strings")
        let italian = try #require(NSDictionary(contentsOf: url) as? [String: String])
        let keys = Set(italian.keys.map(normalized))
        var used: Set<String> = []
        for folder in folders {
            let files = FileManager.default.enumerator(at: root.appendingPathComponent("Sources/\(folder)"), includingPropertiesForKeys: nil)!
            for case let file as URL in files where file.pathExtension == "swift" {
                let code = try String(contentsOf: file, encoding: .utf8)
                for prefix in prefixes { used.formUnion(literals(in: code, after: prefix).map(normalized).filter { $0 != "%" }) }
            }
        }
        #expect(used.subtracting(keys).sorted() == [], "missing translations")
        #expect(keys.subtracting(used).sorted() == [], "unused translations")
        for (key, value) in italian {
            #expect(normalized(key).filter { $0 == "%" }.count == normalized(value).filter { $0 == "%" }.count, "\(key)")
        }
    }

    @Test func picksTheRightLanguage() throws {
        #expect(Language.best(for: ["it-IT", "en-US"]) == .italian)
        #expect(Language.best(for: ["en-GB", "it"]) == .english)
        #expect(Language.best(for: ["fr-FR"]) == .english && Language.best(for: []) == .english)
        #expect(Language(preference: "it-CH") == .italian && Language(preference: "de") == nil)
    }

    @Test func choiceReachesTheWidget() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("foglio-\(UUID())")
        #expect(Localization.shared(root: root) == nil)
        Localization.share(.italian, root: root)
        #expect(Localization.shared(root: root) == .italian)
        Localization.share(nil, root: root)
        #expect(Localization.shared(root: root) == nil)
    }

    @Test func appIsTranslated() throws { try check(["FoglioKit", "FoglioCore"], "App", prefixes: ["tr("]) }

    @Test func widgetIsTranslated() throws {
        try check(["FoglioWidget", "FoglioCore"], "Widget",
                  prefixes: ["tr(", "LocalizedStringResource = ", "@Parameter(title: ",
                             ".configurationDisplayName(", ".description("])
    }
}
