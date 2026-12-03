import Foundation

enum Sensor: String, Codable, CaseIterable {
  case cpu, processCPU, download, upload, memory, swap, diskFree, diskRead, diskWrite, gpu, battery,
    fileValue
  var percent: Bool { [.cpu, .processCPU, .gpu, .battery].contains(self) }
  var perSecond: Bool { [.download, .upload, .diskRead, .diskWrite].contains(self) }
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
  var owningPane: String { pane.flatMap { Model.builtInSignals.contains($0) ? $0 : nil } ?? "Overview" }
  var sourceKey: String { (file ?? "") + "\u{1f}" + (field ?? "") }
  func validate() throws {
    guard version == 1, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      title.count <= 80, ["area", "line", "bars"].contains(chart), processes.count <= 64,
      processes.allSatisfy({ !$0.isEmpty && $0.count <= 128 }),
      sensor != .processCPU || !processes.isEmpty
    else { throw Failure("Check the title, sensor, process names and chart style.") }
  }
  func validateFile() throws {
    guard
      sensor != .fileValue
        || (file?.hasPrefix("/") == true && !(field ?? "").isEmpty && (unit ?? "").count <= 24)
    else { throw Failure("Choose a JSON file and a numeric field.") }
  }
  func value(_ s: Reading) -> Double? {
    switch sensor {
    case .fileValue: return s.external?[sourceKey]
    case .cpu: return s.cpu
    case .processCPU: return Set(processes).reduce(0) { $0 + (s.processCPU[$1] ?? 0) }
    case .download: return s.rx
    case .upload: return s.tx
    case .memory: return s.memory
    case .swap: return s.swap
    case .diskFree: return s.diskFree
    case .diskRead: return s.diskRead
    case .diskWrite: return s.diskWrite
    case .gpu: return s.gpu
    case .battery: return s.battery
    }
  }
  func display(_ v: Double?) -> String {
    if sensor == .fileValue {
      return v.map { String(format: "%.2f", $0) + " " + (unit ?? "") } ?? "—"
    }
    return sensor.percent ? pct(v) : sensor.perSecond ? rate(v) : bytes(v)
  }
  var json: String {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys]
    return (try? String(decoding: e.encode(self), as: UTF8.self)) ?? ""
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
  }
}
struct Failure: LocalizedError {
  let errorDescription: String?
  init(_ text: String) { errorDescription = text }
}
struct Suggestion: Identifiable {
  var id: String { text }
  let text: String, recipe: Recipe
  func matches(_ query: String) -> Bool {
    let related: String
    switch recipe.sensor {
    case .download, .upload: related = "network internet traffic bandwidth wifi"
    case .memory, .swap: related = "memory ram pressure"
    case .gpu: related = "graphics processor"
    case .cpu, .processCPU: related = "cpu processor load processes"
    case .diskFree: related = "disk space storage capacity available free"
    case .diskRead, .diskWrite: related = "disk storage throughput io"
    case .battery: related = "battery charge power"
    case .fileValue: related = "file json log custom sensor"
    }
    let searchable = ([text, recipe.title, recipe.sensor.rawValue, related] + recipe.processes)
      .joined(separator: " ").lowercased()
    return query.lowercased().split(whereSeparator: { $0.isWhitespace }).allSatisfy {
      searchable.contains($0)
    }
  }
}
enum Wishes {
  static func suggestions(view: String, process: String?, query: String, names: [String] = [])
    -> [Suggestion]
  {
    var list = [Suggestion]()
    func add(_ text: String, _ title: String, _ sensor: Sensor, _ names: [String] = []) {
      list.append(
        Suggestion(text: text, recipe: Recipe(title: title, sensor: sensor, processes: names)))
    }
    if view == "Network" {
      add("Graph my download speed", "Download", .download)
      add("Track upload bandwidth", "Upload", .upload)
    }
    if view == "Disk Space" {
      add("Track free disk space", "Free disk space", .diskFree)
      add("Graph disk writes per second", "Disk writes", .diskWrite)
    }
    if view == "Memory" {
      add("Show swap usage over time", "Swap used", .swap)
      add("Graph used memory", "Memory used", .memory)
    }
    if let p = process { add("Watch CPU used by " + p, p + " CPU", .processCPU, [p]) }
    add(
      "Track my compiler jobs", "Compiler CPU", .processCPU,
      ["clang", "clang++", "swift-frontend", "rustc"])
    add("Graph disk writes per second", "Disk writes", .diskWrite)
    add("Graph my download speed", "Download", .download)
    add("Track upload bandwidth", "Upload", .upload)
    add("Show swap usage over time", "Swap used", .swap)
    add("Graph used memory", "Memory used", .memory)
    add("Watch GPU utilization", "GPU utilization", .gpu)
    add("Track battery charge", "Battery charge", .battery)
    add("Track free disk space", "Free disk space", .diskFree)
    add("Graph disk reads per second", "Disk reads", .diskRead)
    add("Watch total CPU load", "CPU load", .cpu)
    add("Watch a number from a JSON log", "JSON measurement", .fileValue)
    for name in names.prefix(100) {
      add("Watch CPU used by " + name, name + " CPU", .processCPU, [name])
    }
    var seen = Set<String>()
    return list.filter { item in
      return seen.insert(item.id).inserted && item.matches(query)
    }
  }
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
  static func providerRecipe(_ wish: String, provider: String) throws -> Recipe {
    let fm = FileManager.default
    let candidates = providerFolders
    let tool = provider == "Claude Code" ? "claude" : "codex"
    guard let exe = providerExecutable(provider)
    else { throw Failure("Install and sign into " + provider + " to draft a custom wish.") }
    let dir = fm.temporaryDirectory.appendingPathComponent("GaugeMage-" + UUID().uuidString)
    try fm.createDirectory(
      at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: dir) }
    let prompt = """
      Create a GaugeMage sensor recipe for the following wish. Return only one JSON object.
      Properties: version (integer 1), title (string), sensor (one of \(Sensor.allCases.map(\.rawValue).joined(separator:", "))), processes (array of exact macOS process names used only for processCPU), chart (line, area, or bars).
      For a numeric value in a local JSON log, use fileValue and include field (dot-separated numeric field) and unit. The app will ask the user to pick the file. Never provide a file path. Use only sensors listed here. If impossible return {"error":"short reason"}. No tools, code execution or filesystem exploration. Wish: \(wish)
      """
    let proc = Process()
    let out = dir.appendingPathComponent("reply")
    fm.createFile(atPath: out.path, contents: nil)
    let file = try FileHandle(forWritingTo: out)
    defer { try? file.close() }
    proc.executableURL = URL(fileURLWithPath: exe)
    proc.currentDirectoryURL = dir
    proc.standardInput = FileHandle.nullDevice
    proc.standardError = FileHandle.nullDevice
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = candidates.joined(separator: ":") + ":/usr/bin:/bin"
    proc.environment = env
    if tool == "codex" {
      proc.arguments = [
        "exec", "--skip-git-repo-check", "--ephemeral", "--ignore-user-config", "--sandbox",
        "read-only", "-o", out.path, prompt,
      ]
      proc.standardOutput = FileHandle.nullDevice
    } else {
      proc.arguments = [
        "-p", "--tools", "", "--strict-mcp-config", "--output-format", "text", prompt,
      ]
      proc.standardOutput = file
    }
    let finished = DispatchSemaphore(value: 0)
    proc.terminationHandler = { _ in finished.signal() }
    try proc.run()
    if finished.wait(timeout: .now() + 100) == .timedOut {
      proc.terminate()
      throw Failure(provider + " timed out. Your existing gauges are still collecting.")
    }
    guard proc.terminationStatus == 0 else {
      throw Failure(
        provider + " could not complete the wish. Check its local sign-in and usage limits.")
    }
    let response = try String(contentsOf: out, encoding: .utf8)
    guard let begin = response.firstIndex(of: "{"), let end = response.lastIndex(of: "}"),
      end >= begin
    else { throw Failure("The provider returned no recipe.") }
    let data = Data(response[begin...end].utf8)
    if let msg = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"]
      as? String
    {
      throw Failure(msg)
    }
    var recipe = try JSONDecoder().decode(Recipe.self, from: data)
    recipe.file = nil
    try recipe.validate()
    return recipe
  }
}
