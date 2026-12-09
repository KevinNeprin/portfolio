import Foundation

enum Shell {
    @discardableResult
    static func run(_ path: String, _ args: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            return ""
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }
}

func firstMatch(_ text: String, _ pattern: String) -> String? {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
    let range = NSRange(text.startIndex..., in: text)
    guard
        let match = regex.firstMatch(in: text, range: range),
        match.numberOfRanges > 1,
        let captured = Range(match.range(at: 1), in: text)
    else { return nil }
    return String(text[captured])
}

final class MetricsCollector {
    private var batteryHealthCache: (date: Date, cycleCount: Int, condition: String)?

    private func shellAsync(_ path: String, _ args: [String]) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: Shell.run(path, args))
            }
        }
    }

    func collect() async -> Snapshot {
        async let vmStat = shellAsync("/usr/bin/vm_stat", [])
        async let swapOut = shellAsync("/usr/sbin/sysctl", ["-n", "vm.swapusage"])
        async let dfOut = shellAsync("/bin/df", ["-k", "/System/Volumes/Data"])
        async let battOut = shellAsync("/usr/bin/pmset", ["-g", "batt"])
        async let thermOut = shellAsync("/usr/bin/pmset", ["-g", "therm"])
        async let psOut = shellAsync("/bin/ps", ["-Ao", "pid,pcpu,pmem,comm", "-r"])
        async let health = batteryHealth()

        var snapshot = Snapshot()
        snapshot.memory = parseMemory(await vmStat, swap: await swapOut)
        snapshot.load = parseLoad()
        snapshot.disk = parseDisk(await dfOut)

        let battery = parseBattery(await battOut)
        let healthInfo = await health
        snapshot.battery = BatteryStats(
            percent: battery.percent,
            status: battery.status,
            onAC: battery.onAC,
            cycleCount: healthInfo.cycleCount,
            condition: healthInfo.condition
        )

        snapshot.thermalSpeedLimit = parseThermal(await thermOut)
        snapshot.processes = parseProcesses(await psOut, limit: 12)
        return snapshot
    }

    private func parseMemory(_ vmStat: String, swap: String) -> MemoryStats {
        var stats = MemoryStats.empty
        stats.totalBytes = ProcessInfo.processInfo.physicalMemory

        let pageSize = UInt64(firstMatch(vmStat, #"page size of (\d+) bytes"#) ?? "4096") ?? 4096
        func pages(_ label: String) -> UInt64 {
            UInt64(firstMatch(vmStat, label + #":\s+(\d+)"#) ?? "0") ?? 0
        }

        let free = pages("Pages free") * pageSize
        let inactive = pages("Pages inactive") * pageSize
        let speculative = pages("Pages speculative") * pageSize
        let wired = pages("Pages wired down") * pageSize

        let reclaimable = free + inactive + speculative
        let used = stats.totalBytes > reclaimable ? stats.totalBytes - reclaimable : 0
        stats.usedBytes = min(stats.totalBytes, used)
        stats.freeBytes = stats.totalBytes - stats.usedBytes
        stats.wiredBytes = wired
        stats.usedPercent = stats.totalBytes > 0
            ? Int((Double(stats.usedBytes) / Double(stats.totalBytes)) * 100)
            : 0

        let swapValue = Double(firstMatch(swap, #"used\s*=\s*([\d.]+)"#) ?? "0") ?? 0
        let swapUnit = firstMatch(swap, #"used\s*=\s*[\d.]+([MGK])"#) ?? "M"
        switch swapUnit {
        case "G": stats.swapUsedMB = swapValue * 1024
        case "K": stats.swapUsedMB = swapValue / 1024
        default: stats.swapUsedMB = swapValue
        }

        return stats
    }

    private func parseLoad() -> LoadStats {
        var loads = [Double](repeating: 0, count: 3)
        loads.withUnsafeMutableBufferPointer { buffer in
            _ = getloadavg(buffer.baseAddress, 3)
        }
        return LoadStats(
            one: loads[0],
            five: loads[1],
            fifteen: loads[2],
            cores: ProcessInfo.processInfo.activeProcessorCount
        )
    }

    private func parseDisk(_ output: String) -> DiskStats {
        let lines = output.split(separator: "\n").filter { !$0.isEmpty }
        guard let last = lines.last else { return .empty }
        let parts = last.split(whereSeparator: { $0 == " " || $0 == "\t" })
        guard
            parts.count >= 4,
            let totalKB = Double(parts[1]),
            let usedKB = Double(parts[2]),
            let freeKB = Double(parts[3])
        else { return .empty }

        return DiskStats(
            totalGB: (totalKB / 1_048_576 * 10).rounded() / 10,
            usedGB: (usedKB / 1_048_576 * 10).rounded() / 10,
            freeGB: (freeKB / 1_048_576 * 10).rounded() / 10,
            usedPercent: totalKB > 0 ? Int(usedKB / totalKB * 100) : 0
        )
    }

    private func parseBattery(_ output: String) -> (percent: Int, status: String, onAC: Bool) {
        let percent = Int(firstMatch(output, #"(\d+)%"#) ?? "0") ?? 0
        let status = (firstMatch(output, #"\d+%;\s*([^;]+);"#) ?? "неизвестно")
            .trimmingCharacters(in: .whitespaces)
        return (percent, status, output.contains("'AC Power'"))
    }

    private func batteryHealth() async -> (cycleCount: Int, condition: String) {
        if let cache = batteryHealthCache, Date().timeIntervalSince(cache.date) < 300 {
            return (cache.cycleCount, cache.condition)
        }
        let output = await shellAsync("/usr/sbin/system_profiler", ["SPPowerDataType"])
        let cycleCount = Int(firstMatch(output, #"Cycle Count:\s*(\d+)"#) ?? "") ?? 0
        let condition = firstMatch(output, #"Condition:\s*(\w+)"#) ?? "неизвестно"
        batteryHealthCache = (Date(), cycleCount, condition)
        return (cycleCount, condition)
    }

    private func parseThermal(_ output: String) -> Int {
        Int(firstMatch(output, #"CPU_Speed_Limit\s*=\s*(\d+)"#) ?? "100") ?? 100
    }

    private func parseProcesses(_ output: String, limit: Int) -> [ProcessRow] {
        var rows: [ProcessRow] = []
        guard let regex = try? NSRegularExpression(pattern: #"^\s*(\d+)\s+([\d.]+)\s+([\d.]+)\s+(.+)$"#)
        else { return rows }

        for line in output.split(separator: "\n").dropFirst() {
            let lineString = String(line)
            guard
                let match = regex.firstMatch(
                    in: lineString,
                    range: NSRange(lineString.startIndex..., in: lineString)
                ),
                match.numberOfRanges == 5
            else { continue }

            func capture(_ index: Int) -> String {
                guard let range = Range(match.range(at: index), in: lineString) else { return "" }
                return String(lineString[range])
            }

            let command = capture(4).trimmingCharacters(in: .whitespaces)
            rows.append(
                ProcessRow(
                    pid: Int(capture(1)) ?? 0,
                    name: (command as NSString).lastPathComponent,
                    command: command,
                    cpu: Double(capture(2)) ?? 0,
                    mem: Double(capture(3)) ?? 0
                )
            )
            if rows.count >= limit { break }
        }
        return rows
    }
}
