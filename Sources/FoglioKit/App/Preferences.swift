import AppKit
import Combine
import FoglioCore
import ServiceManagement

enum Appearance: String, CaseIterable {
    case system, light, dark
    var name: String { self == .system ? "Sistema" : self == .light ? "Chiaro" : "Scuro" }
    var value: NSAppearance? { self == .system ? nil : NSAppearance(named: self == .light ? .aqua : .darkAqua) }
}

/// Preferenze dell'app, salvate in UserDefaults.
@MainActor
final class Preferences: ObservableObject {
    static let baseSizes: ClosedRange<Double> = 12...18
    private let defaults: UserDefaults

    @Published var baseSize: Double { didSet { defaults.set(baseSize, forKey: "baseSize") } }
    @Published var showInDock: Bool { didSet { defaults.set(showInDock, forKey: "showInDock") } }
    @Published var hotKeys: Bool { didSet { defaults.set(hotKeys, forKey: "hotKeys") } }
    @Published var floatNew: Bool { didSet { defaults.set(floatNew, forKey: "floatNew") } }
    @Published var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    @Published var newColor: MemoColor? { didSet { defaults.set(newColor?.rawValue, forKey: "newColor") } }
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
        newColor = defaults.string(forKey: "newColor").flatMap(MemoColor.init(rawValue:))
    }

    /// Colore scelto oppure, a rotazione, quello meno usato tra i memo presenti.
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
