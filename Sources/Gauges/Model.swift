import AppKit
import SwiftUI

struct SavedGauge: Identifiable {
  let id: String
  var recipe: Recipe
}

/// A move to the efficiency cores, with the measured use before it.
struct CoreMove: Equatable {
  struct Use: Equatable {
    let watts: Double, instructions: Double
    init(_ samples: [PowerOwner]) {
      let count = Double(max(1, samples.count))
      watts = samples.reduce(0) { $0 + $1.watts } / count
      instructions = samples.reduce(0) { $0 + $1.instructions } / count
    }
  }
  let pid: Int32, date: Date, before: Use
}

final class Model: ObservableObject {
  /// The wish in progress. It outlives the panel, so a click elsewhere does not lose it.
  private(set) lazy var wish = WishSession(model: self)
  /// The approved spells, by id.
  @Published private(set) var castSpells = CastSpells.load()

  @MainActor lazy var folderUsage = FolderUsage()
  static let builtInSignals = ["Power", "Agents", "CPU", "Memory", "Network", "Disk Space"]
  @Published var history = [Reading]()
  @Published var selection: Date?
  @Published var view = "Power"
  @Published var recipes = [SavedGauge]()
  @Published var issue: String?
  @Published var stale = true
  // Only advance the chart without a new reading when a sampler tick is missing.
  @Published private(set) var chipEnd: Date?
  private(set) var chipFinding:
    (core: Int, title: String, detail: String, date: Date, sample: Date)?
  @Published var cpuMenuStyle: String {
    didSet { UserDefaults.standard.set(cpuMenuStyle, forKey: "cpuMenuStyle") }
  }
  /// The graph style picked on each glance tab, by signal. See GraphStyle for the choices.
  @Published var panelStyles: [String: String] {
    didSet { UserDefaults.standard.set(panelStyles, forKey: "panelStyles") }
  }
  func panelStyle(_ signal: String) -> String {
    panelStyles[signal] ?? GraphStyle.options[signal]?.first?.tag ?? ""
  }
  @Published var pins: [String] { didSet { UserDefaults.standard.set(pins, forKey: "pins") } }
  /// Adds a readout at the right end of the menu bar item, or takes it out.
  func pin(_ key: String, _ on: Bool) { pins = pins.filter { $0 != key } + (on ? [key] : []) }
  /// The name of a built-in signal or a saved gauge.
  func title(_ key: String) -> String { recipes.first { $0.id == key }?.recipe.title ?? key }
  @Published var palette: String {
    didSet { UserDefaults.standard.set(palette, forKey: "palette") }
  }
  @Published var appearance: String {
    didSet {
      UserDefaults.standard.set(appearance, forKey: "appearance")
      setAppearance()
    }
  }
  @Published var provider: String {
    didSet { UserDefaults.standard.set(provider, forKey: "provider") }
  }
  /// What each owner used before GaugeMage moved it to the efficiency cores, by pid.
  @Published private(set) var moves = [Int32: CoreMove]()
  private var commands: FileHandle?
  private var worker: Process?, incoming: DispatchSourceRead?, watchdog: Timer?
  private var lastStart = Date.distantPast, lastCatchup = Date.distantPast
  private let io = DispatchQueue(label: "GaugeMage.receive", qos: .utility)
  var latest: Reading? { history.last }
  var selected: Reading? {
    guard let selection else { return latest }
    return history.last(where: { $0.date <= selection }) ?? history.first
  }
  init() {
    let d = UserDefaults.standard
    cpuMenuStyle =
      d.string(forKey: "cpuMenuStyle") ?? (d.object(forKey: "coreMenu") as? Bool).map {
        $0 ? "Cores" : "History"
      } ?? "Cores"
    // The Agents tab was called Runs. Saved choices for it keep their place.
    var styles =
      d.dictionary(forKey: "panelStyles") as? [String: String]
      ?? d.string(forKey: "cpuPanelStyle").map { ["CPU": $0] } ?? [:]
    if let style = styles.removeValue(forKey: "Runs") { styles["Agents"] = style }
    panelStyles = styles
    pins = (d.stringArray(forKey: "pins") ?? ["CPU", "Network"]).map { $0 == "Runs" ? "Agents" : $0 }
    palette = InstrumentTheme.accent(from: d.string(forKey: "palette"))
    appearance = d.string(forKey: "appearance") ?? "System"
    // A new install drafts gauges with the agent it finds, Claude Code first.
    provider =
      d.string(forKey: "provider")
      ?? (Wishes.providerExecutable("Claude Code") != nil ? "Claude Code" : "Codex")
  }
  func setAppearance() {
    NSApp.appearance =
      appearance == "System" ? nil : NSAppearance(named: appearance == "Dark" ? .darkAqua : .aqua)
  }
  func start() {
    do {
      try Paths.prepare()
      try reloadRecipes()
    } catch { issue = error.localizedDescription }
    setAppearance()
    restore()
    launchWorker()
    watchdog = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
      guard let self else { return }
      let age = self.latest.map { Date().timeIntervalSince($0.date) } ?? 0
      if age >= 3, let last = self.latest {
        let end = last.date.addingTimeInterval(floor(age / 2) * 2)
        if self.chipEnd != end { self.chipEnd = end }
      }
      let old = self.latest == nil || age >= 6
      if self.stale != old { self.stale = old }
      if self.worker?.isRunning != true && Date().timeIntervalSince(self.lastStart) > 4 {
        self.launchWorker()
      }
    }
  }
  func stop() {
    watchdog?.invalidate()
    // A closed pipe ends the recorder, which first lets every moved process use all cores again.
    try? commands?.close()
    commands = nil
    let limit = Date().addingTimeInterval(1.5)
    while worker?.isRunning == true, Date() < limit { usleep(20_000) }
    incoming?.cancel()
    if worker?.isRunning == true { worker?.terminate() }
  }
  private func restore() {
    lastCatchup = Date()
    io.async {
      let cutoff = Date().addingTimeInterval(-900)
      let hour = Int(Date().timeIntervalSince1970) / 3600
      var frames = [Reading]()
      for h in (hour - 1)...hour {
        let url = Paths.history.appendingPathComponent("\(h).jsonl")
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { continue }
        let lines = data.split(separator: 10)
        let recent = lines.suffix(451)
        // A slim line takes its run details from the last line with full runs, which can
        // come before the recent lines.
        let full = Data("\"runs\":".utf8)
        var details = lines[..<recent.startIndex].last { $0.range(of: full) != nil }
          .flatMap { try? JSONDecoder().decode(Reading.self, from: Data($0)) }?.runs
        for line in recent {
          guard var r = try? JSONDecoder().decode(Reading.self, from: Data(line)) else { continue }
          if let loads = r.runLoads {
            r.runs = RunReading.expand(details, loads)
            r.runLoads = nil
          } else if r.runs != nil {
            details = r.runs
          }
          if r.date >= cutoff { frames.append(r) }
        }
      }
      let restored = frames
      DispatchQueue.main.async { if !restored.isEmpty { self.merge(restored) } }
    }
  }
  private func merge(_ frames: [Reading]) {
    let cutoff = Date().addingTimeInterval(-900)
    if frames.count == 1, let r = frames.first, r.date > (latest?.date ?? .distantPast) {
      history.removeAll { $0.date < cutoff }
      history.append(r)
    } else {
      var unique = [Date: Reading]()
      for r in history + frames where r.date >= cutoff { unique[r.date] = r }
      history = unique.values.sorted { $0.date < $1.date }
    }
    guard let last = latest else { return }
    // A recorder that restarted holds nothing, and an owner that ended needs no record.
    for (pid, move) in moves where last.date.timeIntervalSince(move.date) > 6 {
      guard let owner = last.power?.owners.first(where: { $0.pid == pid }) else {
        moves[pid] = nil
        continue
      }
      if owner.held != true { send("hold", pid) }
    }
    let age = max(0, Date().timeIntervalSince(last.date))
    stale = age >= 6
    chipEnd = last.date.addingTimeInterval(floor(age / 2) * 2)
    if let hot = ChipMinute(frames: history, end: last.date).saturated {
      let duration = hot.seconds == 60 ? "at least 60" : String(hot.seconds)
      let top = last.processes.max(by: { $0.cpu < $1.cpu })
      let detail = top.flatMap { row in
        row.cpu * Double(last.cores.count) >= 90 ? row.name + " · " + pct(row.cpu) + " of Mac" : nil
      }
      let start = chipFinding?.core == hot.core ? chipFinding?.date : nil
      chipFinding = (
        hot.core, String(format: "Core %02d near 100%% for ", hot.core) + duration + " s",
        detail ?? "", start ?? last.date, last.date
      )
    } else if let finding = chipFinding, last.date.timeIntervalSince(finding.date) >= 10 {
      chipFinding = nil
    }
  }
  private func launchWorker() {
    lastStart = Date()
    incoming?.cancel()
    var pair = [Int32](repeating: 0, count: 2)
    guard socketpair(AF_UNIX, SOCK_DGRAM, 0, &pair) == 0 else {
      issue = "Could not connect the recorder."
      return
    }
    let fd = pair[0]
    let child = FileHandle(fileDescriptor: pair[1], closeOnDealloc: true)
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    var size: Int32 = 512 * 1024
    setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &size, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(pair[1], SOL_SOCKET, SO_SNDBUF, &size, socklen_t(MemoryLayout<Int32>.size))
    let proc = Process()
    proc.executableURL = Bundle.main.executableURL
    proc.arguments = ["--sampler", String(getpid())]
    proc.standardOutput = child
    let input = Pipe()
    proc.standardInput = input
    let writer = input.fileHandleForWriting
    _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
    _ = fcntl(writer.fileDescriptor, F_SETFD, FD_CLOEXEC)
    let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: io)
    source.setEventHandler { [weak self] in
      var bytes = [UInt8](repeating: 0, count: 256 * 1024)
      var batch = [Reading]()
      while true {
        let n = recv(fd, &bytes, bytes.count, MSG_DONTWAIT)
        if n <= 0 { break }
        if let r = try? JSONDecoder().decode(Reading.self, from: Data(bytes.prefix(n))) {
          batch.append(r)
        }
      }
      guard !batch.isEmpty else { return }
      let frames = batch
      DispatchQueue.main.async {
        guard let self else { return }
        let gap = (frames.last?.date ?? Date()).timeIntervalSince(self.latest?.date ?? Date()) > 8
        self.merge(frames)
        if gap && Date().timeIntervalSince(self.lastCatchup) > 8 { self.restore() }
      }
    }
    source.setCancelHandler { close(fd) }
    source.resume()
    incoming = source
    do {
      try proc.run()
      worker = proc
      commands = writer
      try child.close()
    } catch {
      source.cancel()
      issue = error.localizedDescription
    }
  }
  private func send(_ command: String, _ pid: Int32) {
    try? commands?.write(contentsOf: Data((command + " " + String(pid) + "\n").utf8))
  }

  /// Moves an owner and everything it started to the efficiency cores, or lets it use every core.
  func setEfficiency(_ owner: PowerOwner, _ on: Bool) {
    guard owner.movable else { return }
    if on {
      let recent = history.suffix(5).compactMap { f in f.power?.owners.first { $0.pid == owner.pid } }
      moves[owner.pid] = CoreMove(pid: owner.pid, date: Date(), before: CoreMove.Use(recent))
    } else {
      moves[owner.pid] = nil
    }
    send(on ? "hold" : "free", owner.pid)
  }

  /// What a moved owner uses now, once two samples after the move are in.
  func receipt(_ move: CoreMove) -> CoreMove.Use? {
    let since = history.suffix(8).filter { $0.date.timeIntervalSince(move.date) > 3 }
    let use = since.compactMap { f in f.power?.owners.first { $0.pid == move.pid } }
    return use.count >= 2 ? CoreMove.Use(Array(use.suffix(5))) : nil
  }

  func reloadRecipes() throws {
    var all = [SavedGauge]()
    var invalid = [String]()
    for url in try FileManager.default.contentsOfDirectory(
      at: Paths.recipes, includingPropertiesForKeys: nil) where url.pathExtension == "json"
    {
      do {
        let r = try JSONDecoder().decode(Recipe.self, from: Data(contentsOf: url))
        try r.validate()
        try r.validateFile()
        all.append(SavedGauge(id: url.deletingPathExtension().lastPathComponent, recipe: r))
      } catch { invalid.append(url.lastPathComponent) }
    }
    castSpells = CastSpells.load()
    recipes = all.sorted {
      $0.recipe.title.localizedCaseInsensitiveCompare($1.recipe.title) == .orderedAscending
    }
    if !invalid.isEmpty { issue = "Invalid gauge files: " + invalid.joined(separator: ", ") }
  }
  func save(_ requested: Recipe, in pane: String, id: String? = nil) throws -> String {
    var recipe = requested
    recipe.pane = pane
    try recipe.validate()
    try recipe.validateFile()
    let key = id ?? UUID().uuidString
    try Data(recipe.json.utf8).write(
      to: Paths.recipes.appendingPathComponent(key + ".json"), options: .atomic)
    try reloadRecipes()
    return key
  }
  func remove(_ id: String) throws {
    let spell = recipes.first { $0.id == id }?.recipe.spell
    try FileManager.default.removeItem(at: Paths.recipes.appendingPathComponent(id + ".json"))
    pins.removeAll { $0 == id }
    if let spell, !recipes.contains(where: { $0.id != id && $0.recipe.spell?.id == spell.id }) { CastSpells.remove(spell) }
    try reloadRecipes()
  }
  /// True for a spell that the user did not approve, or that changed since.
  func needsCast(_ gauge: SavedGauge) -> Bool {
    gauge.recipe.spell.map { !castSpells.contains($0.id) } ?? false
  }
  /// Why a gauge shows no number now.
  func problem(_ gauge: SavedGauge) -> String? { latest?.fizzled?[gauge.recipe.sourceKey] }
  /// Puts the recipe on the clipboard. Someone else can paste it as a wish, read it and cast it.
  func copy(_ gauge: SavedGauge) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(gauge.recipe.shared.json, forType: .string)
  }
  /// Live runs at the selected time, then runs that ended inside the retained history.
  var runRoster: [RunRow] {
    guard let r = selected else { return [] }
    let live = r.runs ?? []
    var seen = Set(live.map(\.id))
    var ended = [RunRow]()
    for frame in history.reversed() where frame.date <= r.date {
      for run in frame.runs ?? [] where seen.insert(run.id).inserted {
        ended.append(RunRow(run: run, ended: frame.date))
      }
    }
    return live.map { RunRow(run: $0, ended: nil) } + ended
  }
  var finding: (String, String) {
    guard let r = selected, let last = latest else {
      return ("Collecting first sample", "Measuring two counter readings to calculate rates.")
    }
    if stale {
      return (
        "Recorder overdue",
        "Last recorded " + timeFormat.string(from: last.date) + ". Showing retained evidence."
      )
    }
    let label = timeFormat.string(from: r.date)
    if r.pressure >= 4 {
      return (
        "Critical memory pressure",
        label + " · " + bytes(r.compressed) + " compressed · " + bytes(r.swap) + " swap"
      )
    }
    if r.thermal >= 2 {
      return (
        r.thermal == 3 ? "Critical thermal pressure" : "Serious thermal pressure",
        label + " · Reported by macOS"
      )
    }
    if r.pressure == 2 {
      return (
        "Elevated memory pressure",
        label + " · " + bytes(r.swap) + " swap · " + bytes(r.memory) + " used · CPU " + pct(r.cpu)
      )
    }
    if let warning = last.storageWarning { return ("Recording history is incomplete", warning) }
    if let free = r.diskFree, free < 5e9 {
      return ("Startup disk space is low", label + " · " + bytes(free) + " available")
    }
    if view == "Power", let power = r.power, let top = power.owners.first(where: { $0.short == nil }) {
      let run = r.runs?.first { $0.pid == top.pid }
      return (
        (run.map { $0.agent + " in " + $0.project } ?? processLabel(top.name, run: nil, runs: []))
          + " uses the most power",
        label + " · " + watts(top.watts) + (power.mac.map { " of " + watts($0) } ?? "")
      )
    }
    if view == "Agents", let run = r.runs?.max(by: { $0.cpu < $1.cpu }), run.cpu > 0 {
      return (
        run.agent + " in " + run.project + " leads agent CPU",
        label + " · " + pct(run.cpu) + " of this Mac · " + bytes(run.resident) + " across "
          + String(run.processes) + " processes"
      )
    }
    if view == "CPU" || view == "Overview", let finding = chipFinding,
      selection == nil || finding.sample == r.date
    {
      return (
        finding.title,
        timeFormat.string(from: finding.sample)
          + (finding.detail.isEmpty ? "" : " · Top measured CPU · " + finding.detail)
      )
    }
    if selection == nil, view == "CPU" || view == "Overview", r.cpu < 65,
      let peak = history.max(by: { $0.cpu < $1.cpu }), peak.cpu >= 75, peak.cpu > r.cpu + 25,
      let leader = peak.processes.first
    {
      return (
        "Recent CPU peak · " + pct(peak.cpu),
        timeFormat.string(from: peak.date) + " · " + leader.name + " measured at " + pct(leader.cpu)
          + " of this Mac at the "
          + pct(peak.cpu) + " peak · now " + pct(r.cpu)
      )
    }
    if let offender = r.processes.first, r.cpu >= 65 || view == "CPU" || view == "Overview" {
      return (
        offender.name + " leads measured CPU",
        label + " · " + pct(offender.cpu) + " of this Mac · " + pct(r.cpu) + " total"
      )
    }
    if view == "Network", let sample = r.traffic, r.date.timeIntervalSince(sample.date) < 18,
      let row = sample.rows.first, row.up + row.down > 0
    {
      return (
        row.name + " leads measured traffic",
        timeFormat.string(from: sample.date) + " · ↓ " + rate(row.down) + " · ↑ " + rate(row.up)
          + " across external interfaces"
      )
    }
    if view == "Network" {
      return (
        r.links?.isEmpty == true ? "No active network links" : "Traffic on " + r.networkLabel,
        label + " · ↓ " + rate(r.rx) + " · ↑ " + rate(r.tx)
      )
    }
    if view == "Disk Space", let free = r.diskFree {
      return ("Startup storage", label + " · " + bytes(free) + " free")
    }
    if view == "Memory", let big = r.processes.max(by: { $0.resident < $1.resident }) {
      return (
        big.name + " leads resident memory", label + " · " + bytes(big.resident) + " resident"
      )
    }
    return (
      "Latest system reading", label + " · CPU " + pct(r.cpu) + " · memory " + bytes(r.memory)
    )
  }
}
