import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var state = appState

        VStack(alignment: .leading, spacing: 12) {
            Text("Project Paths")
                .font(.system(size: 13, weight: .semibold))

            pathRow(
                label: "Backend (Polaris)",
                path: $state.polarisRoot,
                hint: "Select the polaris monorepo root (contains go.work)",
                isValid: !appState.needsSetup
            )

            pathRow(
                label: "Aurora (User Frontend)",
                path: $state.auroraRoot,
                hint: "Select aurora project root (contains package.json)",
                isValid: appState.isAuroraConfigured
            )

            pathRow(
                label: "Boreas (Admin Frontend)",
                path: $state.boreasRoot,
                hint: "Select boreas project root (contains package.json)",
                isValid: appState.isBoreasConfigured
            )

            Divider()

            HStack {
                Spacer()
                if !appState.needsSetup {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.return)
                }
            }
        }
        .padding(16)
        .frame(width: 420)
    }

    private func pathRow(label: String, path: Binding<String>, hint: String, isValid: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle()
                    .fill(path.wrappedValue.isEmpty ? .gray.opacity(0.3) : (isValid ? .green : .red))
                    .frame(width: 8, height: 8)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
            }

            HStack(spacing: 6) {
                TextField("Not configured", text: path)
                    .font(.system(size: 11, design: .monospaced))
                    .textFieldStyle(.roundedBorder)

                Button("Browse...") {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = false
                    panel.canChooseDirectories = true
                    panel.allowsMultipleSelection = false
                    panel.message = hint
                    if panel.runModal() == .OK, let url = panel.url {
                        path.wrappedValue = url.path
                    }
                }
                .font(.system(size: 11))
            }
        }
    }
}
