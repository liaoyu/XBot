import AppKit
import UserNotifications

final class TaskNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = TaskNotifier()

    var onOpen: ((UUID, String) -> Void)?

    private static let botKey = "botID"
    private static let sessionKey = "sessionID"

    func prepare() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
    }

    func post(title: String, body: String, botID: UUID, sessionID: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = [
            Self.botKey: botID.uuidString,
            Self.sessionKey: sessionID,
        ]
        let request = UNNotificationRequest(
            identifier: "xbot.task.\(sessionID)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard let botRaw = info[Self.botKey] as? String,
              let botID = UUID(uuidString: botRaw),
              let sessionID = info[Self.sessionKey] as? String,
              !sessionID.isEmpty else { return }
        await MainActor.run {
            NSApp.activate(ignoringOtherApps: true)
            onOpen?(botID, sessionID)
        }
    }
}
