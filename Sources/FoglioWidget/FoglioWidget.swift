import FoglioCore
import SwiftUI
import WidgetKit

// Il widget legge gli stessi file dell'app, in sola lettura. I clic passano dai link foglio://:
// spuntare un'attività la modifica nell'app, che poi chiede l'aggiornamento del widget.

struct MemoEntry: TimelineEntry {
    let date: Date
    let memos: [Memo]

    /// Il memo scelto con "Mostra nel widget", altrimenti l'ultimo modificato.
    var featured: Memo? { memos.first(where: \.inWidget) ?? memos.max { $0.modifiedAt < $1.modifiedAt } }

    static var sample: MemoEntry {
        var m = Memo()
        m.blocks = [Block(.title, "Weekend"), Block(.todo, "Prenotare il treno", done: true), Block(.todo, "Comprare il pane"), Block(.todo, "Chiamare Marta")]
        return MemoEntry(date: .now, memos: [m])
    }
}

struct MemoProvider: TimelineProvider {
    private func load() -> MemoEntry {
        let all = (try? MemoStorage(root: MemoStorage.defaultRoot).loadAll(quarantine: false).memos) ?? []
        return MemoEntry(date: .now, memos: all.filter { !$0.isTrashed && !$0.isEmpty })
    }

    func placeholder(in context: Context) -> MemoEntry { .sample }
    func getSnapshot(in context: Context, completion: @escaping (MemoEntry) -> Void) {
        let entry = load()
        completion(context.isPreview && entry.memos.isEmpty ? .sample : entry)
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<MemoEntry>) -> Void) {
        // L'app avvisa a ogni modifica; mezz'ora è solo una rete di sicurezza.
        completion(Timeline(entries: [load()], policy: .after(.now.addingTimeInterval(1800))))
    }
}

private func color(_ pair: (UInt32, UInt32), _ scheme: ColorScheme) -> Color {
    let hex = scheme == .dark ? pair.1 : pair.0
    return Color(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
}

private enum Link_ {
    static func open(_ memo: Memo) -> URL { URL(string: "foglio://open?memo=\(memo.id.uuidString)")! }
    static func toggle(_ task: Block, _ memo: Memo) -> URL { URL(string: "foglio://toggle?memo=\(memo.id.uuidString)&task=\(task.id.uuidString)")! }
    static let new = URL(string: "foglio://new")!
}

private struct TaskRow: View {
    @Environment(\.colorScheme) private var scheme
    let task: Block
    let memo: Memo
    var body: some View {
        HStack(spacing: 7) {
            Link(destination: Link_.toggle(task, memo)) {
                Image(systemName: task.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14)).foregroundStyle(task.done ? color(memo.color.hex.accent, scheme) : .secondary)
            }
            .accessibilityLabel(task.done ? "Riapri \(task.text)" : "Completa \(task.text)")
            Text(task.text).font(.system(size: 12.5)).lineLimit(1).strikethrough(task.done).opacity(task.done ? 0.45 : 1)
            Spacer(minLength: 0)
        }
    }
}

private struct EmptyMemo: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "note.text").font(.system(size: 22, weight: .light))
            Text("Nessun memo").font(.system(size: 12))
        }
        .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FeaturedMemoView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let entry: MemoEntry

    private var limit: Int { family == .systemLarge ? 11 : 4 }

    var body: some View {
        Group {
            if let memo = entry.featured { content(memo) } else { EmptyMemo().widgetURL(Link_.new) }
        }
        .containerBackground(for: .widget) { color((entry.featured?.color ?? .sand).hex.paper, scheme) }
    }

    private func content(_ memo: Memo) -> some View {
        // Prima ciò che resta da fare, poi il fatto; con "Nascondi completate" solo il primo gruppo.
        let titleIndex = memo.blocks.firstIndex { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty } ?? 0
        let rest = memo.blocks.dropFirst(titleIndex + 1).filter { !$0.runs.isEmpty && !(memo.hideCompleted && $0.isDoneTask) }
        let rows = Array((rest.filter { !$0.isDoneTask } + rest.filter(\.isDoneTask)).prefix(limit))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(color(memo.color.hex.accent, scheme)).frame(width: 8, height: 8)
                Text(memo.title).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                if !memo.tasks.isEmpty {
                    Text("\(memo.tasks.count - memo.openTasks.count)/\(memo.tasks.count)").font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            ForEach(rows) { block in
                if block.kind == .todo { TaskRow(task: block, memo: memo) } else {
                    Text((block.kind == .bullet || block.kind == .number ? "•  " : "") + block.text)
                        .font(.system(size: 12.5, weight: block.kind == .heading ? .semibold : .regular)).lineLimit(family == .systemLarge ? 2 : 1)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(Link_.open(memo))
    }
}

struct OpenTasksView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MemoEntry

    var body: some View {
        let all = entry.memos.sorted { $0.order < $1.order }.flatMap { m in m.openTasks.map { (memo: m, task: $0) } }
        let limit = family == .systemLarge ? 11 : 4
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Da fare").font(.system(size: 13.5, weight: .semibold))
                Spacer()
                Text("\(all.count)").font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
                Link(destination: Link_.new) { Image(systemName: "plus").font(.system(size: 12, weight: .semibold)) }.accessibilityLabel("Nuovo memo")
            }
            if all.isEmpty {
                Text("Tutto fatto").font(.system(size: 12.5)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            ForEach(all.prefix(limit), id: \.task.id) { TaskRow(task: $0.task, memo: $0.memo) }
            Spacer(minLength: 0)
        }
        .containerBackground(.background, for: .widget)
    }
}

struct FeaturedMemoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.foglio.memo", provider: MemoProvider()) { FeaturedMemoView(entry: $0) }
            .configurationDisplayName("Memo")
            .description("Il memo scelto con «Mostra nel widget», oppure l'ultimo modificato.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct OpenTasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.foglio.tasks", provider: MemoProvider()) { OpenTasksView(entry: $0) }
            .configurationDisplayName("Da fare")
            .description("Le attività aperte di tutti i memo.")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}

@main
struct FoglioWidgets: WidgetBundle {
    var body: some Widget {
        FeaturedMemoWidget()
        OpenTasksWidget()
    }
}
