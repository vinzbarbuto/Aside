import AppKit
import FoglioCore
import SwiftUI

extension MemoColor {
    var paperColor: Color { Color(nsColor: paper) }
    var accentColor: Color { Color(nsColor: accent) }
}

/// System material behind the paper color.
struct Material: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

struct PaperBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    let color: MemoColor
    var body: some View {
        ZStack {
            if !opaque { Material() }
            color.paperColor.opacity(opaque ? 1 : 0.93)
        }
    }
}

/// Toolbar button: a discreet icon, with a background only on hover or when active.
struct ToolButtonStyle: ButtonStyle {
    var active = false
    var tint: Color = .accentColor
    var size = CGSize(width: 25, height: 24)
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, style: self) }

    private struct Label: View {
        let configuration: Configuration
        let style: ToolButtonStyle
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(style.active ? AnyShapeStyle(style.tint) : AnyShapeStyle(Color.primary.opacity(enabled ? 0.62 : 0.25)))
                .frame(width: style.size.width, height: style.size.height)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(style.active ? AnyShapeStyle(style.tint.opacity(0.16)) : AnyShapeStyle(Color.primary.opacity(hovering && enabled ? 0.07 : 0))))
                .scaleEffect(configuration.isPressed ? 0.9 : 1)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.12), value: hovering)
                .animation(.easeOut(duration: 0.15), value: style.active)
                .animation(.snappy(duration: 0.18), value: configuration.isPressed)
        }
    }
}

struct ToolMenu<Content: View, Icon: View>: View {
    let help: String
    @ViewBuilder var content: Content
    @ViewBuilder var icon: Icon
    @State private var hovering = false
    var body: some View {
        Menu { content } label: { icon }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Color.primary.opacity(0.62))
            .frame(height: 24)
            .padding(.horizontal, 5)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(hovering ? 0.07 : 0)))
            .fixedSize()
            .onHover { hovering = $0 }
            .help(help)
            .accessibilityLabel(help)
    }
}

struct ProgressRing: View {
    let value: Double
    let color: Color
    var size: CGFloat = 13
    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.13), lineWidth: 2)
            Circle().trim(from: 0, to: value).stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .animation(.smooth(duration: 0.4), value: value)
    }
}

struct ColorPalette: View {
    let selected: MemoColor?
    let pick: (MemoColor) -> Void
    var size: CGFloat = 16
    var body: some View {
        HStack(spacing: 7) {
            ForEach(MemoColor.allCases) { c in
                Button { pick(c) } label: {
                    Circle().fill(c.accentColor).frame(width: size, height: size)
                        .overlay(Circle().strokeBorder(.white.opacity(selected == c ? 0.95 : 0), lineWidth: 2).padding(2))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(c.name)
                .accessibilityLabel(c.name)
                .accessibilityAddTraits(selected == c ? .isSelected : [])
            }
        }
    }
}

/// Area that moves the window; double-click collapses it to a bar.
struct WindowDragArea: NSViewRepresentable {
    var onDoubleClick: () -> Void
    final class DragView: NSView {
        var onDoubleClick: (() -> Void)?
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { onDoubleClick?() } else { window?.performDrag(with: event) }
        }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
    }
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ v: DragView, context: Context) { v.onDoubleClick = onDoubleClick }
}

func relativeDate(_ date: Date) -> String {
    if Date().timeIntervalSince(date) < 60 { return tr("now") }
    let f = RelativeDateTimeFormatter()
    f.locale = Localization.locale   // the language in use, not the region
    f.unitsStyle = .abbreviated
    return f.localizedString(for: date, relativeTo: .now)
}

/// Tells the views that the language changed.
@MainActor
final class LanguageState: ObservableObject {
    static let shared = LanguageState()
    @Published fileprivate(set) var current = Language.english

    func change(to language: Language) {
        Localization.use(language)
        if current != language { current = language }
    }
}

private struct FollowsLanguage: ViewModifier {
    @ObservedObject private var state = LanguageState.shared
    func body(content: Content) -> some View { content.id(state.current) }
}

extension View {
    /// Rebuilds the view, and so its texts, when the language changes.
    func followsLanguage() -> some View { modifier(FollowsLanguage()) }
}
