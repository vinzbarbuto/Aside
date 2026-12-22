import Foundation

/// Un file JSON per memo. Le scritture sono atomiche: un'interruzione non lascia mai un file a metà.
public final class MemoStorage {
    public struct LoadResult {
        public var memos: [Memo] = []
        /// File non leggibili, messi da parte e mai cancellati.
        public var damaged: [String] = []
        /// File scritti da una versione più recente, lasciati intatti.
        public var newer: [String] = []
        public init() {}
    }

    public let root: URL
    private var folder: URL { root.appendingPathComponent("Memos", isDirectory: true) }

    public init(root: URL) { self.root = root }

    /// Cartella predefinita. Usa la home reale: nel widget, che è in sandbox, `NSHomeDirectory()` è il container.
    public static var defaultRoot: URL {
        if let custom = ProcessInfo.processInfo.environment["FOGLIO_HOME"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { String(cString: $0) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Foglio", isDirectory: true)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .millisecondsSince1970
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .millisecondsSince1970
        return d
    }()

    private struct Header: Decodable { var version: Int }

    /// `quarantine: false` per i lettori, come il widget, che non devono toccare i file.
    public func loadAll(quarantine: Bool = true) throws -> LoadResult {
        var result = LoadResult()
        let fm = FileManager.default
        guard fm.fileExists(atPath: folder.path) else { return result }
        for url in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where url.pathExtension == "json" {
            // Un errore di lettura del disco non significa che il file sia danneggiato: non va spostato.
            guard let data = try? Data(contentsOf: url) else { result.damaged.append(url.lastPathComponent); continue }
            if let header = try? Self.decoder.decode(Header.self, from: data), header.version > Memo.currentVersion {
                result.newer.append(url.lastPathComponent)
                continue
            }
            do { result.memos.append(try Self.decoder.decode(Memo.self, from: data)) } catch {
                result.damaged.append(url.lastPathComponent)
                if quarantine { setAside(url) }
            }
        }
        result.memos.sort { $0.order < $1.order }
        return result
    }

    private func setAside(_ url: URL) {
        let dir = root.appendingPathComponent("Danneggiati", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = "\(url.deletingPathExtension().lastPathComponent)-\(Int(Date().timeIntervalSince1970)).json"
        try? FileManager.default.moveItem(at: url, to: dir.appendingPathComponent(name))
    }

    private func url(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }

    public func save(_ memo: Memo) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Self.encoder.encode(memo).write(to: url(memo.id), options: .atomic)
    }

    public func delete(_ id: UUID) throws {
        let target = url(id)
        if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
    }
}
