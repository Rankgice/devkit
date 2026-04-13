import SwiftUI

struct LogSheet: View {
    let serviceName: String
    let lines: [String]
    let logFileURL: URL?
    let onOpenLogFile: (URL) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("\(serviceName) — Logs")
                    .font(.headline)
                Spacer()
                if let logFileURL {
                    Button("Open File") {
                        onOpenLogFile(logFileURL)
                    }
                }
                Button("Close") { dismiss() }
                    .keyboardShortcut(.escape)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            // Log content
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                                .id(idx)
                        }
                    }
                    .padding(8)
                }
                .background(.black.opacity(0.05))
                .onChange(of: lines.count) { _, _ in
                    if let last = lines.indices.last {
                        proxy.scrollTo(last, anchor: .bottom)
                    }
                }
            }
        }
        .frame(width: 600, height: 400)
    }
}
