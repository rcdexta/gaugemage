import SwiftUI

struct MinuteEvidence {
  let end: Date
  let slots: [Reading?]
  let delays: [Double?]

  init(frames: [Reading], end: Date) {
    self.end = end
    slots = ChipMinute(frames: frames, end: end).slots
    var wakes = [Double?](repeating: nil, count: 30)
    for frame in frames.reversed() {
      if frame.date < end.addingTimeInterval(-60) { break }
      guard let time = frame.recorderDelayDate, let delay = frame.recorderDelay else { continue }
      let age = end.timeIntervalSince(time)
      guard age >= 0, age < 59 else { continue }
      let i = 29 - Int((age / 2).rounded())
      wakes[i] = max(wakes[i] ?? 0, delay)
    }
    delays = wakes
  }
}

/// Every row shares the chip meter's thirty two-second slots, including its gaps.
struct RecentMinute: View {
  let frames: [Reading], end: Date
  /// The chosen data accent, not the macOS accent.
  let accent: Color
  @State private var frozen: MinuteEvidence?
  @State private var index = 29

  private enum Signal: String, CaseIterable {
    case delay = "Recorder delay", pressure = "Memory pressure", swap = "Swap-outs"
    case read = "Disk reads", write = "Disk writes", thermal = "Thermal state", cpu = "CPU load"

    func value(_ r: Reading) -> Double? {
      switch self {
      case .delay: r.recorderDelay
      case .pressure: [1: 1.0, 2: 2.0, 4: 3.0][r.pressure]
      case .swap: r.swapOutPagesPerSecond
      case .read: r.diskRead
      case .write: r.diskWrite
      case .thermal: Double(r.thermal + 1)
      case .cpu: r.cpu
      }
    }

    func display(_ v: Double?) -> String {
      guard let v else { return "—" }
      switch self {
      case .delay: return v < 1 ? String(format: "%.0f ms", v * 1000) : String(format: "%.1f s", v)
      case .pressure: return ["Normal", "Warning", "Critical"][Int(v) - 1]
      case .thermal: return ["Nominal", "Fair", "Serious", "Critical"][min(3, max(0, Int(v) - 1))]
      case .swap: return String(format: "%.1f pages/s", v)
      case .read, .write: return rate(v)
      case .cpu: return pct(v)
      }
    }

    func alertColor(_ value: Double?) -> Color? {
      switch (self, value) {
      case (.pressure, 3), (.thermal, 4): return InstrumentTheme.critical
      case (.pressure, 2), (.thermal, 3): return InstrumentTheme.warning
      default: return nil
      }
    }

    func ceiling(_ values: [Double?]) -> Double {
      switch self {
      case .pressure: return 3
      case .thermal: return 4
      case .cpu: return 100
      default: return max(values.compactMap { $0 }.max() ?? 0, 0.001)
      }
    }
  }

  var body: some View {
    let minute = frozen ?? MinuteEvidence(frames: frames, end: end)
    let anchor = minute.end
    let slots = minute.slots
    let slot = slots[index]
    let selectedTime = timeFormat.string(from: slot?.date ?? anchor.addingTimeInterval(Double(index - 29) * 2))
    let labelWidth: CGFloat = 100, readingWidth: CGFloat = 91
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text("Last 60 seconds").font(.ui(.headline))
        Spacer()
        if frozen != nil {
          Button("Resume") { frozen = nil; index = 29 }
        }
        Text(selectedTime)
          .monospacedDigit()
      }
      ForEach(Signal.allCases, id: \.self) { signal in
        let values = signal == .delay ? minute.delays : slots.map { $0.flatMap(signal.value) }
        HStack(spacing: 6) {
          Text(signal.rawValue).foregroundStyle(.secondary).frame(width: labelWidth, alignment: .leading)
          Canvas { context, size in
            let w = size.width / 30, ceiling = signal.ceiling(values)
            for (i, v) in values.enumerated() {
              guard let v else { continue }
              let h = max(1, min(1, v / ceiling) * size.height)
              let bar = CGRect(x: Double(i) * w, y: size.height - h, width: max(1, w - 1), height: h)
              context.fill(Path(bar), with: .color(signal.alertColor(v) ?? accent))
            }
            let x = (Double(index) + 0.5) * w
            context.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(.primary))
          }.frame(height: 13)
          Text(signal.display(values[index])).monospacedDigit()
            .fontWeight(signal.alertColor(values[index]) == nil ? .regular : .semibold)
            .frame(width: readingWidth, alignment: .trailing)
        }
      }
      HStack(spacing: 6) {
        Text("Earlier").frame(width: labelWidth, alignment: .trailing)
        Slider(value: Binding(get: { Double(index) }, set: {
          if frozen == nil { frozen = minute }
          index = Int($0.rounded())
        }), in: 0...29, step: 1) { Text("Inspect sample") }
          .labelsHidden().accessibilityValue(selectedTime)
        Text(frozen == nil ? "Live" : "Latest sample").frame(width: readingWidth, alignment: .leading)
      }.foregroundStyle(.secondary)
      if let peak = minute.delays.indices.max(by: { (minute.delays[$0] ?? 0) < (minute.delays[$1] ?? 0) }),
         let delay = minute.delays[peak], delay >= 0.1 {
        Button("Inspect peak recorder delay · " + Signal.delay.display(delay)) {
          frozen = minute
          index = peak
        }
      }
      if let slot {
        let leaders = slot.processes.filter { $0.cpu > 0 }.sorted { $0.cpu > $1.cpu }.prefix(3)
        if leaders.isEmpty {
          Text("No measured CPU contributors").foregroundStyle(.secondary)
        } else {
          Divider()
          LabeledContent("Top CPU") {
            Text(leaders.map { $0.name + " " + pct($0.cpu) }.joined(separator: " · "))
              .monospacedDigit().multilineTextAlignment(.trailing)
          }
        }
      } else {
        Text("No recorded sample at this time")
      }
    }.font(.ui(.caption)).padding(.vertical, 5)
      .help("Bars share a clock. Rate rows scale to their own minute peak. Blank slots have no reading. Recorder delay measures lateness against the next scheduled tick.")
  }
}
