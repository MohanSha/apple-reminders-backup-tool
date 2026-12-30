import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
  /// Sets the theme before the first window appears, so it never flashes the wrong one.
  func applicationWillFinishLaunching(_ notification: Notification) {
    Appearance.saved.apply()
    if MenuBar.startedAtLogin { NSApp.setActivationPolicy(.accessory) }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    AppModel.shared.start()
    if MenuBar.startedAtLogin {
      guard AppModel.shared.staysRunning else { return NSApp.terminate(nil) }
      for w in NSApp.windows where w.styleMask.contains(.titled) { w.close() }
    }
    #if TESTING
    if MenuBar.startedAtLogin { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { print("started at login, window: \(MenuBar.hasWindow)"); fflush(stdout) } }
    if CommandLine.arguments.contains("--open-menu") {
      func button(_ v: NSView) -> NSStatusBarButton? { v as? NSStatusBarButton ?? v.subviews.lazy.compactMap(button).first }
      DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { NSApp.windows.lazy.compactMap { $0.contentView.flatMap(button) }.first?.performClick(nil) }
    }
    #endif
    NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { _ in
      // The window still counts as open until this returns.
      DispatchQueue.main.async {
        if AppModel.shared.staysRunning && !MenuBar.hasWindow { NSApp.setActivationPolicy(.accessory) }
      }
    }
  }

  /// Opening the app from Finder while only its menu bar icon is showing.
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    NSApp.setActivationPolicy(.regular)
    #if TESTING
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { print("reopened, window: \(MenuBar.hasWindow)"); fflush(stdout) }
    #endif
    return true
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !AppModel.shared.staysRunning }
}

struct RemindersBackupApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  @State private var model = AppModel.shared

  var body: some Scene {
    Window("Reminders Backup", id: "main") {
      MainWindow().environment(model)
      #if TESTING
        .task { Demo.start(model) }
      #endif
    }
    .defaultSize(width: 1040, height: 680)
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("Back Up Now") { Task { await model.backUp() } }
          .keyboardShortcut("b", modifiers: [.command, .shift]).disabled(!model.canBackUp)
        Button("Restore…") { model.restoring = model.selectedBackup ?? model.latest }
          .keyboardShortcut("r").disabled(!model.isReady || model.latest == nil)
        Divider()
        Button("Show in Finder") { model.show(model.selectedBackup?.url ?? model.folder) }
          .keyboardShortcut("r", modifiers: [.command, .shift]).disabled(model.folder == nil)
        Button("Change Backup Folder…", action: model.chooseFolder)
      }
      CommandGroup(after: .appInfo) {
        Button("Check for Updates…") { Task { await model.checkForUpdatesNow() } }
      }
      CommandGroup(replacing: .help) {
        Link("Reminders Backup Help", destination: URL(string: "https://github.com/MohanSha/apple-reminders-backup-tool")!)
      }
      SidebarCommands()
      CommandGroup(after: .sidebar) {
        Picker("Appearance", selection: $model.appearance) {
          ForEach(Appearance.allCases) { Text($0.title).tag($0) }
        }
      }
    }
    Settings { SettingsView().environment(model) }
    MenuBarExtra(isInserted: $model.showsMenuBar) {
      MenuBarMenu().environment(model)
    } label: {
      Image(nsImage: MenuBar.icon(model.menuBarState)).accessibilityLabel(model.menuBarState.label)
    }
  }
}

/// A number you can type or step, kept within a range.
private struct NumberField: View {
  let title: String
  @Binding var value: Int
  let range: ClosedRange<Int>

  var body: some View {
    HStack(spacing: 4) {
      TextField(title, value: $value, format: .number.grouping(.never))
        .multilineTextAlignment(.trailing).textFieldStyle(.roundedBorder).frame(width: 52)
      Stepper(title, value: $value, in: range)
    }
    .labelsHidden()
    .onChange(of: value) { value = min(max(value, range.lowerBound), range.upperBound) }
  }
}

struct SettingsView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var model = model
    Form {
      Section {
        Picker("Appearance", selection: $model.appearance) {
          ForEach(Appearance.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
      }
      Section {
        LabeledContent("Backup folder") {
          HStack {
            Text(model.folder?.path(percentEncoded: false).abbreviatedPath ?? "Not chosen").lineLimit(1).truncationMode(.middle)
            Button("Change…", action: model.chooseFolder)
          }
        }
        Picker("Back up automatically", selection: $model.schedule.frequency) {
          ForEach(Schedule.Frequency.allCases) { Text($0.title).tag($0) }
        }
        if model.schedule.frequency == .custom {
          LabeledContent("Repeat every") {
            HStack {
              NumberField(title: "Repeat every", value: $model.schedule.count, range: 1...365)
              Picker("Unit", selection: $model.schedule.unit) {
                ForEach(Schedule.Unit.allCases) { Text($0.rawValue).tag($0) }
              }
              .labelsHidden().fixedSize()
            }
          }
        }
        if model.schedule.frequency != .off {
          Toggle(isOn: $model.notifyFailures) {
            Text("Notify me if a backup fails")
            if model.notifyFailures && model.notificationsBlocked { Text("Notifications are turned off for this app.") }
          }
          if model.notifyFailures && model.notificationsBlocked {
            LabeledContent("Allow notifications") {
              Link("Open System Settings…", destination: URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
            }
          }
        }
        Toggle(isOn: $model.showsMenuBar) {
          Text("Show in menu bar")
          Text("Shows that automatic backups are on, also when the window is closed.")
        }
        LabeledContent("Backups to keep") { NumberField(title: "Backups to keep", value: $model.keep, range: 1...999) }
      } footer: {
        Text("After each new backup, only the newest \(model.keep) are kept. Older ones are permanently deleted. Automatic backups run even when the app is closed, as long as your Mac is on and awake.")
          .multilineTextAlignment(.leading)
          .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
      }
      Section {
        Toggle("Include completed reminders", isOn: $model.includeCompleted)
        Toggle(isOn: $model.blankPasswords) {
          Text("Blank out passwords")
          Text("Hides values on lines such as “Password: …”. Backups aren’t encrypted, so other private details stay readable.")
        }
      }
      Section {
        Toggle(isOn: $model.checksForUpdates) {
          Text("Check for new versions")
          Text("Asks GitHub once a day. Sends nothing about your reminders.")
        }
      }
    }
    .formStyle(.grouped)
    .frame(width: 500)
    .fixedSize(horizontal: false, vertical: true)
  }
}

@main
enum Main {
  static func main() {
    if Scheduled.runIfAsked() { return }
    #if TESTING
    if Demo.runEngineTest() || Demo.runScheduleTest() || Demo.runAlertsTest() { return }
    #endif
    RemindersBackupApp.main()
  }
}
