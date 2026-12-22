import FoglioCore
import SwiftUI
import WidgetKit

// The widget reads the app's files without changing them. Ticks go through WidgetInbox.

enum MemoSource {
    /// Visible memos, including ticks the app has not applied yet.
    static func load() -> [Memo] {
        let root = MemoStorage.defaultRoot
        Localization.use(Localization.shared(root: root))
        // Read requests before memos: if the app applies them in the meantime, the result is the same.
        let requests = WidgetInbox(root: root).pending().map(\.request)
        let all = (try? MemoStorage(root: root).loadAll(quarantine: false).memos) ?? []
        return all.filter { !$0.isTrashed && !$0.isEmpty }.map { memo in
            var memo = memo
            requests.forEach { memo.apply($0) }
            return memo
        }
    }
}

struct MemoEntry: TimelineEntry {
    let date: Date
    let memos: [Memo]
    var choices = WidgetChoices()

    static var sample: MemoEntry {
        func memo(_ title: String, _ color: MemoColor, done: [String], open: [String]) -> Memo {
            var m = Memo()
            m.color = color
            m.blocks = [Block(.title, title)] + open.map { Block(.todo, $0) } + done.map { Block(.todo, $0, done: true) }
            return m
        }
        return MemoEntry(date: .now, memos: [
            memo(tr("Weekend"), .sand, done: [tr("Book the train"), tr("Pack a bag")], open: [tr("Buy bread"), tr("Call Marta"), tr("Water the plants")]),
            memo(tr("Site launch"), .sky, done: [tr("Logo")], open: [tr("Review the copy"), tr("Homepage photos")]),
        ])
    }
}

struct MemoProvider: TimelineProvider {
    private func load() -> MemoEntry {
        MemoEntry(date: .now, memos: MemoSource.load(), choices: .load(root: MemoStorage.defaultRoot))
    }

    func placeholder(in context: Context) -> MemoEntry { .sample }
    func getSnapshot(in context: Context, completion: @escaping (MemoEntry) -> Void) {
        let entry = load()
        completion(context.isPreview && entry.memos.isEmpty ? .sample : entry)
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<MemoEntry>) -> Void) {
        // The app notifies every change; half an hour is only a safety net.
        completion(Timeline(entries: [load()], policy: .after(.now.addingTimeInterval(1800))))
    }
}

struct FeaturedMemoWidget: Widget {
    nonisolated static let kind = "app.foglio.memo"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: MemoProvider()) { entry in
            SizeReader { size in
                let memo = entry.choices.featured(size, in: entry.memos)
                FeaturedMemoView(memo: memo, size: size, canSwitch: entry.memos.count > 1)
                    .containerBackground(for: .widget) { Paper(color: memo?.color ?? .sand) }
            }
        }
        .configurationDisplayName("Memo")
        .description("A memo of your choice, with tasks to tick off.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct OpenTasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.foglio.tasks", provider: MemoProvider()) { entry in
            SizeReader { OpenTasksView(memos: entry.memos, scope: entry.choices[tasks: $0], size: $0) }
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("To Do")
        .description("Open tasks from all your memos, or only from those you choose.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

private struct SizeReader<Content: View>: View {
    @Environment(\.widgetFamily) private var family
    @ViewBuilder let content: (WidgetChoices.Size) -> Content
    var body: some View { content(family == .systemSmall ? .small : family == .systemMedium ? .medium : .large) }
}

@main
struct FoglioWidgets: WidgetBundle {
    init() { Localization.use(Localization.shared(root: MemoStorage.defaultRoot)) }
    var body: some Widget {
        FeaturedMemoWidget()
        OpenTasksWidget()
    }
}
