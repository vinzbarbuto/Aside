import FoglioCore
import SwiftUI

/// Chooses what the widgets on the desktop show, one size at a time.
struct WidgetSettings: View {
    @ObservedObject var store: MemoStore

    private var memos: [Memo] { store.active.filter { !$0.isEmpty } }

    var body: some View {
        Section {
            ForEach(WidgetChoices.Size.allCases, id: \.self) { size in
                Picker(tr("Memo, \(name(size))"), selection: memo(size)) {
                    Text(tr("Automatic")).tag(UUID?.none)
                    Divider()
                    ForEach(memos) { Text($0.title).tag(UUID?.some($0.id)) }
                }
            }
            // Not a second ForEach: with the same ids, the form would repeat the rows above.
            LabeledContent(tr("To Do, \(name(.medium))")) { scopeMenu(.medium) }
            LabeledContent(tr("To Do, \(name(.large))")) { scopeMenu(.large) }
        } header: { Text(tr("Widgets")) } footer: {
            Text(tr("Automatic shows the memo marked “Show in Widget”, or the last modified. The arrow in the widget moves on to the next memo."))
                .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func name(_ size: WidgetChoices.Size) -> String {
        switch size {
        case .small: tr("small")
        case .medium: tr("medium")
        case .large: tr("large")
        }
    }

    /// A memo that was deleted counts as no choice, as it does in the widget.
    private func memo(_ size: WidgetChoices.Size) -> Binding<UUID?> {
        Binding(get: { memos.first { $0.id == store.widgetChoices[memo: size] }?.id }, set: { store.widgetChoices[memo: size] = $0 })
    }

    private func chosen(_ size: WidgetChoices.Size) -> Set<UUID> {
        guard case .memos(let ids) = store.widgetChoices[tasks: size] else { return [] }
        return ids.intersection(memos.map(\.id))
    }

    private func scopeMenu(_ size: WidgetChoices.Size) -> some View {
        let scope = store.widgetChoices[tasks: size]
        return Menu(label(size)) {
            Toggle(tr("All memos"), isOn: Binding(get: { scope == .all }, set: { _ in store.widgetChoices[tasks: size] = .all }))
            Section(tr("One color")) {
                ForEach(MemoColor.allCases) { color in
                    Toggle(color.name, isOn: Binding(get: { scope == .color(color) }, set: { store.widgetChoices[tasks: size] = $0 ? .color(color) : .all }))
                }
            }
            Section(tr("Chosen memos")) {
                ForEach(memos) { memo in
                    Toggle(memo.title, isOn: Binding(get: { chosen(size).contains(memo.id) }, set: { on in
                        var ids = chosen(size)
                        if on { ids.insert(memo.id) } else { ids.remove(memo.id) }
                        store.widgetChoices[tasks: size] = ids.isEmpty ? .all : .memos(ids)
                    }))
                }
            }
        }
        .fixedSize()
    }

    private func label(_ size: WidgetChoices.Size) -> String {
        if case .color(let color) = store.widgetChoices[tasks: size] { return color.name }
        let ids = chosen(size)
        if ids.count == 1, let memo = memos.first(where: { ids.contains($0.id) }) { return String(memo.title.prefix(30)) }
        return ids.isEmpty ? tr("All memos") : tr("\(ids.count) memos")
    }
}
