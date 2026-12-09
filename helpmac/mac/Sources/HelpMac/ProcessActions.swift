import Foundation
import Darwin

enum ProcessTermination {
    case success(String)
    case failure(String)
}

enum ProcessActions {
    private static let protectedNames: Set<String> = [
        "kernel_task", "launchd", "WindowServer", "loginwindow", "opendirectoryd",
        "configd", "notifyd", "powerd", "Dock", "Finder", "SystemUIServer",
    ]

    static func terminate(pid: Int32) -> ProcessTermination {
        guard pid > 1 else { return .failure("Некорректный PID") }

        let ownPid = getpid()
        let parentPid = getppid()
        if pid == ownPid || pid == parentPid {
            return .failure("Это процесс самого помощника")
        }

        let command = Shell.run("/bin/ps", ["-p", String(pid), "-o", "comm="])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else {
            return .failure("Процесс не найден — возможно, он уже завершён")
        }

        let name = (command as NSString).lastPathComponent
        if protectedNames.contains(name) {
            return .failure("«\(name)» — системный процесс, завершение заблокировано")
        }
        if command.lowercased().contains("opencode") {
            return .failure("«\(name)» относится к OpenCode, в котором работает помощник")
        }

        if kill(pid, SIGTERM) != 0 {
            return .failure("Не удалось завершить процесс: нет прав или он уже завершён")
        }
        return .success(name)
    }
}
