import SwiftUI

/// Sets the theme before the first window appears, so it never flashes the wrong one.
final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationWillFinishLaunching(_ notification: Notification) { Appearance.saved.apply() }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct RemindersBackupApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  @State private var model = AppModel()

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
        Picker("Keep", selection: $model.keep) {
          Text("All backups").tag(0)
          Divider()
          ForEach([5, 12, 30], id: \.self) { Text("Newest \($0)").tag($0) }
        }
      } footer: {
        Text(model.keep == 0 ? "Older backups are never deleted." : "Older backups are permanently deleted after each new backup.")
          .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
      }
      Section {
        Toggle("Include completed reminders", isOn: $model.includeCompleted)
        Toggle(isOn: $model.blankPasswords) {
          Text("Blank out passwords")
          Text("Hides values on lines such as “Password: …”. Backups aren’t encrypted, so other private details stay readable.")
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
    #if TESTING
    if Demo.runEngineTest() { return }
    #endif
    RemindersBackupApp.main()
  }
}
