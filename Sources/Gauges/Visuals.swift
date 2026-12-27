import SwiftUI

/// The graph styles each glance tab offers, first one by default. The window shows every
/// style at once: history styles as tracks, moment styles in its summary bar.
enum GraphStyle {
  static let options: [String: [(tag: String, title: String)]] = [
    "Agents": [("List", "List"), ("Timeline", "Timeline")],
    "CPU": [
      ("Heat", "Heat map"), ("Cores", "Cores"), ("Clusters", "Clusters"), ("Split", "User & System"),
    ],
    "Memory": [
      ("Used", "Used"), ("Pressure", "Pressure"), ("Composition", "Composition"), ("Swap", "Swap"),
    ],
    "Network": [("Throughput", "Throughput"), ("Links", "Links"), ("Processes", "Processes")],
    "Disk Space": [("Activity", "Activity"), ("Split", "Reads & Writes"), ("Folders", "Folders")],
  ]
}

/// Stacked layers, bottom first, shared by the glance panel and the window.
enum Layers {
  static func cpu(_ frames: [Reading], _ skin: InstrumentTheme) -> [Track.Layer] {
    // System is a lighter accent, so gray stays the GPU's color beside these tracks.
    [.init(frames.map(\.system), skin.trace.opacity(0.5)), .init(frames.map(\.user), skin.trace)]
  }
  static func power(_ frames: [Reading], _ skin: InstrumentTheme) -> [Track.Layer] {
    [
      .init(frames.map { $0.power?.sum(\.g) }, skin.secondary),
      .init(frames.map { $0.power?.sum(\.e) }, skin.efficiency),
      .init(frames.map { $0.power?.sum(\.p) }, skin.trace),
    ]
  }
  static func powerCeiling(_ frames: [Reading]) -> Double {
    max(2, frames.compactMap { $0.power?.measured }.max() ?? 0)
  }
  static func powerKeys(_ skin: InstrumentTheme) -> [LegendItem] {
    [
      LegendItem(CoreLevels.current.fast, skin.trace), LegendItem(CoreLevels.current.slow, skin.efficiency),
      LegendItem("GPU", skin.secondary),
    ]
  }
  static func memory(_ frames: [Reading], _ skin: InstrumentTheme) -> [Track.Layer] {
    [
      .init(frames.map(\.wired), skin.secondary),
      .init(frames.map(\.compressed), skin.trace.opacity(0.5)),
      .init(frames.map { max(0, $0.memory - $0.wired - $0.compressed) }, skin.trace),
    ]
  }
  static func memoryKeys(_ skin: InstrumentTheme) -> [LegendItem] {
    [.init("Active", skin.trace), .init("Wired", skin.secondary), .init("Compressed", skin.trace.opacity(0.5))]
  }
}

extension CoreBank {
  /// Clusters of one kind merge when a chip has more than three, so each row stays readable.
  static func clusters(_ banks: [CoreBank]) -> [CoreBank] {
    guard banks.count > 3 else { return banks }
    var kinds = [CoreBank]()
    for bank in banks {
      let kind = String(bank.title.split(separator: " ").first ?? "")
      if let i = kinds.firstIndex(where: { $0.title == kind }) {
        kinds[i] = CoreBank(title: kind, channel: nil, ids: kinds[i].ids + bank.ids)
      } else {
        kinds.append(CoreBank(title: kind, channel: nil, ids: bank.ids))
      }
    }
    return kinds
  }
}

/// A bank of cores in a heat map: a short label, such as E or P1, and the cores it holds.
struct HeatGroup {
  let label: String, ids: [Int]
  /// The chip's banks. A chip without bank data gets no groups.
  static func banks(_ cores: Int) -> [HeatGroup] {
    let banks = ChipHardware.current.groups(for: cores)
    guard banks.count > 1 else { return [] }
    return banks.map { HeatGroup(label: label($0.title), ids: $0.ids) }
  }
  /// A bank's short label: the first letter of its kind and its number, such as E or P1.
  static func label(_ title: String) -> String {
    let words = title.split(separator: " ")
    let number = words.count > 1 && Int(words[1]) != nil ? String(words[1]) : ""
    return String(words.first?.prefix(1) ?? "") + number
  }
}

extension LegendItem {
  /// The key for a heat map's shades.
  static func heat(_ color: Color) -> [LegendItem] {
    [
      LegendItem("Idle", color.opacity(HeatBand.opacity(0))),
      LegendItem("Light", color.opacity(HeatBand.opacity(20))),
      LegendItem("Moderate", color.opacity(HeatBand.opacity(45))),
      LegendItem("Busy", color.opacity(HeatBand.opacity(100))),
    ]
  }
}

/// Heat map shades in the four load bands its key names: idle, light, moderate and busy.
/// Light keeps a quiet cluster's small work visible.
enum HeatBand {
  static func opacity(_ load: Double) -> Double {
    switch load {
    case ..<10: 0.16
    case ..<30: 0.3
    case ..<62: 0.5
    default: 1
    }
  }
}

/// The heat map grid: square 3.5 pt blocks a point apart, and banks 3 pt apart.
enum HeatLayout {
  static let lane: CGFloat = 3.5, laneGap: CGFloat = 1, groupGap: CGFloat = 3, pad: CGFloat = 4
  /// The height that gives every core a full lane.
  static func height(_ cores: Int) -> CGFloat {
    let groups = max(1, HeatGroup.banks(cores).count)
    return 2 * pad + CGFloat(cores) * lane + CGFloat(max(0, cores - groups)) * laneGap
      + CGFloat(groups - 1) * groupGap
  }
}

/// One row of a grouped process list: an agent run with its whole process tree, or an app with
/// its helper processes, so one app or run never takes several rows.
struct ProcessGroup: Identifiable {
  let id: String, name: String, detail: String?, cpu: Double, resident: Double

  /// Chromium and Electron helpers carry their app's name before " Helper".
  static func app(_ name: String) -> String {
    name.range(of: " Helper").map { String(name[..<$0.lowerBound]) } ?? name
  }

  static func groups(_ r: Reading) -> [ProcessGroup] {
    let runs = r.runs ?? []
    let runPids = Set(runs.map(\.pid))
    var list = runs.map { run in
      ProcessGroup(
        id: "run-" + run.id, name: run.agent, detail: run.project, cpu: run.cpu,
        resident: run.resident)
    }
    var apps = [String: (cpu: Double, resident: Double, count: Int)]()
    for p in r.processes where !(p.run.map(runPids.contains) ?? false) {
      let total = apps[app(p.name)] ?? (0, 0, 0)
      apps[app(p.name)] = (total.cpu + p.cpu, total.resident + p.resident, total.count + 1)
    }
    list += apps.map { name, total in
      ProcessGroup(
        id: "app-" + name, name: name, detail: total.count > 1 ? "\(total.count) processes" : nil,
        cpu: total.cpu, resident: total.resident)
    }
    return list
  }
}

struct LegendItem {
  let title: String, color: Color
  init(_ title: String, _ color: Color) {
    self.title = title
    self.color = color
  }
}

/// A color key for a chart with more than one series.
struct LegendKey: View {
  let item: LegendItem
  var body: some View {
    HStack(spacing: 3) {
      RoundedRectangle(cornerRadius: 1.5).fill(item.color).frame(width: 8, height: 8)
      Text(item.title)
    }
  }
}

/// One bar per core at its load, grouped by cluster, like Activity Monitor's CPU Usage.
struct CoreBars: View {
  let reading: Reading, banks: [CoreBank], skin: InstrumentTheme
  var body: some View {
    GeometryReader { geo in
      let count = CGFloat(max(1, banks.reduce(0) { $0 + $1.ids.count }))
      let gap: CGFloat = 10
      let pitch = (geo.size.width - gap * CGFloat(max(0, banks.count - 1))) / count
      let barHeight = max(1, geo.size.height - 15)
      HStack(alignment: .top, spacing: gap) {
        ForEach(banks, id: \.title) { bank in
          VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .bottom, spacing: max(1, min(3, pitch * 0.2))) {
              ForEach(bank.ids, id: \.self) { id in
                let load = reading.cores.indices.contains(id) ? reading.cores[id] : 0
                ZStack(alignment: .bottom) {
                  RoundedRectangle(cornerRadius: 2).fill(skin.well)
                  RoundedRectangle(cornerRadius: 2).fill(skin.trace)
                    .frame(height: max(1, barHeight * min(100, max(0, load)) / 100))
                }
                .frame(height: barHeight)
                .help(String(format: "Core %02d · %.0f%%", id, load))
              }
            }
            Text(bank.title).font(.ui(.caption2)).foregroundStyle(.secondary).lineLimit(1)
              .minimumScaleFactor(0.8)
          }.frame(width: pitch * CGFloat(bank.ids.count))
        }
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      "Load per core. "
        + banks.map { bank in
          bank.title + " " + (bank.load(reading).map { String(format: "%.0f%%", $0) } ?? "—")
        }.joined(separator: ", "))
  }
}

/// Every core as a small tile with its number, its load now and its last minute, in one row per
/// cluster, like the chip meter at panel size. Each strip runs from 0 to 100%.
struct CoreTiles: View {
  let frames: [Reading], reading: Reading, banks: [CoreBank], skin: InstrumentTheme
  private let gap: CGFloat = 4, caption: CGFloat = 12

  var body: some View {
    let rows = ChipLayout(banks).rows
    let minute = ChipMinute(frames: frames, end: reading.date)
    let label: CGFloat = banks.count > 1 ? 18 : 0
    GeometryReader { geo in
      let count = CGFloat(max(1, rows.count))
      // Tiles fill the height the heat map sets, so this style leaves no empty band.
      let height = min(48, (geo.size.height - caption - gap * count) / count)
      let width = (geo.size.width - label - gap * 6) / 6
      VStack(alignment: .leading, spacing: gap) {
        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
          HStack(spacing: gap) {
            if label > 0 {
              Text(row.first ? HeatGroup.label(row.bank.title) : "")
                .font(.ui(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                .frame(width: label, alignment: .leading)
            }
            ForEach(row.ids, id: \.self) { id in
              tile(id, minute).frame(width: width, height: height)
            }
          }
        }
        HStack {
          Text("−60 s")
          Spacer()
          Text("Each core 0–100%")
          Spacer()
          Text("now")
        }.font(.ui(size: 9)).foregroundStyle(skin.muted).padding(.leading, label > 0 ? label + gap : 0)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      "Load per core. "
        + reading.cores.indices.map { String(format: "Core %02d %.0f%%", $0, reading.cores[$0]) }
        .joined(separator: ", "))
  }

  private func tile(_ id: Int, _ minute: ChipMinute) -> some View {
    let load = reading.cores.indices.contains(id) ? reading.cores[id] : 0
    // Idle cores step back, so the loaded ones stand out at a glance.
    let idle = load < 5
    return VStack(spacing: 1) {
      HStack(spacing: 0) {
        Text(String(format: "%02d", id)).font(.ui(size: 8)).foregroundStyle(skin.muted)
        Spacer(minLength: 1)
        Text(String(format: "%.0f%%", load)).font(.ui(size: 10, weight: idle ? .regular : .semibold))
          .foregroundStyle(idle ? skin.muted : skin.ink)
      }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 3)
      ChipStrip(
        values: minute.slots.map { r in r.flatMap { $0.cores.indices.contains(id) ? $0.cores[id] : nil } },
        skin: skin, gpu: false)
    }
    .padding(.top, 2)
    .background(skin.well, in: RoundedRectangle(cornerRadius: skin.radius))
    .help(String(format: "Core %02d · %.0f%% now", id, load))
  }
}

/// One bar split into parts, like the storage bar in System Settings, with an optional key.
struct StackBar: View {
  struct Part: Identifiable {
    var id: String { title }
    let title: String, value: Double, color: Color
  }
  let parts: [Part]
  var height: CGFloat = 14
  var key = true

  var body: some View {
    let total = max(1, parts.reduce(0) { $0 + $1.value })
    VStack(alignment: .leading, spacing: 6) {
      GeometryReader { geo in
        HStack(spacing: 1) {
          ForEach(parts) { part in
            Rectangle().fill(part.color)
              .frame(width: max(0, geo.size.width * CGFloat(part.value / total) - 1))
              .help(part.title + " · " + bytes(part.value))
          }
        }
      }
      .frame(height: height)
      .background(Color(nsColor: .controlBackgroundColor))
      .clipShape(RoundedRectangle(cornerRadius: 4))
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(parts.map { $0.title + " " + bytes($0.value) }.joined(separator: ", "))
      if key {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 2) {
          ForEach(Array(stride(from: 0, to: parts.count, by: 2)), id: \.self) { i in
            GridRow {
              keyCell(parts[i])
              if i + 1 < parts.count { keyCell(parts[i + 1]) }
            }
          }
        }.font(.ui(.caption))
      }
    }
  }

  private func keyCell(_ part: Part) -> some View {
    HStack(spacing: 4) {
      RoundedRectangle(cornerRadius: 1.5).fill(part.color).frame(width: 8, height: 8)
        .overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(.secondary.opacity(0.4), lineWidth: 0.5))
      Text(part.title).lineLimit(1)
      Spacer(minLength: 4)
      Text(bytes(part.value)).monospacedDigit().foregroundStyle(.secondary)
    }
  }

  /// The startup disk: the largest folders of the last scan, everything else used, and free.
  static func disk(capacity: Double, free: Double, folders: [FolderSize], color: Color) -> [Part] {
    let shades = [1, 0.78, 0.6, 0.45, 0.32]
    var parts = folders.prefix(5).enumerated().map { i, folder in
      Part(title: folder.name, value: Double(folder.allocated), color: color.opacity(shades[i]))
    }
    let named = parts.reduce(0) { $0 + $1.value }
    parts.append(
      Part(
        title: folders.isEmpty ? "Used" : "Everything else",
        value: max(0, capacity - free - named),
        color: folders.isEmpty ? color : Color(nsColor: .systemGray)))
    parts.append(Part(title: "Free", value: free, color: .clear))
    return parts
  }
}
