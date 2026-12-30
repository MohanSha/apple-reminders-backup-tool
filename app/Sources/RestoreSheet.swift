import SwiftUI

struct RestoreSheet: View {
  let backup: Backup
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss

  @State private var separate = false
  @State private var openOnly = true
  @State private var rows: [RestoreRow]?
  @State private var chosen: Set<String> = []
  @State private var isRestoring = false
  @State private var isConfirming = false
  @State private var added: Int?
  @State private var problem: String?

  private struct Options: Equatable { var separate: Bool; var openOnly: Bool }
  private var total: Int { (rows ?? []).reduce(0) { $0 + (chosen.contains($1.id) ? $1.toAdd : 0) } }

  var body: some View {
    VStack(spacing: 0) {
      if let added { finished(added) } else { chooser }
    }
    .frame(width: 520, height: 580)
    .interactiveDismissDisabled(isRestoring)
  }

  private var chooser: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 16) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Restore from \(backup.date.formatted(date: .long, time: .omitted))").font(.title2.bold())
          Text("Restoring only adds what’s missing. Your current reminders aren’t changed.").foregroundStyle(.secondary)
        }
        Picker("Restore to", selection: $separate) {
          Text("Your current lists").tag(false)
          Text("New lists, with “(Restored)” in the name").tag(true)
        }
        .pickerStyle(.radioGroup)
        if backup.document.completedCount > 0 {
          Toggle("Include \(backup.document.completedCount) completed reminders", isOn: Binding(get: { !openOnly }, set: { openOnly = !$0 }))
        }
      }
      .padding(24)
      Divider()
      content.frame(maxWidth: .infinity, maxHeight: .infinity)
      Divider()
      HStack {
        if let rows, rows.contains(where: { $0.toAdd > 0 }) {
          let all = Set(rows.filter { $0.toAdd > 0 }.map(\.id))
          Button(chosen == all ? "Select None" : "Select All") { chosen = chosen == all ? [] : all }
        }
        Spacer()
        Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction).disabled(isRestoring)
        Button(isRestoring ? "Restoring…" : total == 0 ? "Restore" : "Restore \(total.formatted()) Reminder\(total == 1 ? "" : "s")…") { isConfirming = true }
          .keyboardShortcut(.defaultAction)
          .disabled(total == 0 || isRestoring)
          .confirmationDialog("Add \(total.formatted()) reminder\(total == 1 ? "" : "s") to Reminders?", isPresented: $isConfirming) {
            Button("Add to Reminders") { Task { await restore() } }
          } message: {
            Text("They’ll sync to your other devices. To undo this, you’d delete them in Reminders.")
          }
      }
      .controlSize(.large)
      .padding(16)
    }
    .disabled(isRestoring)
    .task(id: Options(separate: separate, openOnly: openOnly)) { await load() }
  }

  @ViewBuilder private var content: some View {
    if let problem {
      ContentUnavailableView("Can’t Restore", systemImage: "exclamationmark.triangle", description: Text(problem))
    } else if let rows {
      if rows.allSatisfy({ $0.toAdd == 0 }) {
        ContentUnavailableView("Nothing to Restore", systemImage: "checkmark.circle", description: Text("Everything in this backup is already in Reminders."))
      } else {
        List(rows.filter { $0.toAdd > 0 }) { row in
          Toggle(isOn: Binding(get: { chosen.contains(row.id) }, set: { if $0 { chosen.insert(row.id) } else { chosen.remove(row.id) } })) {
            HStack(spacing: 9) {
              Circle().fill(Color(hex: row.color).gradient).frame(width: 10, height: 10)
              Text(row.name).lineLimit(1)
              Spacer()
              Text(row.createsList ? "\(row.toAdd) in a new list" : "\(row.toAdd) to add").monospacedDigit().foregroundStyle(.secondary)
            }
          }
          .padding(.vertical, 3)
        }
      }
    } else {
      ProgressView("Comparing with Reminders…")
    }
  }

  private func finished(_ n: Int) -> some View {
    VStack(spacing: 14) {
      Image(systemName: "checkmark.circle.fill").font(.system(size: 60)).foregroundStyle(.green).accessibilityHidden(true)
      Text("Restored \(n.formatted()) Reminder\(n == 1 ? "" : "s")").font(.title.bold())
      HStack {
        Button("Open Reminders") {
          if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") { NSWorkspace.shared.open(url) }
          dismiss()
        }
        Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
      }
      .controlSize(.large).padding(.top, 8)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func load() async {
    rows = nil
    problem = nil
    #if TESTING
    if model.demo {
      rows = Demo.rows(backup)
      chosen = Set(rows!.filter { $0.toAdd > 0 }.map(\.id))
      if DemoMedia.showRestored { added = total }
      return
    }
    #endif
    do {
      let r = try await model.engine.preview(backup.document, separate: separate, openOnly: openOnly)
      guard !Task.isCancelled else { return }
      rows = r
      chosen = Set(r.filter { $0.toAdd > 0 }.map(\.id))
    } catch {
      if !Task.isCancelled { problem = error.localizedDescription }
    }
  }

  private func restore() async {
    guard !model.demo else { added = total; return }
    isRestoring = true
    defer { isRestoring = false }
    do {
      added = try await model.engine.restore(backup.document, only: chosen, separate: separate, openOnly: openOnly)
    } catch {
      problem = error.localizedDescription
    }
  }
}
