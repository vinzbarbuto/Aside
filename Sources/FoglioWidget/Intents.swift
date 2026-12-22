import AppIntents
import FoglioCore
import WidgetKit

/// Completes or reopens a task without opening the app.
struct SetTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Complete Task"
    static let isDiscoverable = false

    @Parameter(title: "Memo") var memo: String
    @Parameter(title: "Task") var task: String
    @Parameter(title: "Completed") var done: Bool

    init() {}
    init(_ block: Block, in memo: Memo) {
        self.memo = memo.id.uuidString
        task = block.id.uuidString
        done = !block.done
    }

    func perform() async throws -> some IntentResult {
        if let memo = UUID(uuidString: memo), let task = UUID(uuidString: task) {
            try WidgetInbox(root: MemoStorage.defaultRoot).add(TaskRequest(memo: memo, task: task, done: done))
            WidgetCenter.shared.reloadAllTimelines()
        }
        return .result()
    }
}

/// Shows the next memo in the widgets of one size.
struct NextMemoIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Memo"
    static let isDiscoverable = false

    @Parameter(title: "Size") var size: String

    init() {}
    init(_ size: WidgetChoices.Size) { self.size = size.rawValue }

    func perform() async throws -> some IntentResult {
        if let size = WidgetChoices.Size(rawValue: size) {
            let root = MemoStorage.defaultRoot
            var choices = WidgetChoices.load(root: root)
            choices.showNext(size, in: MemoSource.load())
            try choices.save(root: root)
            WidgetCenter.shared.reloadTimelines(ofKind: FeaturedMemoWidget.kind)
        }
        return .result()
    }
}
