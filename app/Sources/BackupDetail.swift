import SwiftUI

struct BackupDetail: View {
  let backup: Backup
  @Environment(AppModel.self) private var model
  @State private var search = ""
  @State private var picked: Picked?
  @State private var isRestoring = false
  @State private var result: String?

  private struct Picked { let reminder: ReminderRecord, list: ListRecord }

  private var lists: [ListRecord] { backup.document.lists }

  var body: some View {
    @Bindable var model = model
    HSplitView {
      List(selection: $model.selectedList) {
        ForEach(lists) { l in
          HStack(spacing: 9) {
            Circle().fill(l.tint.gradient).frame(width: 10, height: 10).accessibilityHidden(true)
            Text(l.name).lineLimit(1)
            Spacer()
            Text(l.reminders.count, format: .number).monospacedDigit().foregroundStyle(.secondary)
          }
          .tag(l.id)
        }
      }
      .frame(minWidth: 180, idealWidth: 220, maxWidth: 300)
      reminders.frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
    }
    .searchable(text: $search, prompt: "Search this backup")
    .navigationTitle(backup.date.formatted(date: .abbreviated, time: .shortened))
    .navigationSubtitle(subtitle)
    .onAppear {
      if !lists.contains(where: { $0.id == model.selectedList }) { model.selectedList = (lists.first { !$0.reminders.isEmpty } ?? lists.first)?.id }
    }
  }

  private func restore(_ p: Picked) async {
    guard !model.demo else { result = "“\(p.reminder.title)” is back in “\(p.list.name)”."; return }
    isRestoring = true
    defer { isRestoring = false }
    do {
      // The whole list goes along, so genuine duplicates are counted correctly.
      let list = lists.first { $0.id == p.list.id } ?? p.list
      let added = try await model.engine.restore(p.reminder, in: list, from: backup.document)
      result = added ? "“\(p.reminder.title)” is back in “\(list.name)”." : "“\(p.reminder.title)” is already in Reminders, so nothing was added."
    } catch {
      result = error.localizedDescription
    }
  }

  private var subtitle: String {
    let done = backup.document.completedCount
    return "\(backup.openCount.formatted()) open" + (done > 0 ? ", \(done.formatted()) completed" : "")
  }

  /// Searching looks through every list.
  private var sections: [ListRecord] {
    guard !search.isEmpty else { return lists.filter { $0.id == model.selectedList } }
    return lists.compactMap { l in
      var l = l
      l.reminders = l.reminders.filter { $0.title.localizedStandardContains(search) || ($0.notes ?? "").localizedStandardContains(search) }
      return l.reminders.isEmpty ? nil : l
    }
  }

  @ViewBuilder private var reminders: some View {
    let sections = sections
    if sections.allSatisfy(\.reminders.isEmpty) {
      if search.isEmpty {
        ContentUnavailableView("No Reminders", systemImage: "checklist", description: Text("This list had nothing open when it was backed up."))
      } else {
        ContentUnavailableView.search(text: search)
      }
    } else {
      List {
        ForEach(sections) { l in
          Section {
            ForEach(l.reminders) { r in
              ReminderRow(reminder: r, tint: l.tint) { picked = Picked(reminder: r, list: l) }.disabled(isRestoring)
            }
          } header: {
            Text(l.name).font(.title2.bold()).foregroundStyle(.primary).padding(.vertical, 6)
          }
        }
      }
      .listStyle(.inset)
      .confirmationDialog(
        "Restore “\(picked?.reminder.title ?? "")”?", isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } }), presenting: picked
      ) { p in
        Button("Restore") { Task { await restore(p) } }
      } message: { p in
        Text("It’s added back to “\(p.list.name)”. Nothing else changes.")
      }
      .alert(result ?? "", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } })) { Button("OK") {} }
    }
  }
}

private struct ReminderRow: View {
  let reminder: ReminderRecord
  let tint: Color
  let restore: () -> Void
  @State private var isHovered = false

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      Image(systemName: reminder.completed ? "checkmark.circle.fill" : "circle")
        .foregroundStyle(tint).accessibilityLabel(reminder.completed ? "Completed" : "Open")
      VStack(alignment: .leading, spacing: 3) {
        Text(reminder.title).foregroundStyle(reminder.completed ? .secondary : .primary)
        if let notes = reminder.notes, !notes.isEmpty {
          Text(notes).font(.callout).foregroundStyle(.secondary).lineLimit(2)
        }
        if !details.isEmpty {
          // One line where it fits. Otherwise stacked, so a time is never cut off.
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { detailLabels }
            VStack(alignment: .leading, spacing: 3) { detailLabels }
          }
          .font(.callout).foregroundStyle(.secondary).labelStyle(CompactLabel())
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    // Laid over the row, so it takes no room from the text while hidden.
    .overlay(alignment: .topTrailing) { Button("Restore…", action: restore).controlSize(.small).opacity(isHovered ? 1 : 0) }
    .contentShape(.rect)
    .onHover { isHovered = $0 }
    #if TESTING
    .onAppear {
      guard reminder.title == "Renew home insurance" else { return }
      if Demo.args.contains("hover") { isHovered = true }
      if Demo.args.contains("pick") || Demo.args.contains("picked"), !Demo.didPick {
        Demo.didPick = true
        restore()
      }
    }
    #endif
    .contextMenu { Button("Restore This Reminder…", action: restore) }
    .padding(.vertical, 5)
    .textSelection(.enabled)
    .accessibilityElement(children: .combine)
    .accessibilityAction(named: "Restore", restore)
  }

  private var detailLabels: some View {
    ForEach(details, id: \.text) { Label($0.text, systemImage: $0.icon) }
  }

  private var details: [(text: String, icon: String)] {
    var d: [(text: String, icon: String)] = []
    if let x = reminder.dueText { d.append((x, "calendar")) }
    if let x = reminder.repeatText { d.append((x, "repeat")) }
    if let x = reminder.priorityText { d.append((x, "exclamationmark")) }
    if let x = reminder.alarms.lazy.compactMap(\.location).first { d.append((x.isEmpty ? "Location" : x, "location")) }
    return d
  }
}

private struct CompactLabel: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 4) { configuration.icon.imageScale(.small); configuration.title }.lineLimit(1)
  }
}
