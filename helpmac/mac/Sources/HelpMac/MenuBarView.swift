import SwiftUI
import AppKit

struct MenuBarView: View {
    @EnvironmentObject private var monitor: SystemMonitor
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("helpMac").font(.headline)
                Spacer()
                Circle()
                    .fill(
                        monitor.recommendations.contains { $0.severity == .high }
                            ? Color.red
                            : Color.green
                    )
                    .frame(width: 8, height: 8)
            }

            statRow("Память", "\(monitor.memory.usedPercent)% · swap \(formatMB(monitor.memory.swapUsedMB))")
            statRow("Нагрузка", String(format: "%.2f / %d ядер", monitor.load.one, monitor.load.cores))
            statRow("Диск", String(format: "%.1f ГБ свободно", monitor.disk.freeGB))
            statRow(
                "Батарея",
                "\(monitor.battery.percent)%" + (monitor.battery.onAC ? " · от сети" : "")
            )

            if let first = monitor.recommendations.first {
                Divider()
                Text(first.title).font(.caption.weight(.semibold))
                Text(first.text)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            Divider()

            HStack {
                Button("Открыть окно") {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }
                Spacer()
                Button("Выход") {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
        .padding(12)
        .frame(width: 280)
    }

    private func statRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.caption.weight(.medium)).monospacedDigit()
        }
    }
}
