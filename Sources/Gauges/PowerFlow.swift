import SwiftUI

/// The two kinds of CPU core on this chip, by the names macOS gives them.
struct CoreLevels {
  static let current = CoreLevels()
  let fast: String, slow: String
  init() {
    func name(_ level: Int, _ fallback: String) -> String {
      var text = [CChar](repeating: 0, count: 64)
      var size = text.count
      return sysctlbyname("hw.perflevel\(level).name", &text, &size, nil, 0) == 0
        ? String(cString: text) : fallback
    }
    fast = name(0, "Performance")
    slow = name(1, "Efficiency")
  }
}

/// One user of power in the flow. pid 0 is everything that has no row of its own.
struct FlowRow: Identifiable {
  var id: Int32 { use.pid }
  let title: String, detail: String, use: PowerOwner
  var help: String {
    use.short == nil
      ? title + ", " + detail
      : "Commands that ended before a two-second sample could see them. The kernel still counted their energy."
  }

  /// The biggest users at `reading`, ranked over 10 seconds so the rows hold still.
  static func rows(_ reading: Reading, history: [Reading], limit: Int) -> [FlowRow] {
    guard let power = reading.power else { return [] }
    let recent = history.filter { $0.date <= reading.date }.suffix(5).compactMap(\.power)
    var rank = [Int32: Double]()
    for frame in recent { for owner in frame.owners { rank[owner.pid, default: 0] += owner.watts } }
    let ranked = power.owners.sorted {
      ($0.held == true ? 1 : 0, rank[$0.pid] ?? 0, $1.pid) > ($1.held == true ? 1 : 0, rank[$1.pid] ?? 0, $0.pid)
    }
    // Held owners always get a row. The rest of the rows keep their order by watts.
    let shown = ranked.prefix(limit - 1).sorted { (rank[$0.pid] ?? 0, $1.pid) > (rank[$1.pid] ?? 0, $0.pid) }
    var rest = power.others
    for owner in ranked.dropFirst(limit - 1) { rest.add(owner) }
    let runs = reading.runs ?? []
    return shown.map { FlowRow(title: name($0, runs), detail: detail($0, runs), use: $0) }
      + [FlowRow(title: "Everything else", detail: count(rest.processes), use: rest)]
  }

  static func name(_ owner: PowerOwner, _ runs: [RunReading]) -> String {
    if owner.short != nil { return "Short commands" }
    return runs.first { $0.pid == owner.pid }?.project ?? ProcessGroup.app(owner.name)
  }
  private static func count(_ n: Int) -> String { n == 1 ? "1 process" : "\(n) processes" }
  private static func detail(_ owner: PowerOwner, _ runs: [RunReading]) -> String {
    if let run = runs.first(where: { $0.pid == owner.pid }) { return run.agent + " · " + count(owner.processes) }
    if let started = owner.short { return ProcessGroup.app(owner.name) + String(format: " · %.0f started/s", started) }
    if let system = owner.system { return system }
    guard let directory = owner.directory else { return count(owner.processes) }
    var folder = URL(fileURLWithPath: directory).lastPathComponent
    #if DEBUG
      folder = DemoNames.project(directory) ?? folder
    #endif
    return folder + " · " + count(owner.processes)
  }
}

/// Points per watt, fixed by the busiest moment of the last minute, so a drop looks like a drop.
struct FlowScale {
  let row: Double, fast: Double, slow: Double, gpu: Double
  init(_ rows: [FlowRow], at date: Date, history: [Reading]) {
    let minute = history.filter { $0.date <= date && date.timeIntervalSince($0.date) < 60 }.compactMap(\.power)
    // A quiet Mac still gets thin ribbons: the row scale never goes below 2 W.
    row = max(2, rows.map(\.use.watts).max() ?? 0, minute.flatMap(\.owners).map(\.watts).max() ?? 0)
    fast = max(2, minute.map { $0.sum(\.p) }.max() ?? 0)
    slow = max(0.5, minute.map { $0.sum(\.e) }.max() ?? 0)
    gpu = max(1, minute.map { $0.sum(\.g) }.max() ?? 0)
  }
}

/// Where the power goes: agents and apps on the left, the chip on the right, and a ribbon as wide
/// as the watts between them. Dots are instructions, and they move faster when the clock is higher.
struct PowerFlow: View {
  let rows: [FlowRow], reading: Reading, scale: FlowScale, skin: InstrumentTheme
  var compact = false
  /// False while the reading is a moment in the past, or stale. Then the flow stands still.
  let live: Bool
  let move: (PowerOwner, Bool) -> Void
  @Environment(\.accessibilityReduceMotion) private var still

  private var left: CGFloat { compact ? 160 : 240 }
  private var right: CGFloat { compact ? 110 : 190 }

  var body: some View {
    GeometryReader { geo in
      let rowHeight = geo.size.height / CGFloat(max(1, rows.count))
      let blocks = blockFrames(geo.size.height)
      ZStack(alignment: .topLeading) {
        FlowCanvas(
          ribbons: ribbons(rowHeight, blocks), dotValue: dotValue, skin: skin, live: live && !still,
          date: reading.date)
        .frame(width: max(0, geo.size.width - left - right))
        .offset(x: left)
        .accessibilityHidden(true)
        ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
          FlowLabel(row: row, skin: skin, compact: compact, live: live, move: move)
            .frame(width: left - 8, height: rowHeight)
            .offset(y: CGFloat(i) * rowHeight)
        }
        ForEach(blocks.indices, id: \.self) { i in
          ChipBlock(
            title: blockTitles[i], value: watts(blockWatts[i]), loads: loads(i), color: colors[i],
            compact: compact, skin: skin
          )
          .frame(width: right, height: blocks[i].height)
          .offset(x: geo.size.width - right, y: blocks[i].minY)
        }
      }
    }
  }

  // MARK: Chip side

  private var blockTitles: [String] { [CoreLevels.current.fast, CoreLevels.current.slow, "GPU"] }
  private var colors: [Color] { [skin.trace, skin.efficiency, skin.secondary] }
  private var blockWatts: [Double] {
    [\PowerOwner.p, \.e, \.g].map { key in rows.reduce(0) { $0 + $1.use[keyPath: key] } }
  }
  private func blockFrames(_ height: CGFloat) -> [CGRect] {
    let gap: CGFloat = compact ? 6 : 10
    let room = height - 2 * gap
    var y: CGFloat = 0
    return [0.46, 0.28, 0.26].map { share in
      defer { y += room * share + gap }
      return CGRect(x: 0, y: y, width: 0, height: room * share)
    }
  }
  /// Core loads in rows, one row per cluster. The GPU has one load for the whole unit.
  private func loads(_ block: Int) -> [[Double]] {
    if block == 2 { return [[reading.gpu ?? 0]] }
    let banks = ChipHardware.current.groups(for: reading.cores.count)
    return banks.filter { $0.title.hasPrefix(blockTitles[block]) }.map { bank in
      bank.ids.compactMap { reading.cores.indices.contains($0) ? reading.cores[$0] : nil }
    }
  }

  // MARK: Ribbons

  /// Billions of instructions per dot, so a busy Mac does not turn into fog.
  var dotValue: Double {
    let rate = rows.reduce(0) { $0 + $1.use.instructions }
    return [1, 2, 5, 10, 20, 50].first { rate / $0 <= (compact ? 60 : 110) } ?? 100
  }

  /// Seconds for a dot to cross at the cluster clock, about 1.2 s at 4 GHz.
  private func crossing(_ prefix: String) -> Double {
    let clocks = (reading.clusterMHz ?? [:]).filter { $0.key.hasPrefix(prefix) }.values
    let busiest = (clocks.max() ?? 3000) / 1000
    return min(6, max(0.9, 4.8 / max(0.5, busiest)))
  }

  private func ribbons(_ rowHeight: CGFloat, _ blocks: [CGRect]) -> [FlowRibbon] {
    let points = min(
      Double(rowHeight) * 0.8 / scale.row, Double(blocks[0].height) * 0.9 / scale.fast,
      Double(blocks[1].height) * 0.9 / scale.slow, Double(blocks[2].height) * 0.9 / scale.gpu)
    func width(_ watts: Double) -> CGFloat { watts < 0.0005 ? 0 : max(0.75, CGFloat(watts * points)) }
    let keys: [KeyPath<PowerOwner, Double>] = [\.p, \.e, \.g]
    var arrive = blocks.enumerated().map { i, block in
      block.midY - rows.reduce(0) { $0 + width($1.use[keyPath: keys[i]]) } / 2
    }
    let crossings = [crossing("PCPU"), crossing("ECPU"), 0]
    var list = [FlowRibbon]()
    for (i, row) in rows.enumerated() {
      let widths = keys.map { width(row.use[keyPath: $0]) }
      var leave = (CGFloat(i) + 0.5) * rowHeight - widths.reduce(0, +) / 2
      for (k, w) in widths.enumerated() where w > 0 {
        list.append(
          FlowRibbon(
            id: "\(row.id)-\(k)", from: leave + w / 2, to: arrive[k] + w / 2, width: w, color: colors[k],
            rate: k == 0 ? row.use.ip : k == 1 ? row.use.ie : 0, crossing: crossings[k]))
        leave += w
        arrive[k] += w
      }
    }
    return list
  }
}

struct FlowRibbon: Identifiable {
  let id: String
  /// The middle of the ribbon at each end, and its width, in points.
  let from: CGFloat, to: CGFloat, width: CGFloat, color: Color
  /// Billions of instructions per second, and the seconds a dot takes to cross.
  let rate: Double, crossing: Double
}

/// The name, the watts and the move button of one row.
private struct FlowLabel: View {
  let row: FlowRow, skin: InstrumentTheme, compact: Bool, live: Bool
  let move: (PowerOwner, Bool) -> Void
  private var held: Bool { row.use.held == true }
  private var movable: Bool { live && row.use.movable }
  private var slow: String { CoreLevels.current.slow.lowercased() }
  private var hint: String {
    held ? "Let \(row.title) use every core again" : "Move \(row.title) and everything it started to the \(slow) cores"
  }
  private var leaf: some View {
    Button {
      move(row.use, !held)
    } label: {
      Image(systemName: held ? "leaf.fill" : "leaf").imageScale(.small)
        .foregroundStyle(held ? skin.efficiency : skin.muted.opacity(0.6))
        .frame(width: 16, height: 22).contentShape(Rectangle())
    }
    .buttonStyle(.plain).disabled(!movable).opacity(movable || held ? 1 : 0)
    .help(hint).accessibilityLabel(hint)
  }
  var body: some View {
    HStack(spacing: 6) {
      leaf
      VStack(alignment: .leading, spacing: 0) {
        Text(row.title).font(.ui(.callout, weight: row.id == 0 ? .regular : .medium))
          .foregroundStyle(row.id == 0 ? .secondary : .primary)
        Text(row.detail).font(.ui(.caption)).foregroundStyle(.secondary)
      }.lineLimit(1).help(row.help)
      Spacer(minLength: 2)
      Text(watts(row.use.watts)).font(.ui(size: 12, weight: .medium)).monospacedDigit().fixedSize()
    }
    .accessibilityElement(children: .contain)
    .contextMenu {
      if movable {
        Button(held ? "Use Every Core" : "Move to \(CoreLevels.current.slow) Cores") { move(row.use, !held) }
      }
    }
  }
}

/// One part of the chip: its watts over a cell per core, brighter as the core gets busier.
private struct ChipBlock: View {
  let title: String, value: String, loads: [[Double]], color: Color, compact: Bool, skin: InstrumentTheme
  var body: some View {
    VStack(alignment: .leading, spacing: compact ? 3 : 6) {
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        Text(title).font(.ui(size: compact ? 10 : 11, weight: .medium)).foregroundStyle(.secondary)
          .minimumScaleFactor(0.8)
        Spacer(minLength: 2)
        Text(value).font(.ui(size: compact ? 11 : 13, weight: .semibold)).monospacedDigit().fixedSize()
      }.lineLimit(1)
      VStack(spacing: 2) {
        ForEach(loads.indices, id: \.self) { r in
          HStack(spacing: 2) {
            ForEach(loads[r].indices, id: \.self) { c in
              RoundedRectangle(cornerRadius: 2).fill(color.opacity(0.1 + 0.9 * min(1, max(0, loads[r][c] / 100))))
            }
          }
        }
      }
    }
    .padding(compact ? 6 : 9)
    .background(skin.well, in: RoundedRectangle(cornerRadius: 4))
    .accessibilityElement(children: .ignore).accessibilityLabel(title + ", " + value)
  }
}

/// Draws the ribbons and their dots. Core Animation moves the dots, so this process does no work
/// between two readings. Nothing moves while the window is covered or closed.
private struct FlowCanvas: NSViewRepresentable {
  let ribbons: [FlowRibbon], dotValue: Double, skin: InstrumentTheme, live: Bool, date: Date
  func makeNSView(context: Context) -> FlowLayers { FlowLayers() }
  func updateNSView(_ view: FlowLayers, context: Context) {
    view.show(ribbons, dotValue: dotValue, ink: NSColor(skin.ink), live: live, date: date)
  }
}

final class FlowLayers: NSView {
  private struct Dot { let layer: CALayer, ribbon: String, lane: CGFloat, start: Double, crossing: Double }
  /// The recorder's pace. Each reading sends the dots of the two seconds that follow it.
  private static let interval = 2.0
  private let still = CAShapeLayer()
  private var ribbons = [FlowRibbon](), shapes = [String: CAShapeLayer](), dots = [Dot]()
  private var due = [String: Double]()
  private var dotValue = 1.0, ink = NSColor.labelColor, live = false, date = Date.distantPast
  private var moving = false, drawn = NSSize.zero

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.addSublayer(still)
    still.zPosition = 1
  }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }

  /// A smooth step from one end to the other.
  static func y(_ t: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
    from + (to - from) * t * t * (3 - 2 * t)
  }

  func show(_ ribbons: [FlowRibbon], dotValue: Double, ink: NSColor, live: Bool, date: Date) {
    let fresh = date != self.date
    (self.ribbons, self.dotValue, self.ink, self.live, self.date) = (ribbons, dotValue, ink, live, date)
    draw(animated: true)
    if fresh, moving { send() }
  }

  override func layout() {
    super.layout()
    if bounds.size != drawn { draw(animated: false) }
  }
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    draw(animated: false)
  }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    NotificationCenter.default.removeObserver(self)
    if let window {
      NotificationCenter.default.addObserver(
        self, selector: #selector(visibilityChanged), name: NSWindow.didChangeOcclusionStateNotification,
        object: window)
    }
    draw(animated: false)
  }
  @objc private func visibilityChanged() { draw(animated: false) }

  private func draw(animated: Bool) {
    guard bounds.width > 0 else { return }
    drawn = bounds.size
    let started = !moving
    moving = live && window?.occlusionState.contains(.visible) == true
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    effectiveAppearance.performAsCurrentDrawingAppearance {
      var gone = shapes
      for r in ribbons {
        gone[r.id] = nil
        let shape = shapes[r.id] ?? CAShapeLayer()
        let path = outline(r, width: r.width)
        if animated, moving {
          let change = CABasicAnimation(keyPath: "path")
          // A new ribbon opens from nothing.
          change.fromValue = shape.superlayer == nil ? outline(r, width: 0) : shape.presentation()?.path ?? shape.path
          change.duration = 0.4
          change.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
          shape.add(change, forKey: "path")
        }
        shape.path = path
        shape.fillColor = NSColor(r.color).withAlphaComponent(0.45).cgColor
        if shape.superlayer == nil {
          layer?.addSublayer(shape)
          shapes[r.id] = shape
        }
      }
      for (id, shape) in gone {
        shape.removeFromSuperlayer()
        shapes[id] = nil
        due[id] = nil
      }
      still.fillColor = ink.cgColor
    }
    if moving {
      still.path = nil
      follow()
      if started { fill() }
    } else {
      for dot in dots { dot.layer.removeFromSuperlayer() }
      dots = []
      still.path = resting()
    }
    CATransaction.commit()
  }

  private func outline(_ r: FlowRibbon, width: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let steps = 24
    for i in 0...(2 * steps + 1) {
      let below = i > steps
      let t = CGFloat(below ? 2 * steps + 1 - i : i) / CGFloat(steps)
      let point = CGPoint(x: t * bounds.width, y: Self.y(t, r.from, r.to) + (below ? width : -width) / 2)
      if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
    }
    path.closeSubpath()
    return path
  }
  private func point(_ t: CGFloat, _ r: FlowRibbon, _ lane: CGFloat) -> CGPoint {
    CGPoint(x: t * bounds.width, y: Self.y(t, r.from, r.to) + lane * max(0, r.width - 3))
  }

  /// Dots at rest, spaced as they would flow.
  private func resting() -> CGPath {
    let path = CGMutablePath()
    for r in ribbons {
      let count = Int(r.rate / dotValue * r.crossing)
      for i in 0..<max(0, count) {
        // Steps of the golden ratio spread the lanes evenly.
        let lane = CGFloat((Double(i) * 0.618034).truncatingRemainder(dividingBy: 1)) - 0.5
        let p = point((CGFloat(i) + 0.5) / CGFloat(count), r, lane)
        path.addEllipse(in: CGRect(x: p.x - 1.1, y: p.y - 1.1, width: 2.2, height: 2.2))
      }
    }
    return path
  }

  /// Fills the ribbons at once when the view appears.
  private func fill() {
    let now = CACurrentMediaTime()
    for r in ribbons {
      let count = Int(r.rate / dotValue * r.crossing)
      for i in 0..<max(0, count) { add(r, start: now - r.crossing * (Double(i) + 0.5) / Double(count)) }
    }
    send()
  }

  /// Sends the dots of the next interval.
  private func send() {
    let now = CACurrentMediaTime()
    dots.removeAll { dot in
      let done = now > dot.start + dot.crossing
      if done { dot.layer.removeFromSuperlayer() }
      return done
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for r in ribbons where r.rate > 0 {
      let owed = due[r.id, default: 0] + r.rate / dotValue * Self.interval
      let count = Int(owed)
      due[r.id] = owed - Double(count)
      for i in 0..<count { add(r, start: now + Self.interval * (Double(i) + .random(in: 0..<1)) / Double(count)) }
    }
    CATransaction.commit()
  }

  private func add(_ r: FlowRibbon, start: Double) {
    let dot = CALayer()
    dot.bounds = CGRect(x: 0, y: 0, width: 2.2, height: 2.2)
    dot.cornerRadius = 1.1
    dot.zPosition = 1
    dot.position = CGPoint(x: -10, y: -10)
    effectiveAppearance.performAsCurrentDrawingAppearance { dot.backgroundColor = ink.cgColor }
    layer?.addSublayer(dot)
    let item = Dot(layer: dot, ribbon: r.id, lane: .random(in: -0.5...0.5), start: start, crossing: r.crossing)
    dots.append(item)
    run(item, r)
  }

  /// Keeps the dots that already move on their ribbon after it changed shape.
  private func follow() {
    let byID = Dictionary(ribbons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    dots.removeAll { dot in
      guard let r = byID[dot.ribbon] else {
        dot.layer.removeFromSuperlayer()
        return true
      }
      run(dot, r)
      return false
    }
  }

  private func run(_ dot: Dot, _ r: FlowRibbon) {
    let move = CAKeyframeAnimation(keyPath: "position")
    move.values = (0...16).map { NSValue(point: point(CGFloat($0) / 16, r, dot.lane)) }
    move.beginTime = dot.start
    move.duration = dot.crossing
    move.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
    dot.layer.add(move, forKey: "position")
  }
}

/// What the picture's marks mean.
struct FlowKey: View {
  let dotValue: Double
  var body: some View {
    HStack(spacing: 4) {
      Text("Ribbon width shows watts")
      Text("·")
      Circle().fill(.primary).frame(width: 4, height: 4)
      Text(dotValue == 1 ? "1 billion instructions" : String(format: "%.0f billion instructions", dotValue))
    }.font(.ui(size: 9)).foregroundStyle(.secondary)
  }
}

/// The measured effect of a move, or the owner worth moving now. One line pair, so its height holds.
struct MoveBar: View {
  @ObservedObject var model: Model
  let reading: Reading, skin: InstrumentTheme
  private var runs: [RunReading] { reading.runs ?? [] }
  private var slow: String { CoreLevels.current.slow.lowercased() }

  var body: some View {
    let owners = reading.power?.owners ?? []
    let moved = model.moves.values.sorted { $0.date > $1.date }
      .compactMap { move in owners.first { $0.pid == move.pid }.map { (move, $0) } }
    VStack(alignment: .leading, spacing: 6) {
      if moved.isEmpty {
        if let top = owners.filter({ $0.movable && $0.p >= 0.5 }).max(by: { $0.p < $1.p }) {
          line(
            "leaf", nil, FlowRow.name(top, runs) + " uses " + watts(top.p),
            "on the " + CoreLevels.current.fast.lowercased() + " cores",
            button: "Move to " + CoreLevels.current.slow) { model.setEfficiency(top, true) }
        } else {
          line("leaf", nil, "Nothing heavy on the " + CoreLevels.current.fast.lowercased() + " cores", "You can move a busy app or agent to the " + slow + " cores.")
        }
      }
      ForEach(moved.prefix(3), id: \.1.pid) { move, owner in
        line(
          "leaf.fill", skin.efficiency, FlowRow.name(owner, runs) + " is on the " + slow + " cores",
          effect(move), button: "Move Back") { model.setEfficiency(owner, false) }
      }
    }
  }

  private func effect(_ move: CoreMove) -> String {
    guard let now = model.receipt(move) else { return "Was " + watts(move.before.watts) + ". Measuring…" }
    let change = watts(move.before.watts) + " → " + watts(now.watts)
    guard move.before.instructions > 0.05 else { return change }
    let speed = now.instructions / move.before.instructions
    if speed < 0.02 { return change + " · it is almost idle now" }
    return change + String(format: " · works at %.0f%% of its earlier speed", speed * 100)
  }

  private func line(
    _ symbol: String, _ tint: Color?, _ title: String, _ detail: String, button: String? = nil,
    action: @escaping () -> Void = {}
  ) -> some View {
    HStack(spacing: 8) {
      Image(systemName: symbol).foregroundStyle(tint ?? .secondary).frame(width: 16)
      VStack(alignment: .leading, spacing: 1) {
        Text(title).font(.ui(.callout, weight: .medium)).monospacedDigit()
        Text(detail).font(.ui(.caption)).foregroundStyle(.secondary).monospacedDigit()
      }.lineLimit(1)
      Spacer(minLength: 4)
      if let button {
        Button(button, action: action).controlSize(.small).fixedSize()
          .help(
            symbol == "leaf"
              ? "Moves it and everything it started. It uses less power and works more slowly. macOS also lowers its disk and network priority."
              : "Lets it and everything it started use every core again.")
      }
    }
  }
}
