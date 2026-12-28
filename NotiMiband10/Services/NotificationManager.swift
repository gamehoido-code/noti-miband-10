import Foundation
import UserNotifications

final class NotificationManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var isAuthorized: Bool = false

    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
        refreshAuthorizationStatus()
    }

    func refreshAuthorizationStatus() {
        center.getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                self?.isAuthorized = settings.authorizationStatus == .authorized
                    || settings.authorizationStatus == .provisional
            }
        }
    }

    func requestAuthorization() {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
            DispatchQueue.main.async {
                self?.isAuthorized = granted
            }
        }
    }

    func sendProximityWarning(bandName: String, avgRSSI: Int, threshold: Int) {
        let content = UNMutableNotificationContent()
        content.title = "⚠️ Sắp mất kết nối iPhone!"
        content.body = "Sóng \(bandName) còn \(avgRSSI) dBm (ngưỡng \(threshold) dBm). Hãy kiểm tra bạn có quên iPhone không."
        content.sound = .default
        content.interruptionLevel = .active

        let request = UNNotificationRequest(
            identifier: "proximity-warning-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        center.add(request)
    }

    func sendDisconnectAlert(bandName: String) {
        let content = UNMutableNotificationContent()
        content.title = "🔴 Mi Band 10 đã mất kết nối"
        content.body = "Liên kết Bluetooth với \(bandName) đã bị ngắt. App đang tự chờ kết nối lại khi vào vùng sóng."
        content.sound = .default
        content.interruptionLevel = .active

        let request = UNNotificationRequest(
            identifier: "disconnect-alert-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        center.add(request)
    }

    func sendTestNotification(delaySeconds: TimeInterval) {
        let content = UNMutableNotificationContent()
        content.title = "🔔 Thử cảnh báo Mi Band 10"
        if delaySeconds > 0 {
            content.body = "Nếu vòng rung và hiện dòng này khi màn hình khóa, ANCS đã hoạt động chuẩn!"
        } else {
            content.body = "Thông báo thử nghiệm tức thì từ Noti MiBand 10."
        }
        content.sound = .default
        content.interruptionLevel = .active

        let trigger: UNNotificationTrigger? = delaySeconds > 0
            ? UNTimeIntervalNotificationTrigger(timeInterval: delaySeconds, repeats: false)
            : nil

        let request = UNNotificationRequest(
            identifier: "test-alert-\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )
        center.add(request)
    }

    // Show notification banner & sound even when app is in foreground.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }
}
