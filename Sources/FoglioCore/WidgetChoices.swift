import Foundation

/// Which memos each widget size shows. Chosen in the app or with the button in the widget.
/// macOS gives widget options only to extensions signed by an Apple developer team, so they are kept here instead.
public struct WidgetChoices: Codable, Hashable, Sendable {
    public enum Size: String, Codable, CaseIterable, Sendable { case small, medium, large }

    private var memos: [String: UUID] = [:]
    private var scopes: [String: WidgetContent.Scope] = [:]

    public init() {}

    /// `nil`: the memo marked "Show in Widget", or the last modified.
    public subscript(memo size: Size) -> UUID? {
        get { memos[size.rawValue] }
        set { memos[size.rawValue] = newValue }
    }

    public subscript(tasks size: Size) -> WidgetContent.Scope {
        get { scopes[size.rawValue] ?? .all }
        set { scopes[size.rawValue] = newValue == .all ? nil : newValue }
    }

    public mutating func clearMemos() { memos = [:] }

    /// The memo to show among the visible ones.
    public func featured(_ size: Size, in memos: [Memo]) -> Memo? {
        memos.first { $0.id == self[memo: size] } ?? memos.first(where: \.inWidget) ?? memos.max { $0.modifiedAt < $1.modifiedAt }
    }

    /// Moves on to the memo after the one shown, in library order, starting over at the end.
    public mutating func showNext(_ size: Size, in memos: [Memo]) {
        let sorted = memos.sorted { $0.order < $1.order }
        guard let current = featured(size, in: memos), let i = sorted.firstIndex(where: { $0.id == current.id }) else { return }
        self[memo: size] = sorted[(i + 1) % sorted.count].id
    }

    // In the Widget folder, the only one the widget can write to. Without an extension: it is not a request.
    private static func file(_ root: URL) -> URL { WidgetInbox(root: root).folder.appendingPathComponent("choices") }

    public static func load(root: URL) -> WidgetChoices {
        (try? Data(contentsOf: file(root))).flatMap { try? JSONDecoder().decode(WidgetChoices.self, from: $0) } ?? WidgetChoices()
    }

    public func save(root: URL) throws {
        try WidgetInbox(root: root).prepare()
        try JSONEncoder().encode(self).write(to: Self.file(root), options: .atomic)
    }
}
