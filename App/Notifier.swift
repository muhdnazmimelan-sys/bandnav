import NavCore
import UserNotifications

/// Posts ordinary iOS notifications. Mi Fitness and iOS pass them on to the band.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private var lastID: String?

    override init() {
        super.init()
        center.delegate = self
    }

    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func send(_ message: BandMessage, after delay: TimeInterval? = nil) {
        let content = UNMutableNotificationContent()
        content.title = message.title
        content.body = message.body
        content.sound = .default
        // A new ID each time, so the band treats every turn as a new alert and vibrates.
        let id = UUID().uuidString
        if let lastID { center.removeDeliveredNotifications(withIdentifiers: [lastID]) }
        lastID = id
        let trigger = delay.map { UNTimeIntervalNotificationTrigger(timeInterval: $0, repeats: false) }
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    // Without this, iOS hides our notifications while the app is open on screen.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
