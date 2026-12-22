import AppKit
import Combine
import FoglioCore
import ServiceManagement

enum Appearance: String, CaseIterable {
    case system, light, dark
    var name: String { self == .system ? tr("System") : self == .light ? tr("Light") : tr("Dark") }
    var value: NSAppearance? { self == .system ? nil : NSAppearance(named: self == .light ? .aqua : .darkAqua) }
}

/// App preferences, stored in UserDefaults.
@MainActor
final class Preferences: ObservableObject {
    static let baseSizes: ClosedRange<Double> = 12...18
    private let defaults: UserDefaults
    private static let languageKey = "AppleLanguages"

    /// Preferred languages of this app alone, or of the whole Mac.
    private static func languages(_ domain: CFString) -> [String] {
        CFPreferencesCopyValue(languageKey as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] ?? []
    }

    static func resolved(_ choice: Language?) -> Language { choice ?? .best(for: languages(kCFPreferencesAnyApplication)) }

    @Published var baseSize: Double { didSet { defaults.set(baseSize, forKey: "baseSize") } }
    @Published var showInDock: Bool { didSet { defaults.set(showInDock, forKey: "showInDock") } }
    @Published var hotKeys: Bool { didSet { defaults.set(hotKeys, forKey: "hotKeys") } }
    @Published var floatNew: Bool { didSet { defaults.set(floatNew, forKey: "floatNew") } }
    @Published var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    @Published var newColor: MemoColor? { didSet { defaults.set(newColor?.rawValue, forKey: "newColor") } }
    /// `nil` follows the Mac. Stored where System Settings keeps the per-app language, so the two always agree.
    @Published var language: Language? {
        didSet {
            if let language { defaults.set([language.rawValue], forKey: Self.languageKey) } else { defaults.removeObject(forKey: Self.languageKey) }
        }
    }
    @Published private(set) var loginError: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: ["baseSize": 14.0, "showInDock": true, "hotKeys": true, "floatNew": false])
        let size = defaults.double(forKey: "baseSize")
        baseSize = min(max(size, Self.baseSizes.lowerBound), Self.baseSizes.upperBound)
        showInDock = defaults.bool(forKey: "showInDock")
        hotKeys = defaults.bool(forKey: "hotKeys")
        floatNew = defaults.bool(forKey: "floatNew")
        appearance = defaults.string(forKey: "appearance").flatMap(Appearance.init(rawValue:)) ?? .system
        language = Self.languages(kCFPreferencesCurrentApplication).first.flatMap(Language.init(preference:))
        newColor = defaults.string(forKey: "newColor").flatMap(MemoColor.init(rawValue:))
    }

    /// The chosen color or, in rotation, the least used among current memos.
    func colorForNewMemo(existing: [Memo]) -> MemoColor {
        if let newColor { return newColor }
        let palette = MemoColor.allCases.filter { $0 != .graphite }
        return palette.min { a, b in
            existing.count { $0.color == a } < existing.count { $0.color == b }
        } ?? .sand
    }

    var opensAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                loginError = nil
            } catch { loginError = error.localizedDescription }
        }
    }
}
