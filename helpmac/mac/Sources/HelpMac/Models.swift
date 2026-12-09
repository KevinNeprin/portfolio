import Foundation

enum Severity: String, Comparable {
    case ok
    case medium
    case high

    private var rank: Int {
        switch self {
        case .ok: return 0
        case .medium: return 1
        case .high: return 2
        }
    }

    static func < (lhs: Severity, rhs: Severity) -> Bool { lhs.rank < rhs.rank }

    var label: String {
        switch self {
        case .ok: return "норма"
        case .medium: return "внимание"
        case .high: return "критично"
        }
    }
}

struct Recommendation: Identifiable, Equatable {
    let id: String
    let severity: Severity
    let title: String
    let text: String
}

struct MemoryStats: Equatable {
    var totalBytes: UInt64 = 0
    var usedBytes: UInt64 = 0
    var freeBytes: UInt64 = 0
    var wiredBytes: UInt64 = 0
    var swapUsedMB: Double = 0
    var usedPercent: Int = 0

    static let empty = MemoryStats()
}

struct LoadStats: Equatable {
    var one: Double = 0
    var five: Double = 0
    var fifteen: Double = 0
    var cores: Int = 1

    static let empty = LoadStats()
}

struct DiskStats: Equatable {
    var totalGB: Double = 0
    var usedGB: Double = 0
    var freeGB: Double = 0
    var usedPercent: Int = 0

    static let empty = DiskStats()
}

struct BatteryStats: Equatable {
    var percent: Int = 0
    var status: String = "неизвестно"
    var onAC: Bool = false
    var cycleCount: Int = 0
    var condition: String = "неизвестно"

    static let empty = BatteryStats()
}

struct ProcessRow: Identifiable, Equatable {
    var id: Int { pid }
    let pid: Int
    let name: String
    let command: String
    let cpu: Double
    let mem: Double
}

struct Snapshot {
    var memory: MemoryStats = .empty
    var load: LoadStats = .empty
    var disk: DiskStats = .empty
    var battery: BatteryStats = .empty
    var thermalSpeedLimit: Int = 100
    var processes: [ProcessRow] = []
}

func formatGB(_ bytes: UInt64) -> String {
    String(format: "%.1f ГБ", Double(bytes) / 1_073_741_824)
}

func formatMB(_ mb: Double) -> String {
    mb >= 1024 ? String(format: "%.1f ГБ", mb / 1024) : String(format: "%.0f МБ", mb)
}

func formatBytes(_ bytes: Int64) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    return formatter.string(fromByteCount: bytes)
}

func formatUptime(_ seconds: TimeInterval) -> String {
    let total = Int(seconds)
    let days = total / 86_400
    let hours = (total % 86_400) / 3600
    let minutes = (total % 3600) / 60
    return (days > 0 ? "\(days)д " : "") + "\(hours)ч \(minutes)м"
}
