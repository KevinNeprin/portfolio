import Foundation
import Combine

@MainActor
final class SystemMonitor: ObservableObject {
    @Published private(set) var memory = MemoryStats.empty
    @Published private(set) var load = LoadStats.empty
    @Published private(set) var disk = DiskStats.empty
    @Published private(set) var battery = BatteryStats.empty
    @Published private(set) var processes: [ProcessRow] = []
    @Published private(set) var recommendations: [Recommendation] = []
    @Published private(set) var thermalSpeedLimit = 100
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isRefreshing = false
    @Published private(set) var memoryHistory: [Double] = []
    @Published private(set) var loadHistory: [Double] = []

    @Published var autoRefresh = true {
        didSet { autoRefresh ? startTimer() : stopTimer() }
    }

    let hostName = ProcessInfo.processInfo.hostName

    private let collector = MetricsCollector()
    private var timer: Timer?
    private var refreshTask: Task<Void, Never>?

    var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var menuBarTitle: String {
        let hasCritical = recommendations.contains { $0.severity == .high }
        return "\(hasCritical ? "🔴" : "🟢") \(memory.usedPercent)%"
    }

    func start() {
        refresh()
        startTimer()
    }

    func stop() {
        stopTimer()
        refreshTask?.cancel()
        refreshTask = nil
    }

    func refresh() {
        guard refreshTask == nil else { return }
        isRefreshing = true
        refreshTask = Task { [weak self] in
            guard let self else { return }
            let snapshot = await self.collector.collect()

            self.memory = snapshot.memory
            self.load = snapshot.load
            self.disk = snapshot.disk
            self.battery = snapshot.battery
            self.processes = snapshot.processes
            self.thermalSpeedLimit = snapshot.thermalSpeedLimit
            self.recommendations = buildRecommendations(snapshot)

            self.memoryHistory.append(Double(snapshot.memory.usedPercent))
            self.loadHistory.append(snapshot.load.one)
            if self.memoryHistory.count > 40 { self.memoryHistory.removeFirst() }
            if self.loadHistory.count > 40 { self.loadHistory.removeFirst() }

            self.lastUpdated = Date()
            self.isRefreshing = false
            self.refreshTask = nil
        }
    }

    private func startTimer() {
        stopTimer()
        let timer = Timer(timeInterval: 2.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}
