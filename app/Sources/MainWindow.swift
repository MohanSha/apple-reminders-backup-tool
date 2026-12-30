import SwiftUI

struct MainWindow: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var model = model
    Group {
      if model.isReady { SplitContent() } else { WelcomeView() }
    }
    .frame(minWidth: 820, minHeight: 540)
    .task { await model.reload() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      Task { await model.reload() }
    }
    .onReceive(DistributedNotificationCenter.default().publisher(for: Scheduled.finished).receive(on: RunLoop.main)) { _ in
      Task { await model.reload() }
    }
    .sheet(item: $model.restoring) { RestoreSheet(backup: $0) }
    .alert("Backup Problem", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
      Button("Close", role: .cancel) {}
    } message: {
      Text(model.errorMessage ?? "")
    }
    .alert(model.updateAnswer ?? "", isPresented: Binding(get: { model.updateAnswer != nil }, set: { if !$0 { model.updateAnswer = nil } })) {
      if model.availableUpdate != nil { Link("See What’s New…", destination: Updates.page) }
      Button("OK", role: .cancel) {}
    }
    .alert("This backup is much smaller than your last one", isPresented: Binding(get: { model.smallBackup != nil }, set: { if !$0 { model.smallBackup = nil } })) {
      Button("Don’t Save", role: .cancel) {}
      Button("Save Anyway") { Task { await model.confirmSmallBackup() } }
    } message: {
      Text("It has \(model.smallBackup?.document.openCount ?? 0) open reminders. The last one had \(model.smallBackup?.before ?? 0). Reminders may still be syncing.")
    }
  }
}

private struct SplitContent: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var model = model
    NavigationSplitView {
      List(selection: $model.selection) {
        Label { Text("Overview") } icon: { Image(systemName: "circle.dotted.circle").foregroundStyle(.primary) }
          .tag(AppModel.Selection.overview)
        if !model.backups.isEmpty {
          Section("Backups") {
            ForEach(model.backups) { b in
              BackupRow(backup: b)
                .tag(AppModel.Selection.backup(b.id))
                .contextMenu {
                  Button("Restore…") { model.restoring = b }
                  Button("Show in Finder") { model.show(b.url) }
                  Divider()
                  Button("Move to Trash", role: .destructive) { model.moveToTrash(b) }
                }
            }
          }
        }
      }
      .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
    } detail: {
      if let b = model.selectedBackup { BackupDetail(backup: b).id(b.id) } else { OverviewView() }
    }
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        if let b = model.selectedBackup {
          Button("Restore…", systemImage: "arrow.counterclockwise") { model.restoring = b }
            .labelStyle(.titleAndIcon)
            .help("Choose what to restore from this backup")
        }
      }
    }
  }
}

private struct BackupRow: View {
  let backup: Backup

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(alignment: .firstTextBaseline) {
        Text(backup.date, format: .dateTime.day().month(.abbreviated).year())
        Spacer()
        Text(backup.openCount, format: .number).monospacedDigit().foregroundStyle(.secondary)
      }
      ListRibbon(lists: backup.document.lists)
    }
    .padding(.vertical, 4)
    .help(backup.date.formatted(date: .complete, time: .shortened))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Backup from \(backup.date.formatted(date: .long, time: .shortened)), \(backup.openCount) open reminders")
  }
}

struct WelcomeView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    VStack(spacing: 28) {
      Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 128, height: 128).padding(.bottom, -16).accessibilityHidden(true)
      VStack(spacing: 8) {
        Text("Keep Your Reminders Safe").font(.largeTitle.bold())
        Text("Back up to a folder you choose. This app never uploads anything.")
          .font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
      }
      VStack(spacing: 0) {
        step(
          "Choose a Backup Folder", model.folder?.path(percentEncoded: false).abbreviatedPath ?? "Any folder, or an external drive",
          icon: "folder", done: model.folder != nil, button: "Choose…", action: model.chooseFolder)
        Divider().padding(.leading, 52)
        step(
          "Allow Access to Reminders",
          model.access == .denied ? "Turn on Reminders Backup in System Settings" : "To read your lists, and add back what you restore",
          icon: "checklist", done: model.access == .granted, button: model.access == .denied ? "Open Settings" : "Allow…"
        ) { Task { await model.requestAccess() } }
      }
      .background(.background.secondary, in: .rect(cornerRadius: 12))
      .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator) }
      .frame(width: 460)
      Text("Then it backs up every week, keeps the newest 10 backups, and tells you if one fails.\nYou can change this in Settings.")
        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
    }
    .padding(40)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func step(_ title: String, _ detail: String, icon: String, done: Bool, button: String, action: @escaping () -> Void) -> some View {
    HStack(spacing: 14) {
      Image(systemName: done ? "checkmark.circle.fill" : icon)
        .font(.title2).foregroundStyle(done ? AnyShapeStyle(.green) : AnyShapeStyle(.tint)).frame(width: 26)
        .contentTransition(.symbolEffect(.replace))
        .accessibilityLabel(done ? "Done" : "To do")
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.headline)
        Text(detail).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
      }
      Spacer()
      if !done { Button(button, action: action).controlSize(.large) }
    }
    .padding(14)
  }
}

extension String {
  var abbreviatedPath: String { (self as NSString).abbreviatingWithTildeInPath }
}
