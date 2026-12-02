import IOKit
import SwiftUI

struct CoreBank {
  let title: String, channel: String?, ids: [Int]
}

struct ChipHardware {
  static let current = ChipHardware()
  let name: String
  let gpuCores: Int?
  private var banks = [CoreBank]()

  init() {
    var brand = [CChar](repeating: 0, count: 128)
    var size = brand.count
    name =
      sysctlbyname("machdep.cpu.brand_string", &brand, &size, nil, 0) == 0
      ? String(cString: brand) : "CPU"
    func property(_ node: io_registry_entry_t, _ key: String) -> AnyObject? {
      IORegistryEntryCreateCFProperty(node, key as CFString, nil, 0)?.takeRetainedValue()
    }
    let gpu = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
    gpuCores = gpu == 0 ? nil : (property(gpu, "gpu-core-count") as? NSNumber)?.intValue
    if gpu != 0 { IOObjectRelease(gpu) }
    let root = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
    guard root != 0 else { return }
    defer { IOObjectRelease(root) }
    var iterator: io_iterator_t = 0
    guard IORegistryEntryGetChildIterator(root, kIODeviceTreePlane, &iterator) == KERN_SUCCESS
    else { return }
    defer { IOObjectRelease(iterator) }
    var groups = [Int: (type: String, ids: [Int])]()
    var dies = Set<Data>()
    while true {
      let cpu = IOIteratorNext(iterator)
      if cpu == 0 { break }
      defer { IOObjectRelease(cpu) }
      guard let index = property(cpu, "logical-cpu-id") as? Int,
        let cluster = property(cpu, "logical-cluster-id") as? Int,
        let data = property(cpu, "cluster-type") as? Data,
        let type = String(bytes: data.prefix(while: { $0 != 0 }), encoding: .ascii)
      else { continue }
      groups[cluster, default: (type, [])].ids.append(index)
      if let die = property(cpu, "die-id") as? Data { dies.insert(die) }
    }
    var ordinals = [String: Int]()
    for group in groups.keys.sorted() {
      let (type, ids) = groups[group]!
      let ordinal = ordinals[type, default: 0]
      ordinals[type] = ordinal + 1
      let title = ["E": "Efficiency", "P": "Performance", "S": "Super"][type] ?? "Cluster"
      let prefix = type + "CPU"
      banks.append(
        CoreBank(
          title: title
            + (groups.values.filter { $0.type == type }.count > 1 ? " " + String(ordinal + 1) : ""),
          channel: dies.count == 1 ? prefix + (ordinal == 0 ? "" : String(ordinal)) : nil,
          ids: ids.sorted()))
    }
  }

  func groups(for count: Int) -> [CoreBank] {
    if banks.flatMap(\.ids).sorted() == Array(0..<count) { return banks }
    return [CoreBank(title: "Logical cores", channel: nil, ids: Array(0..<count))]
  }
}

extension CoreBank {
  func clock(_ r: Reading) -> String {
    guard let channel, let mhz = r.clusterMHz?[channel] else { return "—" }
    return String(format: "%.2f GHz", mhz / 1000)
  }
  static let clockHelp = "Average clock while this cluster was active during the last sample."
}

struct ChipLayout {
  struct Row {
    let bank: CoreBank, ids: [Int], first: Bool
  }
  let rows: [Row]
  init(_ banks: [CoreBank]) {
    var result = [Row]()
    for bank in banks {
      for start in stride(from: 0, to: bank.ids.count, by: 6) {
        result.append(
          Row(bank: bank, ids: Array(bank.ids.dropFirst(start).prefix(6)), first: start == 0))
      }
    }
    rows = result
  }
}

struct CPUCoreGrid: View {
  let reading: Reading, skin: InstrumentTheme
  private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 6)

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if reading.cores.isEmpty {
        Text("Per-core readings unavailable").foregroundStyle(skin.muted)
      }
      ForEach(ChipHardware.current.groups(for: reading.cores.count).filter { !$0.ids.isEmpty }, id: \.title) { bank in
        let clock = bank.clock(reading)
        HStack {
          Text(bank.title).fontWeight(.semibold)
          Spacer()
          if clock != "—" {
            Text(clock).monospacedDigit().help(CoreBank.clockHelp)
          }
        }.font(.caption).foregroundStyle(skin.muted)
        LazyVGrid(columns: columns, spacing: 5) {
          ForEach(bank.ids, id: \.self) { id in
            let load = reading.cores[id]
            VStack(spacing: 4) {
              HStack(spacing: 2) {
                Text(String(format: "%02d", id)).foregroundStyle(skin.muted)
                Spacer(minLength: 0)
                Text(pct(load)).fontWeight(.semibold)
              }
              GeometryReader { geometry in
                Rectangle().fill(skin.trace)
                  .frame(width: geometry.size.width * min(100, max(0, load)) / 100)
              }.frame(height: 3).background(skin.rule)
            }
            .font(.system(size: 10, design: .monospaced))
            .padding(5)
            .background(skin.well, in: RoundedRectangle(cornerRadius: skin.radius))
            .accessibilityRepresentation {
              Text("CPU core \(id), \(pct(load))")
            }
          }
        }
      }
    }.foregroundStyle(skin.ink)
  }
}

struct GPUReadout: View {
  let load: Double?, skin: InstrumentTheme

  var body: some View {
    HStack(spacing: 6) {
      Text("GPU").fontWeight(.semibold).foregroundStyle(skin.secondary)
      if let cores = ChipHardware.current.gpuCores, cores > 0 {
        Text("\(cores) cores").foregroundStyle(skin.muted)
      }
      Spacer()
      Text(load == nil ? "Load unavailable" : "Overall load").foregroundStyle(skin.muted)
      if let load { Text(pct(load)).monospacedDigit().fontWeight(.semibold) }
    }.foregroundStyle(skin.ink).accessibilityElement(children: .combine)
  }
}

struct ChipMinute {
  let slots: [Reading?]
  let missingSeconds: Int?
  init(frames: [Reading], end: Date) {
    var result = [Reading?](repeating: nil, count: 30)
    var missing: Int?
    var newer: Reading?
    for frame in frames.reversed() where frame.date <= end {
      let age = end.timeIntervalSince(frame.date)
      if let newer, missing == nil {
        let skipped = Int((newer.date.timeIntervalSince(frame.date) / 2).rounded()) - 1
        if skipped >= 3 { missing = skipped * 2 }
      }
      let i = 29 - Int((age / 2).rounded())
      guard i >= 0 else { break }
      if result[i] == nil { result[i] = frame }
      newer = frame
    }
    slots = result
    missingSeconds = missing
  }

  var saturated: (core: Int, seconds: Int)? {
    guard let latest = slots.last ?? nil else { return nil }
    for id in latest.cores.indices where latest.cores[id] >= 99.5 {
      let run = slots.reversed().prefix { sample in
        guard let sample, sample.session == latest.session, sample.cores.indices.contains(id) else {
          return false
        }
        return sample.cores[id] >= 99.5
      }
      if run.count >= 15 { return (id, run.count * 2) }
    }
    return nil
  }
}

struct ChipStrip: View {
  let values: [Double?], skin: InstrumentTheme, gpu: Bool
  var body: some View {
    Canvas { ctx, size in
      let w = size.width / 30
      let h = size.height
      let color = gpu ? skin.secondary : skin.trace
      if skin.name == "Cobalt" || skin.name == "Ember" {
        var grid = Path()
        for y in [0.25, 0.5, 0.75] {
          grid.move(to: .init(x: 0, y: h * y))
          grid.addLine(to: .init(x: size.width, y: h * y))
        }
        if skin.name == "Cobalt" {
          for fraction in [0.25, 0.5, 0.75] {
            let x = (size.width * fraction).rounded()
            grid.move(to: .init(x: x, y: 0))
            grid.addLine(to: .init(x: x, y: h))
          }
        }
        ctx.stroke(
          grid, with: .color(skin.rule.opacity(0.62)),
          style: StrokeStyle(lineWidth: 1, dash: skin.name == "Ember" ? [1, 2] : []))
      }
      var ink = Path()
      var zero = Path()
      var trace = Path()
      var lastPoint: CGPoint?
      for (i, sample) in values.enumerated() {
        guard let sample else {
          lastPoint = nil
          continue
        }
        let x = CGFloat(i) * w
        let value = min(100, max(0, sample))
        let height = max(1, value * h / 100)
        if value == 0 { zero.addRect(.init(x: x, y: h - 1, width: w, height: 1)) }
        switch skin.name {
        case "Cobalt":
          let left = CGPoint(x: x, y: h - max(0.7, min(h - 0.7, height)))
          let mid = CGPoint(x: x + w / 2, y: left.y)
          trace.move(to: lastPoint ?? left)
          trace.addLine(to: mid)
          if i == values.count - 1 || values[i + 1] == nil {
            trace.addLine(to: .init(x: x + w, y: mid.y))
          }
          lastPoint = mid
        case "Phosphor":
          // Share the four-second mark only when both samples exist.
          let pair = i - i % 2
          let twin = pair + (1 - i % 2)
          let paired = values.indices.contains(twin) && values[twin] != nil
          if paired && i != pair { continue }
          let peak = max(value, paired ? values[twin] ?? 0 : 0)
          if peak > 0 {
            let bar = ceil(peak / 10) * h / 10
            let span = paired ? 2 * w : w
            ink.addRect(.init(x: x + span * 0.12, y: h - bar, width: span * 0.76, height: bar))
          }
        case "Ember":
          if value > 0 {
            ink.addRect(
              .init(x: x + w * 0.22, y: h - height, width: max(1, w * 0.5), height: height))
          }
        default:
          if value > 0 { ink.addRect(.init(x: x, y: h - height, width: w, height: height)) }
        }
      }
      ctx.fill(ink, with: .color(color))
      ctx.stroke(trace, with: .color(color), style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
      ctx.fill(zero, with: .color(skin.muted))
    }.accessibilityHidden(true)
  }
}

struct ChipView: View {
  let frames: [Reading], reading: Reading, skin: InstrumentTheme
  var end: Date? = nil
  var stale = false, mini = false, selected = false
  var close: (() -> Void)?

  private let chip = ChipHardware.current
  private var cw: CGFloat { mini ? 28 : 54 }
  private var gap: CGFloat { mini ? 3 : 4 }
  private var muted: Color { stale ? skin.muted : skin.ink }
  private func whole(_ v: Double?) -> String { v.map { String(format: "%.0f%%", $0) } ?? "—" }
  private func label(_ s: String, size: CGFloat) -> some View {
    Text(skin.name == "Phosphor" ? s.uppercased() : s)
      .font(.system(size: size, weight: .semibold, design: skin.design))
      .italic(skin.name == "Ember").lineLimit(1)
  }

  var body: some View {
    let minute = ChipMinute(frames: frames, end: end ?? reading.date)
    let layout = ChipLayout(chip.groups(for: reading.cores.count))
    VStack(alignment: .leading, spacing: mini ? 3 : 4) {
      HStack(spacing: 5) {
        label(mini ? skin.name : chip.name, size: mini ? 11 : 12)
        Text(pct(reading.cpu)).bold().monospacedDigit().foregroundStyle(
          skin.name == "Graphite" && !stale ? skin.paper : muted
        ).padding(.horizontal, 3).background(skin.name == "Graphite" && !stale ? skin.ink : .clear)
        Spacer(minLength: 1)
        if let close {
          Button(action: close) { Image(systemName: "xmark.circle.fill") }
            .foregroundStyle(skin.muted).buttonStyle(.plain).keyboardShortcut(
              "w", modifiers: .command
            ).accessibilityLabel("Close chip meter").help("Close chip meter")
        }
        if mini && selected {
          Image(systemName: "checkmark").accessibilityHidden(true)
        } else if !mini && !stale {
          if let seconds = minute.missingSeconds {
            Text("Resumed · \(seconds) s missing").foregroundStyle(skin.muted)
          }
          HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: skin.name == "Phosphor" || skin.name == "Cobalt" ? 0 : 3)
              .fill(skin.trace).frame(width: 5, height: 5)
            Text("Live")
          }
        }
      }.font(.system(size: mini ? 10 : 11, design: skin.design))
      Rectangle().fill(skin.name == "Graphite" ? skin.ink : skin.rule).frame(
        height: skin.name == "Graphite" ? 2 : 1)
      ForEach(Array(layout.rows.prefix(mini ? 1 : layout.rows.count).enumerated()), id: \.offset) {
        index, row in
        if index > 0 && row.first { Rectangle().fill(skin.rule).frame(height: 1) }
        bankRow(row, minute)
      }
      if !mini {
        VStack(spacing: 3) {
          GPUReadout(load: reading.gpu, skin: skin)
          strip(minute.slots.map { $0?.gpu }, gpu: true)
            .accessibilityLabel("GPU load history")
          HStack {
            Text("−60 s")
            Spacer()
            Text("now")
          }.font(.system(size: 9, design: .monospaced)).foregroundStyle(skin.muted)
        }.padding(4).background(skin.well)
      }
    }.font(.system(size: 10, design: skin.design)).foregroundStyle(skin.ink)
      .frame(width: 6 * cw + 5 * gap, alignment: .leading)
      .fontWidth(skin.name == "Cobalt" ? .condensed : .standard)
  }

  private func bankRow(_ row: ChipLayout.Row, _ minute: ChipMinute) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      if row.first {
        HStack(spacing: 3) {
          label(row.bank.title, size: mini ? 9 : 10.5)
          if !mini { Text("\(row.bank.ids.count) cores").foregroundStyle(skin.muted) }
          Spacer(minLength: 1)
          if !mini {
            Text(row.bank.clock(reading)).monospacedDigit().foregroundStyle(skin.muted)
              .help(row.bank.clock(reading) == "—" ? "Clock unavailable" : CoreBank.clockHelp)
          }
        }
      }
      HStack(alignment: .bottom, spacing: gap) {
        ForEach(row.ids, id: \.self) { id in
          VStack(spacing: 1) {
            HStack(spacing: 0) {
              if !mini {
                Text(String(format: "%02d", id)).font(.system(size: 9, design: .monospaced))
                  .foregroundStyle(skin.muted)
              }
              Spacer(minLength: 0)
              Text(whole(reading.cores[id])).font(
                .system(size: mini ? 10 : 12, weight: .bold, design: skin.design)
              )
              .monospacedDigit().foregroundStyle(muted)
            }.padding(.horizontal, mini ? 1 : 3)
            strip(
              minute.slots.map { r in
                r.flatMap { $0.cores.indices.contains(id) ? $0.cores[id] : nil }
              })
          }.padding(.top, 2).frame(width: cw).background(skin.well)
        }
      }
    }.accessibilityElement(children: .ignore)
      .accessibilityLabel(
        ([row.bank.title, "\(row.bank.ids.count) cores", row.first ? row.bank.clock(reading) : ""]
          + row.ids.map { "Core \($0), " + whole(reading.cores[$0]) }).joined(separator: ", "))
  }
  private func strip(_ values: [Double?], gpu: Bool = false) -> some View {
    ChipStrip(values: values, skin: skin, gpu: gpu).opacity(stale ? 0.5 : 1)
      .frame(height: mini ? 11 : 17).background(skin.well)
  }
}
