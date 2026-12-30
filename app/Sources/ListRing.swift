import SwiftUI

/// The app's signature: a ring made of the user's own list colors, sized by open reminders.
struct ListRing: View {
  let lists: [ListRecord]
  var highlighted: String?
  var isWorking = false
  var runs = 0

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var fill = 1.0

  private let width = 22.0

  var body: some View {
    ZStack {
      Circle().strokeBorder(.quaternary.opacity(0.6), lineWidth: width)
      ZStack {
        ForEach(RingSlice.slices(lists)) { s in
          Circle()
            .inset(by: width / 2)
            .trim(from: s.from, to: s.to)
            .stroke(s.color.gradient, style: StrokeStyle(lineWidth: width, lineCap: .butt))
            .opacity(highlighted == nil || highlighted == s.id ? 1 : 0.18)
        }
      }
      .mask {
        Circle().inset(by: width / 2).trim(from: 0, to: fill).stroke(style: StrokeStyle(lineWidth: width + 2))
      }
      .rotationEffect(.degrees(-90))
      center
    }
    .animation(.easeOut(duration: 0.15), value: highlighted)
    .onChange(of: isWorking) { _, working in
      if working { withAnimation(reduceMotion ? nil : .easeIn(duration: 0.25)) { fill = 0 } }
      else { withAnimation(reduceMotion ? nil : .smooth(duration: 1.1)) { fill = 1 } }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(lists.isEmpty ? "No backup yet" : "\(lists.reduce(0) { $0 + $1.openCount }) open reminders across \(lists.filter { $0.openCount > 0 }.count) lists")
  }

  @ViewBuilder private var center: some View {
    if let l = lists.first(where: { $0.id == highlighted }) {
      VStack(spacing: 2) {
        Text(l.openCount, format: .number).font(.largeTitle.bold()).monospacedDigit()
        Text(l.name).font(.callout).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.center)
      }
      .padding(width + 18)
    } else {
      Image(systemName: isWorking ? "arrow.down" : lists.isEmpty ? "tray.and.arrow.down" : "checkmark")
        .font(.system(size: 52, weight: .semibold))
        .foregroundStyle(lists.isEmpty ? .tertiary : .primary)
        .contentTransition(.symbolEffect(.replace))
        .symbolEffect(.bounce, value: reduceMotion ? 0 : runs)
    }
  }
}

struct RingSlice: Identifiable {
  let id: String
  let color: Color
  let from: Double
  let to: Double

  static func slices(_ lists: [ListRecord]) -> [RingSlice] {
    let used = lists.filter { $0.openCount > 0 }
    guard !used.isEmpty else { return [] }
    let gap = used.count > 1 ? 0.004 : 0
    // Small lists get a minimum size, so every list can be seen.
    let sizes = used.map { max(Double($0.openCount), Double(used.reduce(0) { $0 + $1.openCount }) * 0.008) }
    let total = sizes.reduce(0, +)
    var at = 0.0
    return zip(used, sizes).map { l, s in
      let next = at + s / total
      defer { at = next }
      return RingSlice(id: l.id, color: l.tint, from: at + gap / 2, to: max(at + gap / 2, next - gap / 2))
    }
  }
}

/// The ring, unrolled. Marks each backup in the sidebar.
struct ListRibbon: View {
  let lists: [ListRecord]

  var body: some View {
    let slices = RingSlice.slices(lists)
    Canvas { context, size in
      for s in slices {
        let rect = CGRect(x: s.from * size.width, y: 0, width: max(0.5, (s.to - s.from) * size.width), height: size.height)
        context.fill(Path(rect), with: .color(s.color))
      }
    }
    .frame(height: 4)
    .clipShape(.capsule)
    .accessibilityHidden(true)
  }
}
