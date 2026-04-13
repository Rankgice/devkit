import SwiftUI

struct PresetPicker: View {
    @Environment(AppState.self) private var appState
    @State private var showSaveAlert = false
    @State private var newPresetName = ""

    var body: some View {
        HStack(spacing: 6) {
            Menu {
                Section("Built-in") {
                    ForEach(Preset.defaultPresets) { preset in
                        Button(preset.name) {
                            appState.applyPreset(preset)
                        }
                    }
                }
                if !appState.customPresets.isEmpty {
                    Section("Custom") {
                        ForEach(appState.customPresets) { preset in
                            Button {
                                appState.applyPreset(preset)
                            } label: {
                                HStack {
                                    Text(preset.name)
                                    Spacer()
                                }
                            }
                        }
                    }
                    Section {
                        Menu("Delete...") {
                            ForEach(appState.customPresets) { preset in
                                Button(role: .destructive) {
                                    deletePreset(preset.name)
                                } label: {
                                    Text(preset.name)
                                }
                            }
                        }
                    }
                }
            } label: {
                Label("Presets", systemImage: "bookmark")
                    .font(.system(size: 11))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Button {
                showSaveAlert = true
            } label: {
                Image(systemName: "bookmark.fill")
                    .font(.system(size: 11))
            }
            .buttonStyle(.borderless)
            .help("Save current selection as preset")
            .alert("Save Preset", isPresented: $showSaveAlert) {
                TextField("Name", text: $newPresetName)
                Button("Save") { savePreset() }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Enter a name for this service combination.")
            }
        }
    }

    private func savePreset() {
        guard !newPresetName.isEmpty else { return }
        let preset = Preset(
            name: newPresetName,
            serviceIDs: Array(appState.selectedServiceIDs)
        )
        let store = PresetStore()
        store.add(preset)
        appState.customPresets = store.load()
        newPresetName = ""
    }

    private func deletePreset(_ name: String) {
        let store = PresetStore()
        store.remove(name)
        appState.customPresets = store.load()
    }
}
