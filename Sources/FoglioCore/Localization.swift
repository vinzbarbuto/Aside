import Foundation

/// Languages the interface is translated into. Raw values are the `.lproj` names.
public enum Language: String, CaseIterable, Sendable {
    case english = "en", italian = "it"

    /// Each language in its own name, so it can be found whatever the current one is.
    public var name: String { self == .english ? "English" : "Italiano" }

    public init?(preference: String) { self.init(rawValue: String(preference.prefix(2))) }

    /// The best match for a list of preferences such as ["it-IT", "en"]; English if there is none.
    public static func best(for preferences: [String]) -> Language {
        Bundle.preferredLocalizations(from: allCases.map(\.rawValue), forPreferences: preferences).first.flatMap { Language(rawValue: $0) } ?? .english
    }
}

/// The language in use. Set on the main thread at launch and when the user changes it.
public enum Localization {
    nonisolated(unsafe) fileprivate static var bundle = Bundle.main
    nonisolated(unsafe) private static var chosen: Language?

    /// `nil` follows the system.
    public static func use(_ language: Language?) {
        chosen = language
        bundle = language.flatMap { Bundle.main.path(forResource: $0.rawValue, ofType: "lproj") }.flatMap(Bundle.init(path:)) ?? .main
    }

    public static var locale: Locale { Locale(identifier: chosen?.rawValue ?? Bundle.main.preferredLocalizations.first ?? "en") }

    // The widget runs in its own process and cannot read the app's preferences: the choice is shared through a file.
    private static func file(_ root: URL) -> URL { root.appendingPathComponent("language") }

    public static func share(_ language: Language?, root: URL) {
        guard shared(root: root) != language else { return }
        if let language {
            try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try? Data(language.rawValue.utf8).write(to: file(root), options: .atomic)
        } else { try? FileManager.default.removeItem(at: file(root)) }
    }

    public static func shared(root: URL) -> Language? {
        (try? String(contentsOf: file(root), encoding: .utf8)).flatMap { Language(rawValue: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
}

/// Text in the language in use. Keys are the English text; translations are in `Resources/*/*.lproj`.
/// A key without a translation shows up in English.
public func tr(_ text: String.LocalizationValue) -> String { String(localized: text, bundle: Localization.bundle) }
