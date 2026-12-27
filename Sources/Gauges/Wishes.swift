import Foundation

enum Sensor: String, Codable, CaseIterable {
  case cpu, processCPU, download, upload, memory, swap, diskFree, diskRead, diskWrite, gpu, battery,
    macPower, processPower, fileValue, spell,
    // What all agents together do to the chip.
    agentPower, agentInstructions, agentEnergyPerInstruction, agentPerformanceShare, agentMemory, agentWrites,
    // Parts of Apple silicon that few monitors show.
    memoryBandwidth, memoryStall, performanceClock, gpuPower, gpuMemory, newProcesses
  var percent: Bool { [.cpu, .processCPU, .gpu, .battery, .agentPerformanceShare, .memoryStall].contains(self) }
  /// True for a reading that some chips do not report, or that needs an agent that runs.
  var optional: Bool {
    [
      .agentPower, .agentInstructions, .agentEnergyPerInstruction, .agentPerformanceShare, .agentMemory, .agentWrites,
      .memoryBandwidth, .memoryStall, .performanceClock, .gpuPower, .gpuMemory, .newProcesses,
    ].contains(self)
  }
  var perSecond: Bool { [.download, .upload, .diskRead, .diskWrite].contains(self) }
  var perProcess: Bool { self == .processCPU || self == .processPower }
  /// The view that measures the same thing, so a new gauge also shows there as a track.
  var pane: String? {
    switch self {
    case .cpu, .processCPU, .gpu, .performanceClock, .newProcesses: "CPU"
    case .macPower, .processPower, .battery, .gpuPower: "Power"
    case .memory, .swap, .memoryBandwidth, .memoryStall, .gpuMemory: "Memory"
    case .agentPower, .agentInstructions, .agentEnergyPerInstruction, .agentPerformanceShare, .agentMemory, .agentWrites:
      "Agents"
    case .download, .upload: "Network"
    case .diskFree, .diskRead, .diskWrite: "Disk Space"
    case .fileValue, .spell: nil
    }
  }
}
struct Recipe: Codable, Equatable {
  var version = 1
  var title: String
  var sensor: Sensor
  var processes = [String]()
  var chart = "area"
  var file: String?
  var field: String?
  var unit: String?
  var pane: String?
  /// An SF Symbol for the menu bar and the lists.
  var symbol: String?
  var spell: Spell?
  var owningPane: String { pane.flatMap { Model.builtInSignals.contains($0) ? $0 : nil } ?? "Overview" }
  /// What the recorder files the value under, for the sensors that it reads from outside.
  var sourceKey: String { spell.map { "spell-" + $0.id } ?? (file ?? "") + "\u{1f}" + (field ?? "") }
  func validate() throws {
    guard version == 1, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      title.count <= 80, ["area", "line", "bars"].contains(chart), processes.count <= 64,
      processes.allSatisfy({ !$0.isEmpty && $0.count <= 128 }), (unit ?? "").count <= 24,
      !sensor.perProcess || !processes.isEmpty, (sensor == .spell) == (spell != nil)
    else { throw Failure("Check the title, sensor, process names, unit and chart style.") }
    try spell?.validate()
  }
  func validateFile() throws {
    guard sensor != .fileValue || (file?.hasPrefix("/") == true && !(field ?? "").isEmpty)
    else { throw Failure("Choose a JSON file and a numeric field.") }
  }
  func value(_ s: Reading) -> Double? {
    switch sensor {
    case .fileValue, .spell: return s.external?[sourceKey]
    case .cpu: return s.cpu
    case .processCPU:
      return Set(processes).reduce(0) { total, name in
        let runs = (s.runs ?? []).filter { $0.agent == name }
        return total + (runs.isEmpty ? s.processCPU[name] ?? 0 : runs.reduce(0) { $0 + $1.cpu })
      }
    case .macPower: return s.power?.mac
    case .processPower:
      let runs = Set((s.runs ?? []).filter { processes.contains($0.agent) }.map(\.pid))
      return s.power?.owners.reduce(0) { $0 + (runs.contains($1.pid) || processes.contains($1.name) ? $1.watts : 0) }
    case .download: return s.rx
    case .upload: return s.tx
    case .memory: return s.memory
    case .swap: return s.swap
    case .diskFree: return s.diskFree
    case .diskRead: return s.diskRead
    case .diskWrite: return s.diskWrite
    case .gpu: return s.gpu
    case .battery: return s.battery
    case .agentPower: return s.power?.allAgents?.watts
    case .agentInstructions: return s.power?.allAgents?.instructions
    case .agentEnergyPerInstruction:
      // Watts over billions of instructions per second are nanojoules per instruction.
      return s.power?.allAgents.flatMap { $0.instructions >= 0.05 ? ($0.p + $0.e) / $0.instructions : nil }
    case .agentPerformanceShare:
      return s.power?.allAgents.flatMap { $0.instructions >= 0.05 ? $0.ip / $0.instructions * 100 : nil }
    case .agentMemory: return s.runs.flatMap { $0.isEmpty ? nil : $0.reduce(0) { $0 + $1.resident } }
    case .agentWrites: return s.runs.flatMap { $0.isEmpty ? nil : $0.reduce(0) { $0 + ($1.written ?? 0) } }
    case .memoryBandwidth: return s.memoryBandwidth
    case .memoryStall: return s.memoryStall
    case .performanceClock: return s.clusterMHz?.filter { $0.key.hasPrefix("P") }.values.max().map { $0 / 1000 }
    case .gpuPower: return s.power?.gpu
    case .gpuMemory: return s.gpuMemory
    case .newProcesses: return s.power?.started
    }
  }
  func display(_ v: Double?) -> String {
    switch sensor {
    case .fileValue, .spell: return amount(v, unit ?? "")
    case .macPower, .processPower, .agentPower, .gpuPower: return watts(v)
    case .agentInstructions: return v.map { String(format: "%.1f GIPS", $0) } ?? "—"
    case .agentEnergyPerInstruction: return v.map { String(format: "%.2f nJ", $0) } ?? "—"
    case .memoryBandwidth: return v.map { String(format: "≈ %.0f GB/s", $0) } ?? "—"
    case .performanceClock: return v.map { String(format: "%.2f GHz", $0) } ?? "—"
    case .newProcesses: return v.map { String(format: "%.0f/s", $0) } ?? "—"
    default: return sensor.percent ? pct(v) : sensor.perSecond ? rate(v) : bytes(v)
    }
  }
  /// The value for the menu bar, where a symbol already says what it is. Long units stay out.
  func short(_ v: Double?) -> String {
    [.fileValue, .spell].contains(sensor) ? amount(v, (unit ?? "").count > 3 ? "" : unit ?? "") : display(v)
  }
  /// The bottom and the top of the graph. A spell can give a large number that moves little, such as a price.
  /// Its graph then shows only the part where the number moves, as a line without a fill.
  func range(_ frames: [Reading]) -> ClosedRange<Double> {
    if sensor.percent { return 0...100 }
    let values = frames.compactMap(value), high = values.max() ?? 1, low = values.min() ?? 0
    guard sensor == .spell else { return 0...max(1, high) }
    if low >= 0, low <= high * 0.6 { return 0...max(0.001, high) }
    let room = high > low ? (high - low) * 0.2 : max(1, abs(high) * 0.01)
    return (low - room)...(high + room)
  }
  var json: String {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return (try? String(decoding: e.encode(self), as: UTF8.self)) ?? ""
  }
  /// A copy to give to someone else: the wish and its spell, without a file on this Mac or a place in this window.
  var shared: Recipe {
    var copy = self
    (copy.file, copy.pane) = (nil, nil)
    return copy
  }
}
extension Recipe {
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    version = try c.decode(Int.self, forKey: .version)
    title = try c.decode(String.self, forKey: .title)
    sensor = try c.decode(Sensor.self, forKey: .sensor)
    processes = try c.decodeIfPresent([String].self, forKey: .processes) ?? []
    chart = try c.decodeIfPresent(String.self, forKey: .chart) ?? "area"
    file = try c.decodeIfPresent(String.self, forKey: .file)
    field = try c.decodeIfPresent(String.self, forKey: .field)
    unit = try c.decodeIfPresent(String.self, forKey: .unit)
    pane = try c.decodeIfPresent(String.self, forKey: .pane)
    symbol = try c.decodeIfPresent(String.self, forKey: .symbol)
    spell = try c.decodeIfPresent(Spell.self, forKey: .spell)
  }
}
struct Failure: LocalizedError, Equatable {
  let errorDescription: String?
  init(_ text: String) { errorDescription = text }
}
struct Suggestion: Identifiable, Equatable {
  var id: String { text }
  let text: String, recipe: Recipe
  /// Words that carry a wish but do not name what to measure.
  private static let filler: Set = [
    "busy", "computer", "do", "doing", "fast", "full", "left", "mac", "macbook", "quick",
    "a", "an", "and", "are", "at", "by", "can", "could", "current", "does", "for", "gauge", "give", "graph", "have", "how",
    "i", "in", "is", "it", "many", "me", "much", "my", "now", "of", "on", "over", "please", "right", "see", "show", "the",
    "this", "to", "track", "use", "used", "uses", "using", "want", "watch", "what", "widget", "wish", "with",
  ]
  func matches(_ query: String) -> Bool {
    let related: String
    switch recipe.sensor {
    case .download, .upload: related = "network internet traffic bandwidth wifi"
    case .memory, .swap: related = "memory ram pressure"
    case .gpu: related = "graphics processor"
    case .cpu, .processCPU: related = "cpu processor load processes"
    case .diskFree: related = "disk space storage capacity available free"
    case .diskRead, .diskWrite: related = "disk storage throughput io"
    case .battery: related = "battery charge level"
    case .macPower, .processPower, .gpuPower: related = "power watts energy consumption"
    case .agentPower: related = "agent power watts energy consumption claude codex"
    case .agentInstructions: related = "agent instructions ips work claude codex"
    case .agentEnergyPerInstruction: related = "agent energy nanojoules efficiency claude codex"
    case .agentPerformanceShare: related = "agent p-core pcore efficiency e-core claude codex"
    case .agentMemory: related = "agent ram claude codex"
    case .agentWrites: related = "agent disk storage written claude codex"
    case .memoryBandwidth: related = "dram ram traffic throughput"
    case .memoryStall: related = "dram ram latency stall bound"
    case .performanceClock: related = "p-core frequency ghz mhz speed cpu"
    case .gpuMemory: related = "metal vram ram model"
    case .newProcesses: related = "spawn fork launch"
    case .fileValue: related = "file json log custom sensor"
    case .spell: related = recipe.spell?.reads.contains("~/.codex/sessions") == true ? "agent claude codex llm" : ""
    }
    return telling(query).allSatisfy { (searchable + " " + related).contains($0) }
  }
  /// How many telling words of this idea the wish does not have. The closest idea comes first.
  func extra(_ query: String) -> Int {
    let words = telling(query)
    return telling(text).filter { word in !words.contains { word.contains($0) } }.count
  }
  private var searchable: String {
    ([text, recipe.title, recipe.sensor.rawValue] + recipe.processes).joined(separator: " ").lowercased()
  }
  private func telling(_ text: String) -> [Substring] {
    let words = text.lowercased().split { !($0.isLetter || $0.isNumber) }
    let telling = words.filter { !Self.filler.contains(String($0)) }
    return telling.isEmpty ? words : telling
  }
}
enum Wishes {
  /// Ideas that work on this Mac right now. A built-in reading becomes a gauge at once. A spell is shown first.
  static func ideas(_ reading: Reading?) -> [Suggestion] {
    var list = [Suggestion]()
    func add(_ text: String, _ title: String, _ sensor: Sensor, _ names: [String] = [], symbol: String? = nil) {
      list.append(
        Suggestion(text: text, recipe: Recipe(title: title, sensor: sensor, processes: names, symbol: symbol)))
    }
    func add(_ text: String, _ title: String, _ symbol: String, unit: String = "", chart: String = "line", _ spell: Spell) {
      list.append(
        Suggestion(
          text: text, recipe: Recipe(title: title, sensor: .spell, chart: chart, unit: unit, symbol: symbol, spell: spell)))
    }
    // The first ones join the chip with the agents. Each must have a value on this Mac.
    add("Watts that my agents burn", "Agent power", .agentPower, symbol: "bolt")
    add("Time that the performance cores wait for memory", "Memory stall", .memoryStall, symbol: "hourglass")
    add("Energy per instruction of my agents", "Energy per instruction", .agentEnergyPerInstruction, symbol: "bolt.circle")
    add("Unified memory bandwidth", "Memory bandwidth", .memoryBandwidth, symbol: "arrow.left.arrow.right.square")
    add("Agent work on the performance cores", "Agents on P cores", .agentPerformanceShare, symbol: "cpu")
    add("Instructions per second of my agents", "Agent instructions", .agentInstructions, symbol: "speedometer")
    add("Memory that my agents hold", "Agent memory", .agentMemory, symbol: "memorychip")
    add("Memory that the GPU holds", "GPU memory", .gpuMemory, symbol: "cube")
    add("SSD writes of the agents that run now", "Agent writes", .agentWrites, symbol: "internaldrive")
    add("New processes per second", "New processes", .newProcesses, symbol: "plus.square.on.square")
    add("Performance core clock", "P core clock", .performanceClock, symbol: "metronome")
    add("GPU power in watts", "GPU power", .gpuPower, symbol: "bolt")
    if providerExecutable("Claude Code") != nil || providerExecutable("Codex") != nil {
      list.append(Suggestion(text: "Energy per token that my agents write", recipe: Grimoire.energyPerToken))
      list.append(Suggestion(text: "Tokens per minute of all my agents", recipe: Grimoire.tokensPerMinute))
      list.append(Suggestion(text: "Context size of my newest session", recipe: Grimoire.context))
      list.append(Suggestion(text: "Prompt cache hits of my agents", recipe: Grimoire.cacheHits))
    }
    let runs = reading?.runs ?? [], agents = Dictionary(grouping: runs, by: \.agent).sorted { $0.value.count > $1.value.count }
    let apps = (reading?.power?.owners ?? []).filter { o in
      o.short == nil && o.system == nil && o.own != true && !runs.contains { $0.pid == o.pid }
    }
    if let agent = agents.first?.key {
      add("Watts that \(agent) uses", agent + " power", .processPower, [agent], symbol: "bolt")
    }
    if let app = apps.first { add("Watts that \(app.name) uses", app.name + " power", .processPower, [app.name], symbol: "bolt") }
    let projects = runs.map(\.directory).filter { $0.hasPrefix(NSHomeDirectory() + "/") }
    var seen = Set<String>()
    var later = [Suggestion]()
    for folder in projects where seen.count < 4 && seen.insert(folder).inserted {
      guard FileManager.default.fileExists(atPath: folder + "/.git") else { continue }
      let path = folder.replacingOccurrences(of: NSHomeDirectory(), with: "~")
      let name = URL(fileURLWithPath: folder).lastPathComponent
      let quoted = "~/'" + path.dropFirst(2).replacingOccurrences(of: "'", with: "'\\''") + "'"
      add(
        "Commits today in " + name, "Commits today · " + name, "arrow.triangle.branch",
        Spell(
          script: "cd \(quoted)\ngit rev-list --count --all --since=midnight", every: 60, reads: [path],
          note: "Counts the commits since midnight on every branch of \(name)."))
      add(
        "Uncommitted files in " + name, "Uncommitted · " + name, "doc.badge.ellipsis", unit: "files",
        Spell(
          script: "cd \(quoted)\ngit --no-optional-locks status --porcelain | wc -l", every: 30, reads: [path],
          note: "Counts the files in \(name) that git has not committed."))
      // One project is enough at the top of the list. The others wait until the words ask for them.
      if seen.count > 1 {
        later += list.suffix(2)
        list.removeLast(2)
      }
    }
    if providerFolders.contains(where: { FileManager.default.isExecutableFile(atPath: $0 + "/docker") }) {
      add(
        "Docker containers that run", "Docker containers", "shippingbox",
        Spell(
          script: "docker ps -q | wc -l", every: 15, reads: ["~/.docker"], network: true,
          note: "Counts the containers that Docker runs now."))
    }
    add(
      "Ports open to other machines", "Open ports", "door.left.hand.open", unit: "ports",
      Spell(
        script: "lsof -nP -iTCP -sTCP:LISTEN |\n  awk 'NR > 1 && $9 !~ /^(127\\.|\\[::1\\])/ { sub(/.*:/, \"\", $9); print $9 }' |\n  sort -u | wc -l",
        every: 30, note: "Counts the TCP ports of your processes that listen beyond this Mac."))
    add(
      "Ping to 1.1.1.1", "Ping", "dot.radiowaves.left.and.right", unit: "ms",
      Spell(
        script: "ping -c 1 -t 3 1.1.1.1 | sed -n 's/.*time=\\([0-9.]*\\).*/\\1/p'", every: 15, network: true,
        note: "Measures one round trip to Cloudflare at 1.1.1.1."))
    add(
      "Size of my Downloads folder", "Downloads folder", "arrow.down.circle", unit: "GB",
      Spell(
        script: "du -sk ~/Downloads | awk '{ printf \"%.2f\\n\", $1 / 1048576 }'", every: 300, reads: ["~/Downloads"],
        note: "Adds up everything in your Downloads folder."))
    add("Whole Mac power in watts", "Mac power", .macPower, symbol: "bolt")
    add("CPU used by compilers", "Compiler CPU", .processCPU, ["clang", "clang++", "swift-frontend", "rustc"], symbol: "hammer")
    add("Total CPU load", "CPU load", .cpu, symbol: "cpu")
    add("GPU utilization", "GPU utilization", .gpu, symbol: "cube")
    add("Download speed", "Download", .download, symbol: "arrow.down")
    add("Upload speed", "Upload", .upload, symbol: "arrow.up")
    add("Used memory", "Memory used", .memory, symbol: "memorychip")
    add("Swap used", "Swap used", .swap, symbol: "arrow.left.arrow.right")
    add("Free disk space", "Free disk space", .diskFree, symbol: "internaldrive")
    add("Disk writes per second", "Disk writes", .diskWrite, symbol: "square.and.arrow.down")
    add("Disk reads per second", "Disk reads", .diskRead, symbol: "square.and.arrow.up")
    add("Battery charge", "Battery charge", .battery, symbol: "battery.75percent")
    add("A number from a JSON file", "JSON value", .fileValue, symbol: "curlybraces")
    for (agent, _) in agents { add("CPU that \(agent) uses", agent + " CPU", .processCPU, [agent], symbol: "terminal") }
    for (agent, _) in agents.dropFirst() {
      add("Watts that \(agent) uses", agent + " power", .processPower, [agent], symbol: "bolt")
    }
    for app in apps.dropFirst() {
      add("Watts that \(app.name) uses", app.name + " power", .processPower, [app.name], symbol: "bolt")
    }
    for name in Set((reading?.processes ?? []).map(\.name)).sorted() {
      add("CPU used by " + name, name + " CPU", .processCPU, [name], symbol: "cpu")
    }
    list += later
    var texts = Set<String>()
    return list.filter { idea in
      // A chip that does not report a reading must not offer it.
      if let reading, idea.recipe.sensor.optional, idea.recipe.value(reading) == nil { return false }
      return texts.insert(idea.id).inserted
    }
  }

  /// The ideas that fit the words. A built-in reading comes before a spell, because it needs no approval.
  static func matches(_ words: String, _ reading: Reading?) -> [Suggestion] {
    ideas(reading).filter { $0.matches(words) }.enumerated().sorted {
      let (a, b) = ($0.element, $1.element)
      return (a.recipe.spell == nil ? 0 : 1, a.extra(words), $0.offset)
        < (b.recipe.spell == nil ? 0 : 1, b.extra(words), $1.offset)
    }.map(\.element)
  }

  /// Wishes that only an agent can grant. They show how far a wish can go.
  static func dreams(_ reading: Reading?) -> [String] {
    (reading?.battery == nil ? [] : ["Hours that a full battery runs only my agents"])
      + ["Agent watts for each watt of Google Chrome"]
      + (providerExecutable("Codex") == nil ? [] : ["Percent of my weekly Codex limit that is used"])
  }

  // MARK: The agent that writes spells

  static let providerFolders =
    [NSHomeDirectory() + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
    + (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":")
  /// The provider's command-line tool, if it is installed in a usual place.
  static func providerExecutable(_ provider: String) -> String? {
    let tool = provider == "Claude Code" ? "claude" : "codex"
    return providerFolders.map { $0 + "/" + tool }.first {
      FileManager.default.isExecutableFile(atPath: $0)
    }
  }

  static let instructions = """
    You write spells for GaugeMage, a macOS system monitor. A spell turns the user's wish into one live number on a gauge.
    Reply with exactly one JSON object and nothing else.

    First choice: a built-in reading. Reply {"title","sensor","processes","symbol"} with sensor one of cpu, gpu, memory, swap, diskFree, diskRead, diskWrite, download, upload, battery, macPower, gpuPower, gpuMemory (unified memory that the GPU holds), memoryBandwidth (GB/s), memoryStall (percent of time that the performance cores wait for memory), performanceClock (GHz), newProcesses (per second), agentPower (watts of all coding agents with all that they started), agentInstructions (billions per second), agentEnergyPerInstruction (nJ), agentPerformanceShare (percent of their instructions on performance cores), agentMemory, agentWrites (bytes to the SSD), processCPU, processPower. Use one only when it is exactly what the wish asks for. processCPU and processPower need "processes": the exact names of macOS processes, apps or coding agents, such as "node", "Docker" or "Claude Code".

    Otherwise: a script. Reply {"title","note","unit","symbol","script","every","reads","network","chart"}.
    - title: at most 28 characters, without the unit.
    - note: one short plain sentence that says what the script measures.
    - unit: a short unit such as "ms", "GB", "$" or "files". Use "" when the title already says what is counted.
    - symbol: the name of one fitting SF Symbol, such as "star" or "bitcoinsign.circle".
    - script: zsh for macOS on Apple silicon. It prints one number as its last line and finishes within 8 seconds. Keep it to a few readable lines. Use tools that come with macOS, such as curl, awk, sed, plutil, lsof, ps, pgrep, ioreg, sqlite3 and /usr/bin/python3, or a tool that the wish names. Do not use netstat, top or sudo: they do not work here.
    - every: seconds between runs, 5 to 3600. Use 60 or more on the internet, and more for slow scans or slow-changing values.
    - reads: the files or folders in the home folder that the script reads, as narrow as possible, for example ["~/Downloads"]. The rest of the home folder is closed. A * can end a name of at least 4 letters, such as "~/.claude*/projects".
    - network: true only when it uses the internet or a local service such as Docker or a dev server.
    - chart: "line", or "area" for an amount that starts at zero, or "bars" for counts.
    The number must be true. When a read fails, let the error go to stderr and print no number. Never print 0 or a guess for an unknown value, and never hide errors with 2>/dev/null or || echo 0.
    Sources that work here for wishes about the chip and about coding agents:
    - GaugeMage's own recording: ~/Library/Application Support/GaugeMage/History/*.jsonl, one JSON object per line every 2 seconds, about 10 KB each, one file per hour, the last name is the newest. Read only the last 4 MB of each of the two newest files. Allow this folder in reads. Fields: date (seconds since 2001-01-01 UTC), cpu and gpu (percent), memory, swap and gpuMemory (bytes), memoryBandwidth (GB/s), memoryStall (percent), clusterMHz, battery (percent), power.mac and power.gpu (watts), power.started (new processes per second), power.agents and power.owners. power.agents maps "Claude Code", "Codex" and other agents to {p, e, g, ip, ie, processes}: watts on the performance cores, on the efficiency cores and on the GPU, then billions of instructions per second on each kind of core. power.owners is a list of the biggest users, apps and agents, with name and the same fields; an app that is missing used very little. Lines from an older version have no power.agents: skip them. Single samples jump, so average the last 5 minutes by date, which is about 150 lines.
    - Sessions of Claude Code: ~/.claude*/projects/**/*.jsonl. Lines with type "assistant" have timestamp (ISO, UTC), isSidechain and message.id, message.model, message.usage {input_tokens, cache_read_input_tokens, cache_creation_input_tokens, output_tokens}. Lines with the same message.id repeat one answer: count it once.
    - Sessions of Codex: ~/.codex/sessions/**/*.jsonl. Lines with type "event_msg" and payload.type "token_count" have payload.info {total_token_usage, last_token_usage, model_context_window}, which can be null, and payload.rate_limits {primary, secondary} with used_percent and window_minutes, where 10080 minutes is the weekly limit.
    Session files can be larger than 1 GB. Choose them by modification time, read only the last 40 MB, skip lines without the field before you parse them, and accept that the first line can be cut. Use only the numbers and never the text.
    - ioreg -r -d 1 -w 0 -c AppleSmartBattery (Voltage in mV, AppleRawCurrentCapacity and AppleRawMaxCapacity in mAh, also on the power adapter, CycleCount; mAh * mV / 1e6 = Wh. Some values are nested and have no spaces around the =, so match "Name" *= *([0-9]+) in the text) and -c IOAccelerator (PerformanceStatistics); sysctl hw.perflevel0 and hw.perflevel1. powermetrics needs root and does not work.
    The script runs in a sandbox. It cannot write files, control apps, use AppleScript, or read passwords, keys and browser data. It must never print or send anything secret.
    If the wish cannot become one true number this way, reply {"error": "a short reason, then a similar wish that works"}.
    """

  struct Reply: Decodable {
    let title: String?, note: String?, unit: String?, symbol: String?, script: String?, chart: String?, error: String?
    let every: Double?, reads: [String]?, network: Bool?, processes: [String]?
    let sensor: String?
  }

  /// The recipe in an agent's answer. The app sets every limit itself and does not trust the answer.
  static func recipe(from answer: String) throws -> Recipe {
    guard let begin = answer.firstIndex(of: "{"), let end = answer.lastIndex(of: "}"), end >= begin,
      let reply = try? JSONDecoder().decode(Reply.self, from: Data(answer[begin...end].utf8))
    else { throw Failure("The answer was not a spell.") }
    if let error = reply.error { throw Failure(error) }
    var recipe = Recipe(
      title: String((reply.title ?? "Wish").prefix(40)), sensor: .spell,
      chart: ["area", "line", "bars"].contains(reply.chart ?? "") ? reply.chart! : "line",
      unit: reply.unit.map { String($0.prefix(12)) }, symbol: reply.symbol)
    if let script = reply.script {
      let network = reply.network ?? false
      recipe.spell = Spell(
        script: script.trimmingCharacters(in: .whitespacesAndNewlines),
        every: min(3600, max(network ? 15 : 5, Int(reply.every ?? 60))),
        reads: (reply.reads ?? []).map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 }, network: network,
        note: String((reply.note ?? "").prefix(200)))
    } else {
      guard let sensor = reply.sensor.flatMap(Sensor.init), sensor != .fileValue, sensor != .spell
      else { throw Failure("The answer was not a spell.") }
      recipe.sensor = sensor
      recipe.unit = nil
      recipe.processes = reply.processes ?? []
      recipe.pane = sensor.pane
    }
    try recipe.validate()
    return recipe
  }

  /// Matches the names in a wish to the names GaugeMage records, such as "Docker Desktop" to "Docker".
  static func resolve(_ recipe: Recipe, in reading: Reading?) -> Recipe {
    guard recipe.sensor.perProcess, let reading else { return recipe }
    let agents = Set((reading.runs ?? []).map(\.agent))
    let known = recipe.sensor == .processPower
      ? agents.union((reading.power?.owners ?? []).filter { $0.short == nil }.map(\.name)) : agents.union(reading.processCPU.keys)
    var names = [String]()
    for name in recipe.processes {
      let words = Set(name.lowercased().split { !($0.isLetter || $0.isNumber) })
      let match = known.contains(name) ? name
        : known.first { $0.lowercased() == name.lowercased() }
          ?? known.filter { Set($0.lowercased().split { !($0.isLetter || $0.isNumber) }).isSubset(of: words) }
            .max { $0.count < $1.count }
      if let match = match ?? (recipe.sensor == .processCPU ? name : nil), !names.contains(match) { names.append(match) }
    }
    var result = recipe
    result.processes = names.isEmpty ? recipe.processes : names
    return result
  }

  /// One question to the user's own agent. It has no tools, no files and no project, only the words of the wish.
  final class Question {
    private let process = Process(), lock = NSLock()
    private var stopped = false
    let provider: String
    init(_ provider: String) { self.provider = provider }

    func cancel() {
      lock.lock()
      defer { lock.unlock() }
      stopped = true
      if process.isRunning { process.terminate() }
    }

    /// It blocks until the agent answers. `broken` is a spell that failed, with its error, for a second attempt.
    func ask(_ wish: String, broken: (spell: Spell, error: String)? = nil) throws -> Recipe {
      let fm = FileManager.default
      guard let exe = Wishes.providerExecutable(provider) else {
        throw Failure("Install Claude Code or Codex and sign in. Then GaugeMage can grant any wish.")
      }
      var text = "Wish: " + wish
      if let broken {
        text += "\n\nYour earlier script did not work.\nScript:\n\(broken.spell.script)\nError: \(broken.error)\nWrite one that works."
      }
      let folder = fm.temporaryDirectory.appendingPathComponent("GaugeMage-" + UUID().uuidString)
      try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
      defer { try? fm.removeItem(at: folder) }
      let answer = folder.appendingPathComponent("answer"), errors = folder.appendingPathComponent("errors")
      for file in [answer, errors] { fm.createFile(atPath: file.path, contents: nil) }
      process.executableURL = URL(fileURLWithPath: exe)
      process.currentDirectoryURL = folder
      process.standardInput = FileHandle.nullDevice
      process.standardError = try FileHandle(forWritingTo: errors)
      var environment = ProcessInfo.processInfo.environment
      environment["PATH"] = Wishes.providerFolders.joined(separator: ":") + ":/usr/bin:/bin"
      process.environment = environment
      if provider == "Claude Code" {
        // Without the user's settings, hooks, tools and skills, an answer takes seconds.
        process.arguments = [
          "-p", "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands",
          "--no-session-persistence", "--model", "sonnet", "--effort", "low", "--output-format", "text",
          "--system-prompt", Wishes.instructions, text,
        ]
        process.standardOutput = try FileHandle(forWritingTo: answer)
      } else {
        process.arguments = [
          "exec", "--skip-git-repo-check", "--ephemeral", "--ignore-user-config", "-c", "model_reasoning_effort=low",
          "--sandbox", "read-only", "-o", answer.path, Wishes.instructions + "\n\n" + text,
        ]
        process.standardOutput = FileHandle.nullDevice
      }
      let finished = DispatchSemaphore(value: 0)
      process.terminationHandler = { _ in finished.signal() }
      lock.lock()
      if stopped {
        lock.unlock()
        throw CancellationError()
      }
      do { try process.run() } catch {
        lock.unlock()
        throw error
      }
      lock.unlock()
      if finished.wait(timeout: .now() + 100) == .timedOut {
        process.terminate()
        throw Failure(provider + " did not answer in 100 seconds.")
      }
      if stopped { throw CancellationError() }
      let said = (try? String(contentsOf: answer, encoding: .utf8)) ?? ""
      guard process.terminationStatus == 0 else {
        let why = (said + "\n" + ((try? String(contentsOf: errors, encoding: .utf8)) ?? ""))
          .split(whereSeparator: \.isNewline).last.map { String($0.prefix(160)) }
        throw Failure(provider + " did not answer. " + (why ?? "Open it once in Terminal and sign in."))
      }
      return try Wishes.recipe(from: said)
    }
  }
}
