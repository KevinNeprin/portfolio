import Foundation
import UserNotifications

@MainActor
final class NotificationManager: ObservableObject {
    @Published var enabled = true
    @Published private(set) var authorized = false

    private var lastSent: [String: Date] = [:]
    private let cooldown: TimeInterval = 600

    init() {
        requestPermission()
    }

    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) {
            [weak self] granted, _ in
            Task { @MainActor in self?.authorized = granted }
        }
    }

    func handle(_ recommendations: [Recommendation]) {
        guard enabled else { return }

        for rec in recommendations where rec.severity == .high {
            if let last = lastSent[rec.id], Date().timeIntervalSince(last) < cooldown {
                continue
            }
            lastSent[rec.id] = Date()

            let content = UNMutableNotificationContent()
            content.title = "helpMac: " + rec.title
            content.body = rec.text
            content.sound = .default

            let request = UNNotificationRequest(
                identifier: rec.id + "-" + UUID().uuidString,
                content: content,
                trigger: nil
            )
            UNUserNotificationCenter.current().add(request)
        }
    }
}
