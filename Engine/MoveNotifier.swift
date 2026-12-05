import Foundation
import UserNotifications

/// "Yeni hamlen hazır" yerel bildirimlerini yöneten katman.
protocol MoveNotifying: AnyObject {
    /// İzin ister; izin verildiyse true döner.
    func requestAuthorization() async -> Bool
    /// Bekleyen bildirimi verilen süre sonrasına (yeniden) kurar.
    func scheduleNextMove(in seconds: TimeInterval, caseTitle: String)
    /// Bekleyen bildirimi iptal eder.
    func cancelPending()
}

final class LocalMoveNotifier: MoveNotifying {
    /// Ayarlar ekranındaki anahtar ile aynı UserDefaults anahtarı.
    static let enabledKey = "notificationsEnabled"
    private let requestID = "dedektif.next-move"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var isEnabled: Bool {
        defaults.bool(forKey: Self.enabledKey)
    }

    func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            return try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            return false
        }
    }

    func scheduleNextMove(in seconds: TimeInterval, caseTitle: String) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [requestID])
        guard isEnabled, seconds > 0 else { return }

        let content = UNMutableNotificationContent()
        content.title = L("Yeni hamlen hazır")
        content.body = L("%@ dosyası seni bekliyor. Bir ipucu daha aç.", caseTitle)
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        let request = UNNotificationRequest(identifier: requestID, content: content, trigger: trigger)
        center.add(request, withCompletionHandler: nil)
    }

    func cancelPending() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [requestID])
    }
}

/// Önizleme ve testler için hiçbir şey yapmayan bildirimci.
final class SilentMoveNotifier: MoveNotifying {
    private(set) var scheduled: [TimeInterval] = []
    private(set) var cancelCount = 0
    var grantAuthorization = true

    func requestAuthorization() async -> Bool { grantAuthorization }

    func scheduleNextMove(in seconds: TimeInterval, caseTitle: String) {
        scheduled.append(seconds)
    }

    func cancelPending() {
        cancelCount += 1
    }
}
