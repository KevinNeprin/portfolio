import SwiftUI
import Combine
import AppKit

struct DashboardView: View {
    @EnvironmentObject private var monitor: SystemMonitor
    @EnvironmentObject private var notifier: NotificationManager

    @State private var pendingProcess: ProcessRow?
    @State private var showCleanupConfirm = false
    @State private var alertMessage: String?
    @State private var isCleaning = false
    @State private var cacheSize: Int64 = 0

    @AppStorage("autoCleanupEnabled") private var autoCleanupEnabled = false
    @AppStorage("lastAutoCleanup") private var lastAutoCleanup: Double = 0

    private let cardColumns = [GridItem(.adaptive(minimum: 255), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                LazyVGrid(columns: cardColumns, spacing: 14) {
                    memoryCard
                    cpuCard
                    diskCard
                    batteryCard
                }
                HStack(alignment: .top, spacing: 14) {
                    recommendationsPanel
                    processesPanel
                }
                footer
            }
            .padding(20)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onReceive(monitor.$recommendations) { notifier.handle($0) }
        .onReceive(monitor.$disk) { maybeAutoClean($0) }
        .onAppear { refreshCacheSize() }
        .confirmationDialog(
            "Завершить процесс?",
            isPresented: Binding(
                get: { pendingProcess != nil },
                set: { if !$0 { pendingProcess = nil } }
            ),
            presenting: pendingProcess
        ) { row in
            Button("Завершить \(row.name)", role: .destructive) { terminate(row) }
            Button("Отмена", role: .cancel) {}
        } message: { row in
            Text("Процесс \(row.name) (PID \(row.pid)) получит сигнал SIGTERM.")
        }
        .confirmationDialog("Очистить кэши?", isPresented: $showCleanupConfirm) {
            Button("Удалить кэши старше 14 дней", role: .destructive) { cleanCaches(silent: false) }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Будут удалены только устаревшие файлы из ~/Library/Caches. Это освободит место и не затронет ваши документы.")
        }
        .alert(
            "helpMac",
            isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    /* ---------- шапка ---------- */

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 13)
                    .fill(
                        LinearGradient(
                            colors: [.green, Color(red: 0.49, green: 0.94, blue: 0.75)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Text("hm")
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(Color(red: 0.02, green: 0.15, blue: 0.1))
            }
            .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 0) {
                    Text("help")
                    Text("Mac").foregroundStyle(.green)
                }
                .font(.title2.bold())
                Text("\(monitor.hostName) · macOS · \(updatedText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 10) {
                Circle()
                    .fill(monitor.lastUpdated != nil ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(monitor.lastUpdated != nil ? "система на связи" : "подключение…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Авторежим", isOn: $monitor.autoRefresh)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                Button {
                    monitor.refresh()
                } label: {
                    Label("Обновить", systemImage: "arrow.clockwise")
                }
                .keyboardShortcut("r")
            }
        }
    }

    private var updatedText: String {
        guard let date = monitor.lastUpdated else { return "проверка…" }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return "обновлено " + formatter.string(from: date)
    }

    /* ---------- карточки ---------- */

    private func card<Content: View>(
        title: String,
        badge: Severity,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title.uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(badge.label)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(badgeColor(badge).opacity(0.14), in: Capsule())
                    .foregroundStyle(badgeColor(badge))
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(nsColor: .controlBackgroundColor).opacity(0.55),
            in: RoundedRectangle(cornerRadius: 16)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.primary.opacity(0.07))
        )
    }

    private var memoryCard: some View {
        card(title: "Память", badge: memorySeverity) {
            Text("\(formatGB(monitor.memory.usedBytes)) (\(monitor.memory.usedPercent)%)")
                .font(.system(size: 26, weight: .bold, design: .rounded))
            Text("из \(formatGB(monitor.memory.totalBytes)) · свободно \(formatGB(monitor.memory.freeBytes))")
                .font(.caption)
                .foregroundStyle(.secondary)
            ProgressView(value: Double(monitor.memory.usedPercent), total: 100)
                .tint(.blue)
            Sparkline(values: monitor.memoryHistory, maxValue: 100, color: .blue)
            HStack(spacing: 18) {
                stat("Swap", formatMB(monitor.memory.swapUsedMB))
                stat("Wired", formatGB(monitor.memory.wiredBytes))
            }
        }
    }

    private var cpuCard: some View {
        card(title: "Нагрузка CPU", badge: cpuSeverity) {
            Text(String(format: "%.2f", monitor.load.one))
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text("load average · логических ядер: \(monitor.load.cores)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Sparkline(
                values: monitor.loadHistory,
                maxValue: max(Double(monitor.load.cores) * 2, monitor.loadHistory.max() ?? 1),
                color: .green
            )
            HStack(spacing: 18) {
                stat("1 мин", String(format: "%.2f", monitor.load.one))
                stat("5 мин", String(format: "%.2f", monitor.load.five))
                stat("15 мин", String(format: "%.2f", monitor.load.fifteen))
            }
        }
    }

    private var diskCard: some View {
        card(title: "Диск", badge: diskSeverity) {
            Text(String(format: "%.1f ГБ", monitor.disk.freeGB))
                .font(.system(size: 26, weight: .bold, design: .rounded))
            Text("свободно из \(String(format: "%.0f", monitor.disk.totalGB)) ГБ")
                .font(.caption)
                .foregroundStyle(.secondary)
            ProgressView(value: Double(monitor.disk.usedPercent), total: 100)
                .tint(diskColor)
            HStack(spacing: 18) {
                stat("Занято", String(format: "%.1f ГБ", monitor.disk.usedGB))
                stat("Всего", String(format: "%.0f ГБ", monitor.disk.totalGB))
                stat("Заполнено", "\(monitor.disk.usedPercent)%")
            }
        }
    }

    private var batteryCard: some View {
        card(title: "Батарея", badge: batterySeverity) {
            Text("\(monitor.battery.percent)%")
                .font(.system(size: 26, weight: .bold, design: .rounded))
            Text(
                (monitor.battery.onAC ? "от сети" : "от батареи")
                    + " · " + monitor.battery.status
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            ProgressView(value: Double(monitor.battery.percent), total: 100)
                .tint(batteryColor)
            HStack(spacing: 18) {
                stat("Циклы", "\(monitor.battery.cycleCount)")
                stat("Состояние", monitor.battery.condition)
            }
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.caption.weight(.semibold)).monospacedDigit()
        }
    }

    /* ---------- панели ---------- */

    private var recommendationsPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Рекомендации").font(.headline)
                Spacer()
                Text("автообновление").font(.caption2).foregroundStyle(.secondary)
            }
            if monitor.recommendations.isEmpty {
                Text("Собираю данные…").font(.caption).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(monitor.recommendations) { rec in
                            recommendationRow(rec)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 330)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(panelBackground)
    }

    private func recommendationRow(_ rec: Recommendation) -> some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(badgeColor(rec.severity))
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 3) {
                Text(rec.title).font(.subheadline.weight(.semibold))
                Text(rec.text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
    }

    private var processesPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Топ процессов").font(.headline)
                Spacer()
                Text("по загрузке CPU").font(.caption2).foregroundStyle(.secondary)
            }
            Table(monitor.processes) {
                TableColumn("Процесс") { row in
                    Text(row.name).lineLimit(1).help(row.command)
                }
                .width(min: 110, ideal: 160)

                TableColumn("PID") { row in
                    Text("\(row.pid)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .width(min: 40, ideal: 50, max: 70)

                TableColumn("CPU") { row in
                    Text(String(format: "%.1f%%", row.cpu))
                        .monospacedDigit()
                        .foregroundStyle(row.cpu >= 100 ? .red : row.cpu >= 40 ? .orange : .primary)
                }
                .width(min: 45, ideal: 55, max: 70)

                TableColumn("RAM") { row in
                    Text(String(format: "%.1f%%", row.mem)).monospacedDigit()
                }
                .width(min: 45, ideal: 55, max: 70)

                TableColumn("") { row in
                    Button("Закрыть") { pendingProcess = row }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                }
                .width(min: 50, ideal: 60, max: 80)
            }
            .frame(minHeight: 280)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(panelBackground)
    }

    private var panelBackground: some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.primary.opacity(0.07))
            )
    }

    /* ---------- подвал ---------- */

    private var footer: some View {
        HStack(spacing: 16) {
            Text("uptime: \(formatUptime(monitor.uptime))")
            Text("термо-лимит: \(monitor.thermalSpeedLimit)%")
            Spacer()
            Toggle("Автоочистка", isOn: $autoCleanupEnabled)
                .toggleStyle(.switch)
                .controlSize(.mini)
            if isCleaning {
                ProgressView().controlSize(.small)
            }
            Button("Очистить кэши (\(formatBytes(cacheSize)))") {
                showCleanupConfirm = true
            }
            .disabled(isCleaning)
            Button("Папка кэшей") {
                NSWorkspace.shared.open(Cleaner.cachesURL)
            }
            Text("v0.2")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.top, 2)
    }

    /* ---------- вычисляемые значения ---------- */

    private var memorySeverity: Severity {
        if monitor.memory.usedPercent > 90 || monitor.memory.swapUsedMB > 1500 { return .high }
        if monitor.memory.usedPercent > 75 || monitor.memory.swapUsedMB > 500 { return .medium }
        return .ok
    }

    private var cpuSeverity: Severity {
        if monitor.load.one > Double(monitor.load.cores) * 2 { return .high }
        if monitor.load.one > Double(monitor.load.cores) { return .medium }
        return .ok
    }

    private var diskSeverity: Severity {
        if monitor.disk.freeGB < 8 { return .high }
        if monitor.disk.freeGB < 15 { return .medium }
        return .ok
    }

    private var batterySeverity: Severity {
        if monitor.battery.percent <= 15 && !monitor.battery.onAC { return .high }
        if monitor.battery.percent <= 30 && !monitor.battery.onAC { return .medium }
        return .ok
    }

    private var diskColor: Color {
        monitor.disk.freeGB < 8 ? .red : monitor.disk.freeGB < 15 ? .orange : .green
    }

    private var batteryColor: Color {
        monitor.battery.percent <= 15 ? .red : monitor.battery.percent <= 35 ? .orange : .green
    }

    private func badgeColor(_ severity: Severity) -> Color {
        switch severity {
        case .ok: return .green
        case .medium: return .orange
        case .high: return .red
        }
    }

    /* ---------- действия ---------- */

    private func terminate(_ row: ProcessRow) {
        switch ProcessActions.terminate(pid: Int32(row.pid)) {
        case .success(let name):
            alertMessage = "Процесс «\(name)» завершён."
        case .failure(let error):
            alertMessage = error
        }
        monitor.refresh()
    }

    private func refreshCacheSize() {
        Task.detached(priority: .utility) {
            let size = Cleaner.cacheSize()
            await MainActor.run { cacheSize = size }
        }
    }

    private func cleanCaches(silent: Bool) {
        guard !isCleaning else { return }
        isCleaning = true
        Task {
            let freed = await Task.detached(priority: .utility) {
                Cleaner.cleanOldCaches(olderThanDays: 14)
            }.value
            await MainActor.run {
                isCleaning = false
                refreshCacheSize()
                monitor.refresh()
                if !silent {
                    alertMessage = "Освобождено \(formatBytes(freed))."
                }
            }
        }
    }

    private func maybeAutoClean(_ disk: DiskStats) {
        guard autoCleanupEnabled, disk.freeGB > 0, disk.freeGB < 12, !isCleaning else { return }
        let now = Date().timeIntervalSince1970
        guard now - lastAutoCleanup > 3600 else { return }
        lastAutoCleanup = now
        cleanCaches(silent: true)
    }
}

struct Sparkline: View {
    let values: [Double]
    let maxValue: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let maxV = max(maxValue, 1)
            let step = width / 39
            let offset = 40 - values.count

            Path { path in
                for (index, value) in values.enumerated() {
                    let x = CGFloat(offset + index) * step
                    let ratio = min(value, maxV) / maxV
                    let y = height - CGFloat(ratio) * (height - 6) - 3
                    if index == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .frame(height: 44)
    }
}
