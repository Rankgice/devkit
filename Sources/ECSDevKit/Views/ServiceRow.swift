import SwiftUI

struct ServiceRow: View {
    let service: ServiceConfig
    let isSelected: Bool
    let processState: ServiceProcessState?
    let onToggle: () -> Void
    let onStop: () -> Void
    let onRestart: () -> Void
    let onShowLog: () -> Void
    let canOpenLogFile: Bool
    let onOpenLogFile: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            // Checkbox
            Toggle("", isOn: Binding(
                get: { isSelected },
                set: { _ in onToggle() }
            ))
            .toggleStyle(.checkbox)
            .disabled(service.isGateway) // portal always on
            .labelsHidden()

            // Status indicator
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)

            // Name
            VStack(alignment: .leading, spacing: 1) {
                Text(service.displayName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)

                if let localDebugNote = service.localDebugNote {
                    Text(localDebugNote)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }

                if let state = processState, state.status == .running {
                    HStack(spacing: 4) {
                        if service.kind == .backend {
                            if let httpPort = state.httpPort {
                                Text("HTTP:\(httpPort)")
                            }
                            if let dlvPort = state.dlvPort {
                                Text("dlv:\(dlvPort)")
                            }
                        } else {
                            if let devPort = state.devPort {
                                Text("http://localhost:\(devPort)")
                            }
                        }
                    }
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if let state = processState {
                Button(action: onShowLog) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help("View logs")

                if canOpenLogFile {
                    Button(action: onOpenLogFile) {
                        Image(systemName: "folder")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.borderless)
                    .help("Open log file")
                }

                if state.status == .running || state.status == .starting {
                    Button(action: onRestart) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.borderless)
                    .help("Restart")

                    Button(action: onStop) {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.borderless)
                    .help("Stop")
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var statusColor: Color {
        guard let state = processState else { return .gray.opacity(0.3) }
        switch state.status {
        case .running: return .green
        case .starting: return .orange
        case .stopping: return .orange
        case .error: return .red
        case .stopped: return .gray.opacity(0.5)
        case .idle: return .gray.opacity(0.3)
        }
    }
}
