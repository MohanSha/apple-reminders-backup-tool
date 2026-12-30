import AppKit
import EventKit
import Observation

/// Applies to every window, sheet, menu and panel. "System" follows the Mac's own setting.
enum Appearance: String, CaseIterable, Identifiable {
  case system, light, dark

  var id: Self { self }
  var title: String { rawValue.capitalized }
  static var saved: Appearance { UserDefaults.standard.string(forKey: "appearance").flatMap(Self.init) ?? .system }

  @MainActor func apply() {
    NSApp.appearance = switch self {
    case .system: nil
    case .light: NSAppearance(named: .aqua)
    case .dark: NSAppearance(named: .darkAqua)
    }
  }
}

@MainActor @Observable
final class AppModel {
  enum Access { case unknown, granted, denied }
  enum Selection: Hashable { case overview, backup(String) }

  var access: Access = .unknown
  var folder: URL? { didSet { UserDefaults.standard.set(folder?.path, forKey: "folder") } }
  var appearance: Appearance {
    didSet {
      UserDefaults.standard.set(appearance.rawValue, forKey: "appearance")
      appearance.apply()
    }
  }
  var keep: Int { didSet { UserDefaults.standard.set(max(1, keep), forKey: "keep") } }
  var schedule: Schedule {
    didSet {
      guard schedule != oldValue else { return }
      schedule.save()
      updateSchedule()
    }
  }
  var notifyFailures: Bool {
    didSet {
      UserDefaults.standard.set(notifyFailures, forKey: Alerts.enabledKey)
      updateSchedule()
    }
  }
  /// Nil until the user has chosen. Nothing is sent before that.
  var updateChoice: Bool? {
    didSet {
      UserDefaults.standard.set(updateChoice, forKey: Updates.enabledKey)
      updateSchedule()
      if updateChoice == true { Task { await lookForUpdate() } }
    }
  }
  var checksForUpdates: Bool { get { updateChoice ?? false } set { updateChoice = newValue } }
  private(set) var availableUpdate: String?
  /// The answer to Check for Updates in the menu.
  var updateAnswer: String?
  var showsMenuBar: Bool {
    didSet {
      guard showsMenuBar != oldValue else { return }
      UserDefaults.standard.set(showsMenuBar, forKey: MenuBar.enabledKey)
      updateSchedule()
      // Dragged out of the menu bar with no window open. Otherwise the app would keep running unseen.
      if !showsMenuBar && !MenuBar.hasWindow && !demo { NSApp.terminate(nil) }
    }
  }
  /// Closing the window leaves the menu bar icon, but only while there's something for it to show.
  var staysRunning: Bool { !demo && showsMenuBar && isReady && schedule.frequency != .off }
  var menuBarState: MenuBar.State {
    isBackingUp ? .backingUp : scheduleProblem != nil || scheduleNeedsApproval || folderMissing ? .problem : .working
  }
  /// Notifications are wanted here, but turned off in System Settings.
  private(set) var notificationsBlocked = false
  /// Why the last scheduled backup didn't happen.
  private(set) var scheduleProblem: String?
  private(set) var scheduleNeedsApproval = false
  var includeCompleted: Bool { didSet { UserDefaults.standard.set(includeCompleted, forKey: "includeCompleted") } }
  var blankPasswords: Bool { didSet { UserDefaults.standard.set(blankPasswords, forKey: "blankPasswords") } }

  private(set) var backups: [Backup] = []
  private(set) var folderMissing = false
  private(set) var isBackingUp = false
  /// Goes up after each backup, so the ring can celebrate it.
  private(set) var completedRuns = 0
  var selection: Selection? = .overview
  var selectedList: String?
  var restoring: Backup?
  var errorMessage: String?
  /// Set when a new backup is much smaller than the last, until the user decides.
  var smallBackup: (document: BackupDocument, before: Int)?

  @ObservationIgnored let engine = Engine()
  @ObservationIgnored var demo = false
  @ObservationIgnored private var isNewFolder = false

  static let shared = AppModel()

  /// Keeps the menu bar icon up to date when no window is open.
  func start() {
    let update: @Sendable (Notification) -> Void = { _ in Task { @MainActor in await AppModel.shared.reload() } }
    DistributedNotificationCenter.default().addObserver(forName: Scheduled.finished, object: nil, queue: .main, using: update)
    NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main, using: update)
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main, using: update)
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main, using: update)
    Task { await reload() }
  }

  init() {
    let d = UserDefaults.standard
    folder = d.string(forKey: "folder").map { URL(fileURLWithPath: $0) }
    appearance = .saved
    keep = d.object(forKey: "keep") as? Int ?? Schedule.defaultKeep
    schedule = .saved
    notifyFailures = Alerts.isOn
    updateChoice = Updates.isOn
    showsMenuBar = MenuBar.isOn
    availableUpdate = Updates.available
    includeCompleted = d.bool(forKey: "includeCompleted")
    blankPasswords = d.object(forKey: "blankPasswords") as? Bool ?? true
    checkAccess()
  }

  var isReady: Bool { access == .granted && folder != nil }
  var canBackUp: Bool { isReady && !isBackingUp && !folderMissing }
  var latest: Backup? { backups.first }
  var selectedBackup: Backup? {
    guard case .backup(let id) = selection else { return nil }
    return backups.first { $0.id == id }
  }

  func checkAccess() {
    switch EKEventStore.authorizationStatus(for: .reminder) {
    case .fullAccess: access = .granted
    case .denied, .restricted, .writeOnly: access = .denied
    default: access = .unknown
    }
  }

  func requestAccess() async {
    if access == .denied {
      NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")!)
      return
    }
    access = await engine.requestAccess() ? .granted : .denied
    updateSchedule()
  }

  func chooseFolder() {
    let p = NSOpenPanel()
    p.canChooseFiles = false
    p.canChooseDirectories = true
    p.canCreateDirectories = true
    p.prompt = "Choose"
    p.message = "Choose where to save your backups."
    p.directoryURL = folder
    guard p.runModal() == .OK, let url = p.url else { return }
    Task { await use(url) }
  }

  func use(_ url: URL) async {
    folder = url
    isNewFolder = true
    selection = .overview
    await reload()
  }

  func reload() async {
    guard !demo else { return }
    checkAccess()
    guard let folder else { return }
    let known = backups
    let (found, missing) = await Task.detached { (Files.backups(in: folder, known: known), !Files.isFolder(folder)) }.value
    guard !demo, folder == self.folder else { return }  // The folder changed while this was reading.
    folderMissing = missing
    backups = found
    // Pointing at an existing collection shouldn't cost the user most of it. Set before the schedule starts,
    // because the first check may back up and delete at once.
    if isNewFolder, found.count > keep { keep = found.count }
    isNewFolder = false
    if !missing { UserDefaults.standard.set(found.first?.date, forKey: Scheduled.lastBackupKey) }
    scheduleProblem = UserDefaults.standard.string(forKey: Scheduled.problemKey)
    updateSchedule()
    Task { await lookForUpdate() }
    if case .backup(let id) = selection, !found.contains(where: { $0.id == id }) { selection = .overview }
  }

  // MARK: Backing up

  func backUp() async {
    guard canBackUp, !demo else { return }
    isBackingUp = true
    defer { isBackingUp = false }
    let doc = await engine.snapshot(includeCompleted: includeCompleted, blankPasswords: blankPasswords)
    guard doc.openCount > 0 else {
      errorMessage = "No open reminders were found, so nothing was saved. Check that Reminders is signed in and has finished syncing."
      return
    }
    if let before = latest?.openCount, Files.isMuchSmaller(doc.openCount, than: before) {
      smallBackup = (doc, before)
      return
    }
    await save(doc)
  }

  func confirmSmallBackup() async {
    guard let doc = smallBackup?.document else { return }
    smallBackup = nil
    isBackingUp = true
    defer { isBackingUp = false }
    await save(doc)
  }

  private func save(_ doc: BackupDocument) async {
    guard let folder else { return }
    let keep = keep
    do {
      _ = try await Task.detached {
        let b = try Files.write(doc, to: folder)
        Files.prune(folder, keep: keep)
        return b
      }.value
      UserDefaults.standard.removeObject(forKey: Scheduled.problemKey)
      await Alerts.clear()
      await reload()
      completedRuns += 1
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  // MARK: Schedule

  var nextBackup: Date? { latest.flatMap { schedule.next(after: $0.date) } }

  /// Starts only once a folder is chosen and access is allowed.
  func updateSchedule() {
    guard !demo else { return }
    #if TESTING
    if folder != nil { Demo.limitsAtSchedule.append(keep) }
    guard CommandLine.arguments.contains("--agent-test") else { return }
    #endif
    if schedule.frequency == .off {
      UserDefaults.standard.removeObject(forKey: Scheduled.problemKey)
      Task { await Alerts.clear() }
      scheduleProblem = nil
    }
    do {
      try Scheduled.update(on: isReady && schedule.frequency != .off)
      try MenuBar.startAtLogin(staysRunning)
    } catch {
      scheduleProblem = "macOS couldn’t turn on automatic backups: \(error.localizedDescription)"
    }
    scheduleNeedsApproval = isReady && schedule.frequency != .off && Scheduled.needsApproval
    let wanted = isReady && schedule.frequency != .off && (notifyFailures || checksForUpdates)
    Task {
      let allowed = wanted ? await Alerts.requestAccess() : true
      notificationsBlocked = !allowed
    }
  }

  // MARK: Updates

  func lookForUpdate() async {
    guard !demo else { return }
    await Updates.checkIfDue()
    availableUpdate = Updates.available
  }

  func checkForUpdatesNow() async {
    do {
      try await Updates.check()
      availableUpdate = Updates.available
      updateAnswer = availableUpdate.map { "Version \($0) is available. You have \(Updates.current)." } ?? "You have the newest version, \(Updates.current)."
    } catch {
      updateAnswer = "The newest version couldn’t be checked. Try again when you’re online."
    }
  }

  // MARK: Managing backups

  func moveToTrash(_ b: Backup) {
    do {
      try FileManager.default.trashItem(at: b.url, resultingItemURL: nil)
      Task { await reload() }
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func show(_ url: URL?) {
    if let url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
  }

  #if TESTING
  func demoState(working: Bool, backups: [Backup]) {
    if isBackingUp && !working { completedRuns += 1 }
    self.backups = backups
    isBackingUp = working
  }

  func loadDemo(_ backups: [Backup], ready: Bool, problem: String? = nil, blocked: Bool = false, update: String? = nil, asks: Bool = false) {
    demo = true
    updateChoice = asks ? nil : false
    availableUpdate = update
    notifyFailures = true
    notificationsBlocked = blocked
    scheduleProblem = problem
    schedule = Schedule()
    keep = Schedule.defaultKeep
    self.backups = backups
    access = ready ? .granted : .unknown
    folder = ready ? URL(fileURLWithPath: NSHomeDirectory() + "/Backups/Reminders") : nil
  }
  #endif
}
