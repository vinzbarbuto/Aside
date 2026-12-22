import FoglioCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    var body: some View {
        Form {
            Section("Nuovi memo") {
                LabeledContent("Colore") {
                    HStack(spacing: 10) {
                        Button("Automatico") { preferences.newColor = nil }
                            .buttonStyle(.plain).font(.callout.weight(preferences.newColor == nil ? .semibold : .regular))
                            .foregroundStyle(preferences.newColor == nil ? .primary : .secondary)
                        ColorPalette(selected: preferences.newColor, pick: { preferences.newColor = $0 })
                    }
                }
                Toggle("Tieni in primo piano", isOn: $preferences.floatNew)
            }
            Section("Aspetto") {
                Picker("Tema", selection: $preferences.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Dimensione base") {
                    HStack {
                        Slider(value: $preferences.baseSize, in: Preferences.baseSizes, step: 1).frame(width: 150)
                        Text("\(Int(preferences.baseSize)) pt").monospacedDigit().foregroundStyle(.secondary).frame(width: 38, alignment: .trailing)
                    }
                }
            }
            Section("Accesso rapido") {
                Toggle(isOn: $preferences.hotKeys) {
                    Text("Scorciatoie globali")
                    Text("⌃⌥N crea un memo, ⌃⌥M apre l'elenco, da qualsiasi app")
                }
                Toggle(isOn: $preferences.showInDock) {
                    Text("Mostra nel Dock")
                    Text("Se disattivato, Foglio resta solo nella barra dei menu")
                }
                Toggle(isOn: Binding(get: { preferences.opensAtLogin }, set: { preferences.opensAtLogin = $0 })) {
                    Text("Apri al login")
                    if let error = preferences.loginError { Text(error).foregroundStyle(.red) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize()
    }
}
