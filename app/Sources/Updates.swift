import Foundation

/// Asks GitHub for the newest version, at most once a day, and only after the user has turned it on.
/// This is the app's only network request. It sends nothing about the user or their reminders.
enum Updates {
  static let enabledKey = "checkForUpdates", latestKey = "latestVersion", checkedKey = "lastUpdateCheck", notifiedKey = "notifiedVersion"
  static let page = URL(string: "https://github.com/MohanSha/apple-reminders-backup-tool/releases/latest")!

  static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
  /// Nil until the user has chosen.
  static var isOn: Bool? { UserDefaults.standard.object(forKey: enabledKey) as? Bool }
  /// The newest version found so far, if this one is older.
  static var available: String? { UserDefaults.standard.string(forKey: latestKey).flatMap { isNewer($0, than: current) ? $0 : nil } }

  static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

  /// "v1.2.0" becomes "1.2.0". Anything that isn't a plain version is refused, because it's shown to the user.
  static func version(from tag: String) -> String? {
    guard tag.range(of: "^v?[0-9]{1,4}(\\.[0-9]{1,4}){1,2}$", options: .regularExpression) != nil else { return nil }
    return tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
  }

  static func isDue(last: Date?, now: Date = .now) -> Bool {
    guard let last else { return true }
    return now.timeIntervalSince(last) >= 86400 || last > now
  }

  /// Asks now, whatever the setting.
  static func check() async throws {
    var url = URL(string: "https://api.github.com/repos/MohanSha/apple-reminders-backup-tool/releases/latest")!
    #if TESTING
    if let u = ProcessInfo.processInfo.environment["UPDATE_URL"].flatMap(URL.init) { url = u }
    #endif
    let settings = URLSessionConfiguration.ephemeral  // No cookies, and nothing kept.
    settings.timeoutIntervalForRequest = 15
    // Otherwise macOS adds the user's language and system version.
    settings.httpAdditionalHeaders = ["User-Agent": "Reminders-Backup", "Accept-Language": "en"]
    let (data, response) = try await URLSession(configuration: settings).data(from: url)
    struct Release: Decodable { let tag_name: String }
    if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw Failure("GitHub didn’t answer as expected.") }
    guard let latest = version(from: try JSONDecoder().decode(Release.self, from: data).tag_name) else { throw Failure("GitHub’s answer wasn’t understood.") }
    let d = UserDefaults.standard
    d.set(latest, forKey: latestKey)
    d.set(Date.now, forKey: checkedKey)
  }

  static func checkIfDue() async {
    let d = UserDefaults.standard
    guard isOn == true, isDue(last: d.object(forKey: checkedKey) as? Date) else { return }
    try? await check()  // Tried again in an hour.
  }

  /// One notification for each new version. Used by the hourly check, for people who rarely open the app.
  static func notify() async {
    let d = UserDefaults.standard
    guard isOn == true, let version = available else {
      if d.object(forKey: notifiedKey) != nil {  // Updated, or turned off since.
        await Alerts.remove(id: "update")
        d.removeObject(forKey: notifiedKey)
      }
      return
    }
    guard d.string(forKey: notifiedKey) != version else { return }
    if await Alerts.send(id: "update", title: "Reminders Backup \(version) Is Available", body: "Open the app to see what’s new.") { d.set(version, forKey: notifiedKey) }
  }
}
