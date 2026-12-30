import ServiceManagement
import SwiftUI

struct OverviewView: View {
  @Environment(AppModel.self) private var model
  @State private var hovered: String?

  private var lists: [ListRecord] {
    (model.latest?.document.lists ?? []).filter { $0.openCount > 0 }.sorted { $0.openCount > $1.openCount }
  }

  var body: some View {
    let lists = lists
    ScrollView {
      VStack(alignment: .leading, spacing: 36) {
        HStack(spacing: 44) {
          ListRing(lists: lists, highlighted: hovered, isWorking: model.isBackingUp, runs: model.completedRuns)
            .frame(width: 216, height: 216)
          status
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if !lists.isEmpty {
          VStack(alignment: .leading, spacing: 10) {
            Text("In This Backup").font(.title3.bold())
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 8)], alignment: .leading, spacing: 2) {
              ForEach(lists) { l in
                ListTile(list: l, hovered: $hovered) {
                  model.selectedList = l.id
                  model.selection = model.latest.map { .backup($0.id) }
                }
              }
            }
            .padding(.horizontal, -10)
          }
        }
      }
      .padding(36)
      .frame(maxWidth: 980, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .navigationTitle("Overview")
  }

  private var status: some View {
    VStack(alignment: .leading, spacing: 18) {
      VStack(alignment: .leading, spacing: 6) {
        Text(headline).font(.largeTitle.bold()).fixedSize(horizontal: false, vertical: true)
        Text(detail).font(.title3).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Button { Task { await model.backUp() } } label: {
        Text(model.isBackingUp ? "Backing Up…" : "Back Up Now").frame(minWidth: 130)
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.extraLarge)
      .disabled(!model.canBackUp)
      HStack(spacing: 6) {
        Image(systemName: model.folderMissing ? "exclamationmark.triangle" : "folder").foregroundStyle(.secondary).accessibilityHidden(true)
        Button(model.folder?.lastPathComponent ?? "") { model.show(model.folder) }
          .buttonStyle(.link).help("Show \(model.folder?.path(percentEncoded: false).abbreviatedPath ?? "") in Finder").disabled(model.folderMissing)
        Button("Change…", action: model.chooseFolder).controlSize(.small)
      }
      scheduleStatus
      updateStatus
    }
  }

  @ViewBuilder private var scheduleStatus: some View {
    if model.scheduleNeedsApproval {
      HStack(spacing: 6) {
        Label("Automatic backups need your approval.", systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }.controlSize(.small)
      }
    } else if let problem = model.scheduleProblem {
      Label("Automatic backup didn’t run. \(problem)", systemImage: "exclamationmark.triangle")
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    } else if model.schedule.frequency == .off {
      Label("Automatic backups are off", systemImage: "clock").foregroundStyle(.secondary)
    } else if let next = model.nextBackup {
      Label("Next backup: \(next <= .now ? "within an hour" : next.formatted(date: .abbreviated, time: .omitted))", systemImage: "clock").foregroundStyle(.secondary)
    }
  }

  @ViewBuilder private var updateStatus: some View {
    if let version = model.availableUpdate {
      HStack(spacing: 6) {
        Label("Version \(version) is available.", systemImage: "arrow.down.circle").foregroundStyle(.secondary)
        Link("See What’s New…", destination: Updates.page)
      }
    } else if model.updateChoice == nil, model.latest != nil {
      VStack(alignment: .leading, spacing: 8) {
        Text("Want to know when a new version is out? The app would ask GitHub once a day. It sends nothing about your reminders.")
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        HStack {
          Button("Tell Me") { model.updateChoice = true }
          Button("No Thanks") { model.updateChoice = false }
        }
        .controlSize(.small)
      }
    }
  }

  private var headline: String {
    if model.folderMissing { return "Backup Folder Not Found" }
    guard let date = model.latest?.date else { return "Ready for Your First Backup" }
    if Calendar.current.isDateInToday(date) { return "Backed Up Today" }
    if Calendar.current.isDateInYesterday(date) { return "Backed Up Yesterday" }
    return "Last Backed Up \(date.formatted(.relative(presentation: .numeric)))"
  }

  private var detail: String {
    if model.folderMissing { return "Connect the drive it’s on, or choose another folder." }
    guard let b = model.latest else { return "Every list, with due dates, notes and repeat schedules." }
    let open = b.openCount.formatted(), n = b.document.lists.count.formatted()
    let time = b.date.formatted(date: .omitted, time: .shortened)
    return "\(open) open reminders in \(n) lists, saved at \(time) and ready to restore."
  }
}

private struct ListTile: View {
  let list: ListRecord
  @Binding var hovered: String?
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 9) {
        Circle().fill(list.tint.gradient).frame(width: 10, height: 10)
        Text(list.name).lineLimit(1)
        Spacer(minLength: 8)
        Text(list.openCount, format: .number).monospacedDigit().foregroundStyle(.secondary)
      }
      .padding(.horizontal, 10).padding(.vertical, 7)
      .background(hovered == list.id ? AnyShapeStyle(.quaternary.opacity(0.7)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 7))
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .onHover { inside in
      if inside { hovered = list.id } else if hovered == list.id { hovered = nil }
    }
    .accessibilityLabel("\(list.name), \(list.openCount) open reminders")
    .accessibilityHint("Shows this list in the backup")
  }
}
