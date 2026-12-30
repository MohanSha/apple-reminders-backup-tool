import Foundation
import UserNotifications

/// Tells the user when an automatic backup fails, or a new version is out. Sent by the hourly check, so it works when the app is closed.
enum Alerts {
  static let enabledKey = "notifyFailures", sentKey = "lastAlert"
  private static let id = "backup-failed"

  static var isOn: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

  /// The check fails again every hour, so this allows one notification, then one a week while the problem lasts.
  static func shouldSend(last: Date?, now: Date = .now) -> Bool {
    guard let last else { return true }
    return now.timeIntervalSince(last) >= 7 * 86400 || last > now
  }

  /// Asks the first time, and after that only reports the answer. False when the user has turned notifications off.
  static func requestAccess() async -> Bool {
    let center = UNUserNotificationCenter.current()
    #if TESTING
    let options: UNAuthorizationOptions = [.alert, .provisional]  // Quiet, and doesn't ask.
    #else
    let options: UNAuthorizationOptions = [.alert, .sound]
    #endif
    if await center.notificationSettings().authorizationStatus == .notDetermined { _ = try? await center.requestAuthorization(options: options) }
    return await center.notificationSettings().authorizationStatus != .denied
  }

  static func failed(_ problem: String) async {
    let d = UserDefaults.standard
    guard isOn, shouldSend(last: d.object(forKey: sentKey) as? Date) else { return }
    if await send(id: id, title: "Reminders Weren’t Backed Up", body: problem) { d.set(Date.now, forKey: sentKey) }
  }

  /// False if it couldn't be sent, so the hourly check can try again.
  static func send(id: String, title: String, body: String) async -> Bool {
    let center = UNUserNotificationCenter.current()
    // Doesn't ask here, for the same reason the hourly check never asks for Reminders access.
    let status = await center.notificationSettings().authorizationStatus
    guard status == .authorized || status == .provisional else { return false }
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    guard (try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))) != nil else { return false }
    await wait(center, id, seconds: 10) { $0 }
    return true
  }

  /// Once a backup works, the old notification would only confuse.
  static func clear() async {
    let d = UserDefaults.standard
    guard d.object(forKey: sentKey) != nil else { return }
    d.removeObject(forKey: sentKey)
    await remove(id: id)
  }

  static func remove(id: String) async {
    let center = UNUserNotificationCenter.current()
    center.removeDeliveredNotifications(withIdentifiers: [id])
    await wait(center, id, seconds: 2) { !$0 }
  }

  /// macOS shows and removes notifications in the background. The hourly check quits right afterwards, so let it finish.
  private static func wait(_ center: UNUserNotificationCenter, _ id: String, seconds: Int, until done: (_ isShowing: Bool) -> Bool) async {
    for _ in 0..<(seconds * 10) {
      let isShowing = await center.deliveredNotifications().contains { $0.request.identifier == id }
      if done(isShowing) { return }
      try? await Task.sleep(for: .milliseconds(100))
    }
  }
}
