import FoglioCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    let store: MemoStore
    var body: some View {
        Form {
            Section(tr("New memos")) {
                LabeledContent(tr("Color")) {
                    HStack(spacing: 10) {
                        Button(tr("Automatic")) { preferences.newColor = nil }
                            .buttonStyle(.plain).font(.callout.weight(preferences.newColor == nil ? .semibold : .regular))
                            .foregroundStyle(preferences.newColor == nil ? .primary : .secondary)
                        ColorPalette(selected: preferences.newColor, pick: { preferences.newColor = $0 })
                    }
                }
                Toggle(tr("Keep on Top"), isOn: $preferences.floatNew)
            }
            Section(tr("Appearance")) {
                Picker(tr("Language"), selection: $preferences.language) {
                    ForEach(Language.allCases, id: \.self) { Text($0.name).tag(Language?.some($0)) }
                    Text(tr("System")).tag(Language?.none)
                }
                .pickerStyle(.segmented)
                Picker(tr("Theme"), selection: $preferences.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent(tr("Base size")) {
                    HStack {
                        Slider(value: $preferences.baseSize, in: Preferences.baseSizes, step: 1).frame(width: 150)
                        Text("\(Int(preferences.baseSize)) pt").monospacedDigit().foregroundStyle(.secondary).frame(width: 38, alignment: .trailing)
                    }
                }
            }
            WidgetSettings(store: store)
            Section(tr("Quick access")) {
                Toggle(isOn: $preferences.hotKeys) {
                    Text(tr("Global shortcuts"))
                    Text(tr("⌃⌥N creates a memo, ⌃⌥M opens the list, from any app"))
                }
                Toggle(isOn: $preferences.showInDock) {
                    Text(tr("Show in Dock"))
                    Text(tr("When off, Foglio stays only in the menu bar"))
                }
                Toggle(isOn: Binding(get: { preferences.opensAtLogin }, set: { preferences.opensAtLogin = $0 })) {
                    Text(tr("Open at login"))
                    if let error = preferences.loginError { Text(error).foregroundStyle(.red) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize()
        .followsLanguage()
    }
}
