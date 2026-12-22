import FoglioCore
import SwiftUI
import UniformTypeIdentifiers

/// Elenco dei memo. La stessa vista serve la finestra Libreria e il menu nella barra dei menu.
struct LibraryView: View {
    @ObservedObject var store: MemoStore
    let compact: Bool
    let open: (UUID) -> Void
    let create: () -> Void
    var showLibrary: (() -> Void)?
    var showSettings: (() -> Void)?

    @State private var query = ""
    @State private var color: MemoColor?
    @State private var trash = false
    @State private var highlighted = 0
    @State private var dragged: UUID?
    @State private var confirmEmpty = false
    @State private var confirmDelete: Memo?
    @FocusState private var searching: Bool

    private var results: [Memo] {
        (trash ? store.trashed : store.active).filter { (color == nil || $0.color == color) && $0.matches(query) }
    }
    private var usedColors: [MemoColor] { MemoColor.allCases.filter { c in store.active.contains { $0.color == c } } }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !trash, usedColors.count > 1 { filters }
            list
            footer
        }
        .onAppear { searching = true; highlighted = 0 }
        .onChange(of: query) { highlighted = 0 }
        .onChange(of: trash) { highlighted = 0; color = nil }
        .confirmationDialog("Eliminare definitivamente \(store.trashed.count) memo?", isPresented: $confirmEmpty) {
            Button("Svuota cestino", role: .destructive) { withAnimation { store.emptyTrash() } }
        } message: { Text("L'operazione non può essere annullata.") }
        .confirmationDialog("Eliminare definitivamente «\(confirmDelete?.title ?? "")»?", isPresented: Binding(
            get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), presenting: confirmDelete) { memo in
            Button("Elimina", role: .destructive) { withAnimation { store.deleteForever(memo.id) } }
        } message: { _ in Text("L'operazione non può essere annullata.") }
    }

    private var header: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(.tertiary)
                TextField(trash ? "Cerca nel cestino" : "Cerca nei memo", text: $query)
                    .textFieldStyle(.plain).font(.system(size: 13)).focused($searching)
                    .onSubmit { if results.indices.contains(highlighted), !trash { open(results[highlighted].id) } }
                    .onKeyPress(.downArrow) { highlighted = min(highlighted + 1, max(results.count - 1, 0)); return .handled }
                    .onKeyPress(.upArrow) { highlighted = max(highlighted - 1, 0); return .handled }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                        .buttonStyle(.plain).accessibilityLabel("Cancella ricerca")
                }
            }
            .padding(.horizontal, 9).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.055)))
            Button(action: create) { Image(systemName: "square.and.pencil").font(.system(size: 14, weight: .medium)) }
                .buttonStyle(ToolButtonStyle(size: CGSize(width: 30, height: 30))).help("Nuovo memo  ⌘N").accessibilityLabel("Nuovo memo")
        }
        .padding(.horizontal, 12).padding(.top, compact ? 12 : 4).padding(.bottom, 8)
    }

    private var filters: some View {
        HStack(spacing: 8) {
            ForEach(usedColors) { c in
                Button { withAnimation(.snappy(duration: 0.25)) { color = color == c ? nil : c } } label: {
                    Circle().fill(c.accentColor).frame(width: 11, height: 11)
                        .padding(3).overlay(Circle().strokeBorder(c.accentColor, lineWidth: 1.5).opacity(color == c ? 1 : 0))
                        .opacity(color == nil || color == c ? 1 : 0.35).contentShape(Circle())
                }
                .buttonStyle(.plain).help("Solo \(c.name)").accessibilityLabel("Filtra: \(c.name)")
                .accessibilityAddTraits(color == c ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 15).padding(.bottom, 6)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { i, memo in row(memo, selected: i == highlighted && !query.isEmpty) }
                }
                .padding(.horizontal, 8).padding(.bottom, 8)
                .animation(.snappy(duration: 0.28), value: results.map(\.id))
            }
            .overlay { if results.isEmpty { empty } }
            .onChange(of: highlighted) { if results.indices.contains(highlighted) { proxy.scrollTo(results[highlighted].id) } }
        }
        .frame(maxHeight: .infinity)
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: trash ? "trash" : query.isEmpty ? "note.text" : "magnifyingglass").font(.system(size: 26, weight: .light)).foregroundStyle(.tertiary)
            Text(!query.isEmpty ? "Nessun risultato" : trash ? "Il cestino è vuoto" : "Nessun memo").font(.system(size: 13)).foregroundStyle(.secondary)
            if query.isEmpty, !trash { Button("Crea il primo memo", action: create).controlSize(.regular) }
        }
    }

    @ViewBuilder private func row(_ memo: Memo, selected: Bool) -> some View {
        let base = Button { if !trash { open(memo.id) } } label: { MemoRow(memo: memo, inTrash: trash) { store.untrash(memo.id) } }
            .buttonStyle(RowButtonStyle(selected: selected))
            .contextMenu { menu(memo) }
            .opacity(dragged == memo.id ? 0.4 : 1)
        // Si riordina solo l'elenco completo: con un filtro la posizione sarebbe ambigua.
        if trash || !query.isEmpty || color != nil { base } else {
            base.onDrag { dragged = memo.id; return NSItemProvider(object: memo.id.uuidString as NSString) }
                .onDrop(of: [.text], delegate: ReorderDrop(target: memo.id, dragged: $dragged, store: store))
        }
    }

    @ViewBuilder private func menu(_ memo: Memo) -> some View {
        if trash {
            Button("Ripristina") { store.untrash(memo.id) }
            Button("Elimina definitivamente…", role: .destructive) { confirmDelete = memo }
        } else {
            Button("Apri") { open(memo.id) }
            Button("Duplica") { store.duplicate(memo.id) }
            Divider()
            Button("Sposta nel cestino", role: .destructive) { NSApp.sendAction(#selector(AppDelegate.trashFromLibrary(_:)), to: nil, from: memo.id as NSUUID) }
        }
    }

    private var footer: some View {
        HStack(spacing: 4) {
            Button { withAnimation(.snappy(duration: 0.25)) { trash.toggle() } } label: {
                Label(trash ? "Torna ai memo" : "Cestino", systemImage: trash ? "chevron.left" : "trash").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            Spacer()
            if trash, !store.trashed.isEmpty {
                Button("Svuota…") { confirmEmpty = true }.buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(.secondary)
            } else if !trash {
                if let showLibrary {
                    Button(action: showLibrary) { Image(systemName: "macwindow") }.buttonStyle(ToolButtonStyle()).help("Apri la libreria").accessibilityLabel("Apri la libreria")
                }
                if let showSettings {
                    Button(action: showSettings) { Image(systemName: "gearshape") }.buttonStyle(ToolButtonStyle()).help("Impostazioni").accessibilityLabel("Impostazioni")
                }
                if showLibrary == nil {
                    Text(store.active.count == 1 ? "1 memo" : "\(store.active.count) memo").font(.system(size: 11.5)).foregroundStyle(.tertiary)
                }
            }
        }
        .frame(height: 24)
        .padding(.horizontal, 15).padding(.vertical, 7)
        .overlay(alignment: .top) { Divider().opacity(0.6) }
    }
}

private struct MemoRow: View {
    let memo: Memo
    let inTrash: Bool
    let restore: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(memo.color.accentColor).frame(width: 3.5).padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(memo.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if memo.window.floating { Image(systemName: "pin.fill").font(.system(size: 8.5)).foregroundStyle(.tertiary) }
                    Spacer(minLength: 4)
                    Text(relativeDate(memo.deletedAt ?? memo.modifiedAt)).font(.system(size: 10.5)).foregroundStyle(.tertiary)
                }
                HStack(spacing: 6) {
                    Text(memo.preview.isEmpty ? "Nessun altro testo" : memo.preview).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 4)
                    if inTrash {
                        Button(action: restore) { Text("Ripristina").font(.system(size: 11, weight: .medium)).foregroundStyle(.tint) }.buttonStyle(.plain)
                    } else if !memo.tasks.isEmpty {
                        let done = memo.tasks.count - memo.openTasks.count
                        ProgressRing(value: Double(done) / Double(memo.tasks.count), color: memo.color.accentColor, size: 9)
                        Text("\(done)/\(memo.tasks.count)").font(.system(size: 10.5).monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

private struct ReorderDrop: DropDelegate {
    let target: UUID
    @Binding var dragged: UUID?
    let store: MemoStore
    func dropEntered(info: DropInfo) {
        guard let dragged, dragged != target else { return }
        withAnimation(.snappy(duration: 0.25)) { store.move(dragged, onto: target) }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { dragged = nil; return true }
}
