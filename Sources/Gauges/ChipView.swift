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

struct ChipView: View {
  let frames: [Reading], reading: Reading, skin: InstrumentTheme
  var detach: ((Instrument, NSPoint?) -> Void)? = nil
  private let chip = ChipHardware.current
  var body: some View {
    let end = reading.date
    let endIndex = frames.lastIndex { $0.date <= end }.map { $0 + 1 } ?? 0
    let recent = frames[..<endIndex].suffix(32).drop { end.timeIntervalSince($0.date) > 60 }
    VStack(alignment: .leading, spacing: 6) {
      ForEach(chip.groups(for: reading.cores.count), id: \.title) { bank in
        HStack {
          Text(bank.title).bold()
          Text("· " + String(bank.ids.count) + " cores").foregroundStyle(skin.muted)
          Spacer()
          if let ch = bank.channel, let mhz = reading.clusterMHz?[ch] {
            Text(String(format: "%.2f GHz", mhz / 1000)).monospacedDigit()
              .help("Mean clock speed while this cluster was active during the sample")
          }
        }.font(.caption)
        let columns = min(6, max(1, bank.ids.count))
        LazyVGrid(
          columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: columns), spacing: 3
        ) {
          ForEach(bank.ids, id: \.self) { id in
            VStack(alignment: .leading, spacing: 1) {
              HStack(spacing: 1) {
                Text(String(format: "%02d", id)).foregroundStyle(skin.muted)
                Spacer(minLength: 0)
                Text(String(format: "%.0f%%", reading.cores[id]))
              }.font(.system(size: 9, design: .monospaced))
              strip(
                recent, end: end,
                color: bank.channel?.hasPrefix("E") == true ? skin.secondary : skin.trace
              ) { frame in
                frame.cores.indices.contains(id) ? frame.cores[id] : nil
              }.frame(height: 13)
            }.padding(3).background(skin.well)
              .accessibilityElement(children: .ignore).accessibilityLabel(
                "Core \(id), " + pct(reading.cores[id]))
          }
        }
      }
      HStack(spacing: 7) {
        Text(chip.gpuCores.map { "\($0)-core GPU" } ?? "GPU").bold()
        strip(recent, end: end, color: skin.secondary) { $0.gpu }.frame(height: 14)
        Text(pct(reading.gpu)).monospacedDigit()
        if let detach {
          TearOffHandle(
            instrument: .gauge(Recipe(title: "GPU utilization", sensor: .gpu)), detach: detach
          ).frame(width: 19, height: 17)
        }
      }.font(.caption)
    }
  }
  private func strip(
    _ frames: ArraySlice<Reading>, end: Date, color: Color,
    value: @escaping (Reading) -> Double?
  ) -> some View {
    Canvas { ctx, size in
      let width = max(1, size.width / 30 - 0.5)
      for frame in frames {
        guard let v = value(frame) else { continue }
        let x = (1 + frame.date.timeIntervalSince(end) / 60) * (size.width - width)
        let height = max(1, min(100, max(0, v)) / 100 * size.height)
        ctx.fill(
          Path(CGRect(x: x, y: size.height - height, width: width, height: height)),
          with: .color(color))
      }
    }
  }
}
