import SwiftUI
import AppKit

struct MainView: View {
    @Environment(AppState.self) private var appState
    @State private var processManager: ProcessManager?
    @State private var logSheetService: ServiceProcessState?
    @State private var showSettings = false

    var body: some View {
        @Bindable var state = appState

        VStack(spacing: 0) {
            if appState.needsSetup {
                setupPrompt
            } else {
                mainContent
            }
        }
        .frame(width: 340, height: appState.needsSetup ? 200 : 520)
        .onAppear {
            if processManager == nil {
                processManager = ProcessManager(appState: appState)
            }
        }
        .sheet(item: $logSheetService) { state in
            LogSheet(
                serviceName: state.serviceID,
                lines: state.logLines,
                logFileURL: state.logFileURL,
                onOpenLogFile: openLogFile
            )
        }
        .sheet(isPresented: $showSettings) {
            SettingsView().environment(appState)
        }
    }

    // MARK: - Setup prompt (first launch)

    private var setupPrompt: some View {
        VStack(spacing: 12) {
            Image(systemName: "wrench.and.screwdriver")
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text("Configure Project Paths")
                .font(.system(size: 13, weight: .semibold))
            Text("Set the paths to your backend and frontend repositories.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Open Settings") { showSettings = true }
                .buttonStyle(.borderedProminent)
        }
        .padding(20)
    }

    // MARK: - Main content

    private var mainContent: some View {
        @Bindable var state = appState

        return VStack(spacing: 0) {
            // Header
            HStack {
                Text("ECS DevKit")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                PresetPicker()

                Button { showSettings = true } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help("Settings")
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 6)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Run mode picker
                    HStack(spacing: 8) {
                        Text("Mode")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Picker("", selection: $state.runMode) {
                            ForEach(RunMode.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .fixedSize()
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)

                    // Backend section
                    sectionHeader("Backend Services")

                    ForEach(ServiceConfig.backendServices) { svc in
                        ServiceRow(
                            service: svc,
                            isSelected: appState.selectedServiceIDs.contains(svc.id),
                            processState: appState.processState(for: svc.id),
                            onToggle: { appState.toggleService(svc.id) },
                            onStop: { processManager?.stopService(svc.id) },
                            onRestart: { Task { await processManager?.restartService(svc.id) } },
                            onShowLog: { logSheetService = appState.processState(for: svc.id) },
                            canOpenLogFile: appState.logFileURL(for: svc.id) != nil,
                            onOpenLogFile: { openLogFile(for: svc.id) }
                        )
                        .padding(.horizontal, 12)
                    }

                    // Frontend section
                    sectionHeader("Frontend")

                    ForEach(ServiceConfig.frontendServices) { svc in
                        let isConfigured = svc.id == "aurora" ? appState.isAuroraConfigured : appState.isBoreasConfigured
                        ServiceRow(
                            service: svc,
                            isSelected: appState.selectedServiceIDs.contains(svc.id),
                            processState: appState.processState(for: svc.id),
                            onToggle: { appState.toggleService(svc.id) },
                            onStop: { processManager?.stopService(svc.id) },
                            onRestart: { Task { await processManager?.restartService(svc.id) } },
                            onShowLog: { logSheetService = appState.processState(for: svc.id) },
                            canOpenLogFile: appState.logFileURL(for: svc.id) != nil,
                            onOpenLogFile: { openLogFile(for: svc.id) }
                        )
                        .padding(.horizontal, 12)
                        .opacity(isConfigured ? 1 : 0.4)
                        .allowsHitTesting(isConfigured)
                    }
                }
                .padding(.bottom, 8)
            }

            Divider()

            // Error banner
            if let error = appState.lastError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                    Text(error)
                        .font(.system(size: 10))
                        .foregroundStyle(.red)
                        .lineLimit(3)
                    Spacer()
                    Button { appState.lastError = nil } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(.red.opacity(0.08))

                Divider()
            }

            // Footer
            HStack(spacing: 8) {
                if appState.hasRunningProcesses {
                    Button {
                        Task { await processManager?.stopAll() }
                    } label: {
                        Label("Stop All", systemImage: "stop.fill")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(appState.isStopping)
                } else {
                    Button {
                        Task { await processManager?.launchAll() }
                    } label: {
                        Label("Start", systemImage: "play.fill")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .disabled(appState.isLaunching || appState.selectedServiceIDs.isEmpty)
                }

                Spacer()

                Text("\(appState.selectedServiceIDs.count) selected")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                if appState.runningCount > 0 {
                    Text("·")
                        .foregroundStyle(.secondary)
                    HStack(spacing: 3) {
                        Circle().fill(.green).frame(width: 6, height: 6)
                        Text("\(appState.runningCount) running")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Quit ECS DevKit")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 4)
    }

    private func openLogFile(for serviceID: String) {
        guard let logFileURL = appState.logFileURL(for: serviceID) else { return }
        openLogFile(logFileURL)
    }

    private func openLogFile(_ logFileURL: URL) {
        if !NSWorkspace.shared.open(logFileURL) {
            NSWorkspace.shared.activateFileViewerSelecting([logFileURL])
        }
    }
}
