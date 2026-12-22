import Foundation

/// Up to version 1.0 the app was called Foglio: brings over its memos and preferences, once.
public enum Migration {
    public static let oldBundleID = "app.foglio.Foglio"
    public static var oldRoot: URL { MemoStorage.defaultRoot.deletingLastPathComponent().appendingPathComponent("Foglio", isDirectory: true) }

    /// Copies the old data only if the new folder does not exist yet. The old folder stays as it is.
    /// The copy appears all at once: if it is interrupted, the next launch tries again.
    @discardableResult
    public static func copyData(from old: URL, to new: URL) throws -> Bool {
        let files = FileManager.default
        guard !files.fileExists(atPath: new.path), files.fileExists(atPath: old.appendingPathComponent("Memos").path) else { return false }
        let partial = new.deletingLastPathComponent().appendingPathComponent(".\(new.lastPathComponent)-\(UUID().uuidString)")
        do {
            try files.copyItem(at: old, to: partial)
            try files.moveItem(at: partial, to: new)
        } catch {
            try? files.removeItem(at: partial)
            throw error
        }
        return true
    }

    public static func copyPreferences(from old: UserDefaults?, to new: UserDefaults) {
        for key in ["baseSize", "showInDock", "hotKeys", "floatNew", "appearance", "newColor"] {
            if let value = old?.object(forKey: key) { new.set(value, forKey: key) }
        }
    }

    /// The language is read from the old app's own settings: `UserDefaults` would also answer with the language of the Mac.
    public static func copyLanguage() {
        let key = "AppleLanguages" as CFString
        if let own = CFPreferencesCopyValue(key, oldBundleID as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) {
            CFPreferencesSetAppValue(key, own, kCFPreferencesCurrentApplication)
        }
    }

    public static func run() throws {
        // Test runs with their own folder must not see the real data.
        guard ProcessInfo.processInfo.environment["ASIDE_HOME"]?.isEmpty ?? true else { return }
        guard try copyData(from: oldRoot, to: MemoStorage.defaultRoot) else { return }
        copyPreferences(from: UserDefaults(suiteName: oldBundleID), to: .standard)
        copyLanguage()
    }
}
