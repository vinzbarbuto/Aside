import FoglioCore
import SwiftUI

private struct EditorRepresentable: NSViewRepresentable {
    let model: EditorModel
    func makeNSView(context: Context) -> NSScrollView { model.scrollView }
    func updateNSView(_ view: NSScrollView, context: Context) {}
}

struct MemoView: View {
    @ObservedObject var window: MemoWindowModel
    @ObservedObject var store: MemoStore
    let actions: MemoWindowController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var memo: Memo { store.memo(window.memoID) ?? Memo() }
    private var chrome: Bool { window.isKey || window.isHovering }

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(memo: memo, window: window, store: store, actions: actions, chrome: chrome)
                .followsLanguage()
                .frame(height: MemoWindowController.headerHeight)
            if !window.isCollapsed {
                ZStack(alignment: .bottom) {
                    EditorRepresentable(model: window.editor)
                        .id(window.memoID)
                        .transition(reduceMotion ? .opacity : .asymmetric(
                            insertion: .offset(x: 28 * window.direction).combined(with: .opacity),
                            removal: .offset(x: -28 * window.direction).combined(with: .opacity)))
                    RemovalToast(editor: window.editor).followsLanguage().padding(.bottom, 6).padding(.horizontal, 10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                FormatBar(editor: window.editor, memo: memo, window: window, actions: actions, chrome: chrome)
                    .followsLanguage()
                    .frame(height: 38)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PaperBackground(color: memo.color))
        .overlay(alignment: .top) {
            if let error = store.saveError { SaveErrorBanner(message: error).padding(.top, 36) }
        }
        .onHover { inside in withAnimation(.easeOut(duration: 0.18)) { window.isHovering = inside } }
        .tint(memo.color.accentColor)
    }
}

private struct SaveErrorBanner: View {
    let message: String
    var body: some View {
        Label(tr("Couldn't save, retrying…"), systemImage: "exclamationmark.triangle.fill")
            .font(.system(size: 11.5, weight: .medium))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
            .help(message)
    }
}

private struct HeaderBar: View {
    let memo: Memo
    @ObservedObject var window: MemoWindowModel
    let store: MemoStore
    let actions: MemoWindowController
    let chrome: Bool
    @State private var dotHover = false
    @State private var switcher = false

    var body: some View {
        ZStack {
            WindowDragArea { actions.toggleCollapse(nil) }
            HStack(spacing: 2) {
                closeDot
                Spacer(minLength: 4)
                title
                Spacer(minLength: 4)
                HStack(spacing: 1) {
                    Button { actions.toggleFloating(nil) } label: {
                        Image(systemName: memo.window.floating ? "pin.fill" : "pin")
                            .rotationEffect(.degrees(memo.window.floating ? 0 : 40))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(ToolButtonStyle(active: memo.window.floating, tint: memo.color.accentColor))
                    .help(memo.window.floating ? tr("Stop Keeping on Top") : tr("Keep on Top"))
                    .accessibilityLabel(tr("Always on top"))
                    .opacity(chrome || memo.window.floating ? 1 : 0)
                    more.opacity(chrome ? 1 : 0)
                }
            }
            .padding(.horizontal, 9)
        }
    }

    private var closeDot: some View {
        Button { actions.window?.performClose(nil) } label: {
            ZStack {
                Circle().fill(memo.color.accentColor)
                    .frame(width: dotHover ? 15 : 10, height: dotHover ? 15 : 10)
                Image(systemName: "xmark").font(.system(size: 7.5, weight: .bold)).foregroundStyle(.white)
                    .opacity(dotHover ? 1 : 0).scaleEffect(dotHover ? 1 : 0.4)
            }
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.snappy(duration: 0.18)) { dotHover = h } }
        .help(tr("Close (the memo stays in the library)"))
        .accessibilityLabel(tr("Close memo"))
    }

    private var title: some View {
        Button { switcher.toggle() } label: {
            HStack(spacing: 3) {
                Text(memo.title).lineLimit(1).truncationMode(.tail)
                Image(systemName: "chevron.down").font(.system(size: 7.5, weight: .bold)).opacity(0.7)
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7).padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(window.isCollapsed || window.isHovering || switcher ? 1 : 0)
        .help(tr("Switch to another memo"))
        .accessibilityLabel(tr("Switch memo, current: \(memo.title)"))
        .popover(isPresented: $switcher, arrowEdge: .bottom) {
            MemoSwitcher(store: store, current: memo.id) { id in
                switcher = false
                actions.switchTo(id)
            }
        }
    }

    private var more: some View {
        ToolMenu(help: tr("More actions")) {
            Menu(tr("Color")) {
                ForEach(MemoColor.allCases) { c in
                    Toggle(isOn: Binding(get: { memo.color == c }, set: { _ in actions.setColor(c) })) {
                        Image(nsImage: Self.swatch(c))
                        Text(c.name)
                    }
                }
            }
            Divider()
            Button(memo.hideCompleted ? tr("Show Completed Tasks") : tr("Hide Completed Tasks")) { actions.toggleHideCompleted(nil) }
            Button(tr("Remove Completed Tasks")) { actions.removeCompleted(nil) }.disabled(!memo.blocks.contains { $0.isDoneTask })
            Button(tr("Removed Tasks…")) { actions.showArchive(nil) }
            Divider()
            Toggle(tr("Show on All Spaces"), isOn: Binding(get: { memo.window.allSpaces }, set: { _ in actions.toggleAllSpaces(nil) }))
            Toggle(tr("Show in Widget"), isOn: Binding(get: { memo.inWidget }, set: { _ in actions.toggleInWidget(nil) }))
            Button(window.isCollapsed ? tr("Expand Memo") : tr("Collapse to Bar")) { actions.toggleCollapse(nil) }
            Divider()
            Button(tr("Copy as Markdown")) { actions.copyMarkdown(nil) }
            Button(tr("Duplicate")) { actions.duplicateMemo(nil) }
            Button(tr("Move to Trash"), role: .destructive) { actions.trashMemo(nil) }
        } icon: {
            Image(systemName: "ellipsis").frame(width: 15, height: 24).contentShape(Rectangle())
        }
    }

    static func swatch(_ c: MemoColor) -> NSImage {
        NSImage(size: NSSize(width: 13, height: 13), flipped: false) { r in
            c.accent.setFill()
            NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5)).fill()
            return true
        }
    }
}

private struct MemoSwitcher: View {
    @ObservedObject var store: MemoStore
    let current: UUID
    let pick: (UUID) -> Void
    var body: some View {
        ScrollView {
            VStack(spacing: 1) {
                ForEach(store.active) { m in
                    Button { pick(m.id) } label: {
                        HStack(spacing: 8) {
                            Circle().fill(m.color.accentColor).frame(width: 8, height: 8)
                            Text(m.title).lineLimit(1)
                            Spacer(minLength: 8)
                            if m.id == current { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary) }
                        }
                        .font(.system(size: 12.5))
                    }
                    .buttonStyle(RowButtonStyle())
                }
            }
            .padding(6)
        }
        .frame(width: 230)
        .frame(maxHeight: 300)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct RowButtonStyle: ButtonStyle {
    var selected = false
    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration, selected: selected) }
    private struct Row: View {
        let configuration: Configuration
        let selected: Bool
        @State private var hovering = false
        var body: some View {
            configuration.label
                .padding(.horizontal, 8).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.11 : selected ? 0.09 : hovering ? 0.055 : 0)))
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.1), value: hovering)
        }
    }
}

private struct RemovalToast: View {
    @ObservedObject var editor: EditorModel
    var body: some View {
        ZStack {
            if !editor.justRemoved.isEmpty {
                HStack(spacing: 10) {
                    Text(editor.justRemoved.count == 1 ? tr("1 task removed") : tr("\(editor.justRemoved.count) tasks removed")).foregroundStyle(.secondary)
                    Button(tr("Undo")) { editor.undoRemoval() }.buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(.tint)
                }
                .font(.system(size: 12))
                .lineLimit(1)
                .padding(.horizontal, 13).padding(.vertical, 7)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
                .shadow(color: .black.opacity(0.1), radius: 8, y: 3)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.3), value: editor.justRemoved)
    }
}

private struct FormatBar: View {
    @ObservedObject var editor: EditorModel
    let memo: Memo
    @ObservedObject var window: MemoWindowModel
    let actions: MemoWindowController
    let chrome: Bool

    private var text: MemoTextView { editor.textView }
    private var tint: Color { memo.color.accentColor }

    var body: some View {
        HStack(spacing: 4) {
            // The toolbar adapts to the width: what does not fit stays in the "Aa" menu.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 1) { styleMenu; separator; inline; highlightMenu; separator; lists }
                HStack(spacing: 1) { styleMenu; inline; separator; lists }
                HStack(spacing: 1) { styleMenu; lists }
            }
            .opacity(chrome ? 1 : 0)
            .allowsHitTesting(chrome)
            Spacer(minLength: 0)
            taskMenu
        }
        .padding(.horizontal, 10)
        .popover(isPresented: $window.showsArchive, arrowEdge: .bottom) { ArchiveView(editor: editor, memo: memo) }
    }

    private var separator: some View { Rectangle().fill(Color.primary.opacity(0.1)).frame(width: 1, height: 14).padding(.horizontal, 4) }

    private func tool(_ icon: String, _ help: String, active: Bool, _ action: @escaping () -> Void) -> some View {
        Button { action(); editor.focus() } label: { Image(systemName: icon) }
            .buttonStyle(ToolButtonStyle(active: active, tint: tint))
            .help(help)
            .accessibilityLabel(help)
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var inline: some View {
        HStack(spacing: 1) {
            tool("bold", tr("Bold  ⌘B"), active: editor.format.style.bold) { text.toggleStyle(\.bold) }
            tool("italic", tr("Italic  ⌘I"), active: editor.format.style.italic) { text.toggleStyle(\.italic) }
            tool("underline", tr("Underline  ⌘U"), active: editor.format.style.underline) { text.toggleStyle(\.underline) }
        }
    }

    private var lists: some View {
        HStack(spacing: 1) {
            tool("checklist", tr("Checklist  ⇧⌘L"), active: editor.format.kind == .todo) { text.setKind(.todo) }
            tool("list.bullet", tr("Bulleted List"), active: editor.format.kind == .bullet) { text.setKind(.bullet) }
            tool("list.number", tr("Numbered List"), active: editor.format.kind == .number) { text.setKind(.number) }
        }
    }

    private var highlightMenu: some View {
        ToolMenu(help: tr("Highlight")) { highlightItems } icon: {
            Image(systemName: "highlighter")
                .foregroundStyle(editor.format.style.highlight == nil ? AnyShapeStyle(Color.primary.opacity(0.62)) : AnyShapeStyle(tint))
                .frame(width: 15, height: 24).contentShape(Rectangle())
        }
    }

    @ViewBuilder private var highlightItems: some View {
        ForEach(Highlight.allCases, id: \.self) { h in
            Toggle(h.name, isOn: Binding(get: { editor.format.style.highlight == h }, set: { _ in text.setHighlight(h); editor.focus() }))
        }
        Divider()
        Button(tr("No Highlight")) { text.updateStyle { $0.highlight = nil }; editor.focus() }
    }

    private var styleMenu: some View {
        ToolMenu(help: tr("Text style")) {
            Section(tr("Paragraph")) {
                kindItem(tr("Title"), .title)
                kindItem(tr("Heading"), .heading)
                kindItem(tr("Text"), .body)
            }
            Section(tr("Size")) {
                sizeItem(tr("Small"), .small); sizeItem(tr("Normal"), .normal); sizeItem(tr("Large"), .large); sizeItem(tr("Extra Large"), .huge)
            }
            Section(tr("Style")) {
                styleItem(tr("Bold"), \.bold); styleItem(tr("Italic"), \.italic)
                styleItem(tr("Underline"), \.underline); styleItem(tr("Strikethrough"), \.strike)
                Menu(tr("Highlight")) { highlightItems }
            }
        } icon: {
            Text("Aa").font(.system(size: 13, weight: .medium)).frame(height: 24).contentShape(Rectangle())
        }
    }

    private func kindItem(_ name: String, _ kind: BlockKind) -> some View {
        Toggle(name, isOn: Binding(get: { editor.format.kind == kind }, set: { _ in
            if editor.format.kind != kind { text.setKind(kind) }
            editor.focus()
        }))
    }

    private func sizeItem(_ name: String, _ size: TextSize) -> some View {
        Toggle(name, isOn: Binding(get: { editor.format.style.size == size }, set: { _ in text.updateStyle { $0.size = size }; editor.focus() }))
    }

    private func styleItem(_ name: String, _ key: WritableKeyPath<InlineStyle, Bool>) -> some View {
        Toggle(name, isOn: Binding(get: { editor.format.style[keyPath: key] }, set: { _ in text.toggleStyle(key); editor.focus() }))
    }

    @ViewBuilder private var taskMenu: some View {
        let total = memo.tasks.count, done = total - memo.openTasks.count
        if total > 0 || !memo.recoverable.isEmpty {
            ToolMenu(help: tr("Completed tasks: \(done) of \(total)")) {
                Button(memo.hideCompleted ? tr("Show Completed") : tr("Hide Completed")) { actions.toggleHideCompleted(nil) }
                Button(tr("Remove Completed")) { actions.removeCompleted(nil) }.disabled(done == 0)
                Divider()
                Button(tr("Removed Tasks (\(memo.recoverable.count))…")) { actions.showArchive(nil) }.disabled(memo.recoverable.isEmpty)
            } icon: {
                HStack(spacing: 5) {
                    if memo.hideCompleted && done > 0 { Image(systemName: "eye.slash").font(.system(size: 10)) }
                    ProgressRing(value: total == 0 ? 0 : Double(done) / Double(total), color: tint)
                    Text("\(done)/\(total)").font(.system(size: 11, weight: .medium).monospacedDigit()).contentTransition(.numericText(value: Double(done)))
                }
                .frame(height: 24)
                .contentShape(Rectangle())
                .animation(.smooth(duration: 0.3), value: done)
            }
        }
    }
}

private struct ArchiveView: View {
    let editor: EditorModel
    let memo: Memo
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("Removed tasks")).font(.system(size: 13, weight: .semibold))
                Spacer()
                if !memo.recoverable.isEmpty {
                    Button(tr("Restore all")) { editor.restore(memo.recoverable, keepDone: false) }.buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(.tint)
                }
            }
            if memo.recoverable.isEmpty {
                Text(tr("Completed tasks you remove from the memo appear here.")).font(.system(size: 12)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(memo.recoverable) { task in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(task.block.text.isEmpty ? tr("No text") : task.block.text).font(.system(size: 12.5)).lineLimit(2)
                                    Text(relativeDate(task.removedAt)).font(.system(size: 10.5)).foregroundStyle(.tertiary)
                                }
                                Spacer(minLength: 4)
                                Button { editor.restore([task], keepDone: false) } label: { Image(systemName: "arrow.uturn.backward") }
                                    .buttonStyle(ToolButtonStyle(tint: memo.color.accentColor)).help(tr("Put back among tasks to do"))
                                    .accessibilityLabel(tr("Restore \(task.block.text)"))
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
                .frame(maxHeight: 240)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(width: 270)
        .tint(memo.color.accentColor)
        .animation(.snappy(duration: 0.25), value: memo.recoverable)
    }
}
