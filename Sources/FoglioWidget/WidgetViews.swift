import AppIntents
import FoglioCore
import SwiftUI
import WidgetKit

enum WidgetLink {
    static func open(_ memo: Memo) -> URL { URL(string: "foglio://open?memo=\(memo.id.uuidString)")! }
    static let library = URL(string: "foglio://open")!
    static let new = URL(string: "foglio://new")!
}

private func color(_ pair: (UInt32, UInt32), _ scheme: ColorScheme) -> Color {
    let hex = scheme == .dark ? pair.1 : pair.0
    return Color(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
}

private func more(_ n: Int) -> String { n == 1 ? tr("+1 more") : tr("+\(n) more") }

struct Paper: View {
    @Environment(\.colorScheme) private var scheme
    let color: MemoColor
    var body: some View { FoglioWidget.color(color.hex.paper, scheme) }
}

/// The memo's color. When macOS shows widgets in a single tint, the system decides.
private struct Accent: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode
    let memo: MemoColor
    var forText = false

    func body(content: Content) -> some View {
        let accent = color(memo.hex.accent, scheme)
        // On light paper the accents are too faint for small text.
        let shade = forText && scheme == .light ? accent.mix(with: .black, by: 0.35) : accent
        content.foregroundStyle(mode == .fullColor ? AnyShapeStyle(shade) : AnyShapeStyle(.primary)).widgetAccentable()
    }
}

private extension View {
    func accent(_ memo: MemoColor, forText: Bool = false) -> some View { modifier(Accent(memo: memo, forText: forText)) }
}

/// The circle to tick: it changes at once, without waiting for the widget to refresh.
private struct Tick: View {
    let task: Block
    let memo: Memo
    var size: CGFloat = 16

    private struct Style: ToggleStyle {
        let color: MemoColor
        let size: CGFloat
        func makeBody(configuration: Configuration) -> some View {
            Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle")
                .font(.system(size: size))
                .accent(color)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 8, height: size + 8)   // easier to hit
                .contentShape(Rectangle())
        }
    }

    var body: some View {
        Toggle(isOn: task.done, intent: SetTaskIntent(task, in: memo)) { Text(task.text) }
            .toggleStyle(Style(color: memo.color, size: size))
            .padding(-4)
            .accessibilityLabel(task.text)
    }
}

private struct TaskRow: View {
    let task: Block
    let memo: Memo
    var showsMemo = false

    var body: some View {
        HStack(spacing: 8) {
            Tick(task: task, memo: memo)
            Link(destination: WidgetLink.open(memo)) {
                HStack(spacing: 6) {
                    Text(task.text).font(.system(size: 13)).lineLimit(1).foregroundStyle(Color.primary)   // not the link style
                    Spacer(minLength: 0)
                    if showsMemo { Text(memo.title).font(.system(size: 11)).foregroundStyle(Color.secondary).lineLimit(1).frame(maxWidth: 90, alignment: .trailing) }
                }
                .contentShape(Rectangle())
            }
        }
        .frame(height: 22)
    }
}

private struct Ring: View {
    let memo: Memo
    var body: some View {
        let done = memo.tasks.count - memo.openTasks.count
        ZStack {
            Circle().stroke(.primary.opacity(0.1), lineWidth: 5)
            Circle().trim(from: 0, to: Double(done) / Double(max(1, memo.tasks.count)))
                .stroke(style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90)).accent(memo.color)
            if memo.openTasks.isEmpty {
                Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).accent(memo.color)
            } else {
                Text("\(memo.openTasks.count)").font(.system(size: 17, weight: .semibold, design: .rounded)).contentTransition(.numericText())
            }
        }
        .frame(width: 44, height: 44)
        .padding(2.5)
        .accessibilityElement()
        .accessibilityLabel(tr("\(done) of \(memo.tasks.count) tasks completed"))
    }
}

private struct ProgressLine: View {
    let memo: Memo
    var body: some View {
        let done = memo.tasks.count - memo.openTasks.count
        VStack(alignment: .leading, spacing: 5) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.1))
                    if done > 0 { Capsule().frame(width: max(5, g.size.width * Double(done) / Double(memo.tasks.count))).accent(memo.color) }
                }
            }
            .frame(height: 5)
            Text(tr("\(done) of \(memo.tasks.count)")).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct Message: View {
    let symbol: String
    let title: String
    var detail = ""
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 24, weight: .light)).padding(.bottom, 2).widgetAccentable()
            Text(title).font(.system(size: 13, weight: .semibold))
            if !detail.isEmpty { Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: Memo

struct FeaturedMemoView: View {
    let memo: Memo?
    let size: WidgetChoices.Size
    var canSwitch = false

    var body: some View {
        if let memo {
            Group {
                switch size {
                case .small: small(memo)
                case .medium: medium(memo)
                default: large(memo)
                }
            }
            .widgetURL(WidgetLink.open(memo))
        } else {
            Message(symbol: "square.and.pencil", title: tr("No memos"), detail: tr("Click to write your first one")).widgetURL(WidgetLink.new)
        }
    }

    /// Goes to the next memo without leaving the desktop.
    @ViewBuilder private var switcher: some View {
        if canSwitch {
            Button(intent: NextMemoIntent(size)) {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.secondary)
                    .frame(width: 22, height: 22).background(Color.primary.opacity(0.07), in: Circle()).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Next Memo"))
        }
    }

    private func text(_ memo: Memo) -> String {
        WidgetContent.rows(of: memo, limit: 12).shown.map(\.text).joined(separator: "\n")
    }

    @ViewBuilder private func small(_ memo: Memo) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if memo.tasks.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Text(memo.title).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                    Spacer(minLength: 0)
                    switcher
                }
                Text(text(memo)).font(.system(size: 12.5)).foregroundStyle(.secondary).padding(.top, 4)
                Spacer(minLength: 0)
            } else {
                HStack(alignment: .top) {
                    Ring(memo: memo)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 5) {
                        switcher
                        // If the title is the next task, do not repeat it.
                        if memo.title != memo.openTasks.first?.text {
                            Text(memo.title).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 6)
                if let next = memo.openTasks.first {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Tick(task: next, memo: memo, size: 17)
                        Text(next.text).font(.system(size: 15, weight: .semibold)).lineLimit(3).minimumScaleFactor(0.85)
                    }
                    .id(next.id)
                    .transition(.push(from: .bottom))
                } else {
                    Text(tr("All done")).font(.system(size: 15, weight: .semibold))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func medium(_ memo: Memo) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(memo.title).font(.system(size: 16, weight: .semibold)).lineLimit(3).minimumScaleFactor(0.85)
                if !memo.tasks.isEmpty {
                    if !memo.openTasks.isEmpty { Text(tr("\(memo.openTasks.count) to do")).font(.system(size: 12)).foregroundStyle(.secondary) }
                    Spacer(minLength: 0)
                    ProgressLine(memo: memo)
                }
            }
            .frame(width: 104, alignment: .leading)
            .padding(.trailing, 10)
            rows(memo, limit: 5)
            switcher
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func large(_ memo: Memo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(memo.title).font(.system(size: 18, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                switcher
            }
            if !memo.tasks.isEmpty { ProgressLine(memo: memo) }
            rows(memo, limit: memo.tasks.isEmpty ? 12 : 11)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func rows(_ memo: Memo, limit: Int) -> some View {
        let content = WidgetContent.rows(of: memo, limit: limit)
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(content.shown) { block in
                if block.kind == .todo { TaskRow(task: block, memo: memo) } else {
                    Text((block.kind == .bullet || block.kind == .number ? "•  " : "") + block.text)
                        .font(.system(size: 13, weight: block.kind == .heading || block.kind == .title ? .semibold : .regular))
                        .lineLimit(1).frame(height: 22)
                }
            }
            if content.shown.isEmpty && !memo.tasks.isEmpty { Message(symbol: "checkmark.circle", title: tr("All done")) }
            if content.hidden > 0 { Text(more(content.hidden)).font(.system(size: 11.5)).foregroundStyle(.secondary).frame(height: 22) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

// MARK: To do

struct OpenTasksView: View {
    let memos: [Memo]
    var scope = WidgetContent.Scope.all
    let size: WidgetChoices.Size

    private var busy: [Memo] { memos.filter { scope.includes($0) && !$0.openTasks.isEmpty }.sorted { $0.order < $1.order } }
    private var total: Int { busy.reduce(0) { $0 + $1.openTasks.count } }

    var body: some View {
        if busy.isEmpty {
            Message(symbol: "checkmark.circle", title: tr("All done"), detail: tr("Click to write a new memo")).widgetURL(WidgetLink.new)
        } else {
            Group { if size == .medium { medium } else { large } }.widgetURL(WidgetLink.library)
        }
    }

    /// With a color filter the heading takes that color, so two widgets side by side can be told apart.
    @ViewBuilder private func heading(_ text: Text) -> some View {
        if case .color(let color) = scope { text.accent(color, forText: true) } else { text.widgetAccentable() }
    }

    private var plus: some View {
        Link(destination: WidgetLink.new) {
            Image(systemName: "plus").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.primary).frame(width: 26, height: 26)
                .background(Color.primary.opacity(0.08), in: Circle()).contentShape(Circle())
        }
        .accessibilityLabel(tr("New Memo"))
    }

    private var medium: some View {
        let shown = WidgetContent.mixed(busy, limit: total > 5 ? 4 : 5)
        return HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 0) {
                heading(Text("\(total)").font(.system(size: 34, weight: .semibold, design: .rounded))).contentTransition(.numericText())
                Text(tr("to do")).font(.system(size: 13)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                plus
            }
            .frame(width: 60, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(shown, id: \.task.id) { TaskRow(task: $0.task, memo: $0.memo, showsMemo: busy.count > 1) }
                if total > shown.count { Text(more(total - shown.count)).font(.system(size: 11.5)).foregroundStyle(.secondary).frame(height: 22) }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var large: some View {
        let content = WidgetContent.groups(busy, lines: 12)
        let tasks = total == 1 ? tr("1 task") : tr("\(total) tasks")
        let places = busy.count == 1 ? tr("1 memo") : tr("\(busy.count) memos")
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    heading(Text(tr("To Do")).font(.system(size: 18, weight: .semibold)))
                    Text(tr("\(tasks) in \(places)")).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                plus
            }
            .padding(.bottom, 4)
            ForEach(content.groups) { group in
                Link(destination: WidgetLink.open(group.memo)) {
                    Text(group.memo.title).font(.system(size: 12, weight: .semibold)).lineLimit(1).accent(group.memo.color, forText: true)
                }
                .frame(height: 24, alignment: .bottomLeading)
                .padding(.bottom, 1)
                ForEach(group.shown) { TaskRow(task: $0, memo: group.memo) }
                if group.hidden > 0 {
                    Link(destination: WidgetLink.open(group.memo)) {
                        Text(more(group.hidden)).font(.system(size: 11.5)).foregroundStyle(Color.secondary).padding(.leading, 24).frame(height: 20)
                    }
                }
            }
            if content.hiddenMemos > 0 {
                Text(content.hiddenMemos == 1 ? tr("and one more memo") : tr("and \(content.hiddenMemos) more memos")).font(.system(size: 11.5)).foregroundStyle(.secondary).frame(height: 24, alignment: .bottomLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
