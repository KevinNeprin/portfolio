import Foundation

enum Cleaner {
    static var cachesURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches")
    }

    static func cacheSize() -> Int64 {
        directorySize(cachesURL)
    }

    static func directorySize(_ url: URL) -> Int64 {
        let fm = FileManager.default
        guard
            let enumerator = fm.enumerator(
                at: url,
                includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
        else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard
                let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                values.isRegularFile == true
            else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }

    /// Удаляет только устаревшие файлы кэша, чтобы не мешать работающим приложениям.
    static func cleanOldCaches(olderThanDays: Int = 14) -> Int64 {
        let fm = FileManager.default
        let cutoff = Date().addingTimeInterval(-Double(olderThanDays) * 86_400)
        guard
            let enumerator = fm.enumerator(
                at: cachesURL,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
        else { return 0 }

        var freed: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard
                let values = try? fileURL.resourceValues(
                    forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
                ),
                values.isRegularFile == true,
                let modified = values.contentModificationDate,
                modified < cutoff
            else { continue }

            if (try? fm.removeItem(at: fileURL)) != nil {
                freed += Int64(values.fileSize ?? 0)
            }
        }
        return freed
    }
}
