import Foundation
import EventKit
import ServiceManagement

/// How often to back up without being asked.
struct Schedule: Equatable {
  enum Frequency: String, CaseIterable, Identifiable {
    case off, daily, weekly, monthly, custom
    var id: Self { self }
    var title: String {
      switch self {
      case .off: "Off"
      case .daily: "Every day"
      case .weekly: "Every week"
      case .monthly: "Every month"
      case .custom: "Custom"
      }
    }
  }
  enum Unit: String, CaseIterable, Identifiable {
    case days, weeks, months
    var id: Self { self }
  }

  static let defaultKeep = 10
  var frequency = Frequency.weekly
  var count = 2
  var unit = Unit.weeks

  static var saved: Schedule {
    let d = UserDefaults.standard
    return Schedule(
      frequency: d.string(forKey: "frequency").flatMap(Frequency.init) ?? .weekly,
      count: d.object(forKey: "customCount") as? Int ?? 2,
      unit: d.string(forKey: "customUnit").flatMap(Unit.init) ?? .weeks)
  }

  func save() {
    let d = UserDefaults.standard
    d.set(frequency.rawValue, forKey: "frequency")
    d.set(count, forKey: "customCount")
    d.set(unit.rawValue, forKey: "customUnit")
  }

  /// The day the next backup is due. Counted in whole days, so the time never drifts.
  func next(after last: Date, calendar: Calendar = .current) -> Date? {
    let day = calendar.startOfDay(for: last), n = max(1, count)
    switch frequency {
    case .off: return nil
    case .daily: return calendar.date(byAdding: .day, value: 1, to: day)
    case .weekly: return calendar.date(byAdding: .day, value: 7, to: day)
    case .monthly: return calendar.date(byAdding: .month, value: 1, to: day)
    case .custom:
      switch unit {
      case .days: return calendar.date(byAdding: .day, value: n, to: day)
      case .weeks: return calendar.date(byAdding: .day, value: n * 7, to: day)
      case .months: return calendar.date(byAdding: .month, value: n, to: day)
      }
    }
  }

  func isDue(last: Date?, now: Date = .now, calendar: Calendar = .current) -> Bool {
    guard frequency != .off else { return false }
    guard let last else { return true }
    return next(after: last, calendar: calendar).map { now >= $0 } ?? false
  }
}

/// macOS starts the app hourly with --scheduled, even when its window is closed. It shows nothing,
/// saves a backup if one is due, and quits.
enum Scheduled {
  static let problemKey = "scheduledProblem", lastBackupKey = "lastBackup"
  static var finished: Notification.Name { .init((Bundle.main.bundleIdentifier ?? "") + ".scheduled") }
  private static let label = (Bundle.main.bundleIdentifier ?? "") + ".agent"
  private static let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist")
  private static var isLoaded = false

  /// The user can switch the item off in System Settings > Login Items.
  static var needsApproval: Bool { SMAppService.statusForLegacyPlist(at: file) == .requiresApproval }

  /// Turns the hourly check on or off.
  ///
  /// This is a plain LaunchAgent on purpose. SMAppService.agent ties the item to one exact build unless the app
  /// is signed with an Apple certificate, so after a rebuild macOS would silently stop starting it.
  static func update(on: Bool) throws {
    let fm = FileManager.default, domain = "gui/\(getuid())"
    guard on else {
      isLoaded = false
      guard fm.fileExists(atPath: file.path) else { return }
      launchctl("bootout", "\(domain)/\(label)")
      try fm.removeItem(at: file)
      return
    }
    // macOS runs a downloaded app from a temporary place until it's moved. The hourly check would soon point at nothing.
    guard !Bundle.main.bundlePath.contains("/AppTranslocation/") else { throw Failure("Move Reminders Backup to your Applications folder, then open it again.") }
    let job: [String: Any] = [
      "Label": label, "ProgramArguments": [Bundle.main.executablePath ?? "", "--scheduled"], "RunAtLoad": true, "StartInterval": 3600,
      "AssociatedBundleIdentifiers": [Bundle.main.bundleIdentifier ?? ""],
    ]
    let same = NSDictionary(contentsOf: file).map { $0.isEqual(to: job) } ?? false
    if same, isLoaded || launchctl("print", "\(domain)/\(label)") { isLoaded = true; return }
    if !same {
      launchctl("bootout", "\(domain)/\(label)")
      try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0).write(to: file, options: .atomic)
    }
    isLoaded = launchctl("bootstrap", domain, file.path)
    if !isLoaded && !needsApproval { throw Failure("The background check couldn’t be started.") }
  }

  @discardableResult private static func launchctl(_ arguments: String...) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    p.arguments = arguments
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return false }
    p.waitUntilExit()
    return p.terminationStatus == 0
  }

  static func runIfAsked() -> Bool {
    guard CommandLine.arguments.contains("--scheduled") else { return false }
    Task.detached {
      let d = UserDefaults.standard
      do {
        try await backUpIfDue()
        d.removeObject(forKey: problemKey)
        await Alerts.clear()
      } catch {
        d.set(error.localizedDescription, forKey: problemKey)
        await Alerts.failed(error.localizedDescription)
      }
      await Updates.checkIfDue()
      await Updates.notify()
      d.synchronize()
      DistributedNotificationCenter.default().postNotificationName(finished, object: nil, deliverImmediately: true)
      exit(0)
    }
    dispatchMain()
  }

  private static func backUpIfDue() async throws {
    let d = UserDefaults.standard
    guard let path = d.string(forKey: "folder"), Schedule.saved.frequency != .off else { return }
    let folder = URL(fileURLWithPath: path)
    if !Files.isFolder(folder) {
      // An unplugged drive only matters once a backup is due.
      guard Schedule.saved.isDue(last: d.object(forKey: lastBackupKey) as? Date) else { return }
      throw Failure("The backup folder can’t be found. If it’s on an external drive, connect it.")
    }
    let latest = Files.backups(in: folder, known: []).first
    d.set(latest?.date, forKey: lastBackupKey)
    guard Schedule.saved.isDue(last: latest?.date) else { return }
    // Never asks for access here: a request from an app with no window would be confusing.
    guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { throw Failure("Reminders Backup doesn’t have access to Reminders.") }
    let doc = await Engine().snapshot(
      includeCompleted: d.bool(forKey: "includeCompleted"), blankPasswords: d.object(forKey: "blankPasswords") as? Bool ?? true)
    guard doc.openCount > 0 else { throw Failure("No open reminders were found, so nothing was saved.") }
    if let before = latest?.openCount, Files.isMuchSmaller(doc.openCount, than: before) {
      throw Failure("Only \(doc.openCount) open reminders were found, down from \(before), so nothing was saved. Click Back Up Now to check.")
    }
    let saved = try Files.write(doc, to: folder)
    d.set(saved.date, forKey: lastBackupKey)
    Files.prune(folder, keep: d.object(forKey: "keep") as? Int ?? Schedule.defaultKeep)
  }
}
