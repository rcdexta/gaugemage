import Foundation

struct ProcRow: Codable, Identifiable {
  var id: Int32 { pid }
  let pid: Int32, name: String, cpu: Double, resident: Double
  /// The agent run whose process tree contains this process.
  var run: Int32? = nil
}
struct Reading: Codable, Identifiable {
  var id: Date { date }
  let date: Date, session: UUID
  let cpu: Double, user: Double, system: Double, cores: [Double], processes: [ProcRow]
  /// CPU per process name. History lines keep only the busiest names and the watched ones.
  var processCPU: [String: Double]
  let memory: Double, wired: Double, compressed: Double, swap: Double, pressure: Int, thermal: Int
  let interface: String, received: Double?, sent: Double?, rx: Double?, tx: Double?
  var links: [LinkReading]? = nil
  // nil means this recording has no route metadata. An empty name means no default route.
  var defaultDevice: String? = nil
  var clusterMHz: [String: Double]? = nil
  private var routedLink: LinkReading? { links?.first { $0.device == defaultDevice } }
  var routeLabel: String? {
    guard let defaultDevice else { return nil }
    if defaultDevice.isEmpty { return "No default route" }
    return routedLink.map { $0.transport + " (" + $0.device + ")" } ?? defaultDevice
  }
  var networkLabel: String {
    guard let links else { return interface.isEmpty ? "Unavailable" : interface }
    return links.isEmpty
      ? "No active links"
      : links.map { $0.transport + " (" + $0.device + ")" }.joined(separator: " + ")
  }
  var networkSymbol: String? {
    guard let defaultDevice, !defaultDevice.isEmpty else { return nil }
    if routedLink?.transport.contains("Ethernet") == true { return "cable.connector.horizontal" }
    if routedLink?.transport == "Wi-Fi" { return "wifi" }
    return "network"
  }
  var traffic: TrafficSample? = nil
  /// Why per-process traffic is unavailable. nil when nettop works, and in older recordings.
  var trafficFailure: String? = nil
  var external: [String: Double]? = nil
  /// Why a spell gave no number, by its source key.
  var fizzled: [String: String]? = nil
  var recorderDelayDate: Date? = nil
  var recorderDelay: Double? = nil, swapOutPagesPerSecond: Double? = nil
  /// Memory pressure in percent, as Activity Monitor shows it. nil in older recordings.
  var pressurePercent: Double? = nil
  var storageWarning: String? = nil
  /// Traffic of the unified memory in GB/s, and the percent of their time awake that the performance
  /// cores wait for memory. nil when this chip does not report it, and in older recordings.
  var memoryBandwidth: Double? = nil, memoryStall: Double? = nil
  /// Memory that the GPU holds, for example for a local model.
  var gpuMemory: Double? = nil
  /// nil means this recording predates power measurement.
  var power: PowerReading? = nil
  /// nil means this recording predates run tracking.
  var runs: [RunReading]? = nil
  /// History lines only: run numbers in place of runs. See RunReading.expand.
  var runLoads: [RunLoad]? = nil
  var diskCapacity: Double? = nil
  let diskFree: Double?, diskRead: Double?, diskWrite: Double?, gpu: Double?, battery: Double?
}
enum Paths {
  static let root =
    ProcessInfo.processInfo.environment["GAUGEMAGE_DATA_DIRECTORY"].map {
      URL(fileURLWithPath: $0, isDirectory: true)
    }
    ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("GaugeMage", isDirectory: true)
  static let history = root.appendingPathComponent("History")
  static let recipes = root.appendingPathComponent("Gauges")
  static func prepare() throws {
    for url in [history, recipes] {
      try FileManager.default.createDirectory(
        at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
  }
}
func bytes(_ value: Double?) -> String {
  guard let value else { return "—" }
  for (factor, unit) in [(1e12, "TB"), (1e9, "GB"), (1e6, "MB"), (1e3, "KB")] where value >= factor
  {
    return String(format: value / factor >= 100 ? "%.0f %@" : "%.1f %@", value / factor, unit)
  }
  return String(format: "%.0f B", value)
}
func rate(_ value: Double?) -> String { value.map { bytes($0) + "/s" } ?? "—" }
/// "31 W" from 10 W up, "4.2 W" below it, and "80 mW" for a trickle.
func watts(_ value: Double?) -> String {
  guard let value else { return "—" }
  if value >= 9.95 { return String(format: "%.0f W", value) }
  if value >= 0.0995 { return String(format: "%.1f W", value) }
  return String(format: "%.0f mW", max(0, value) * 1000)
}
func pct(_ value: Double?) -> String { value.map { String(format: "%.1f%%", $0) } ?? "—" }
let timeFormat: DateFormatter = {
  let f = DateFormatter()
  f.dateFormat = "HH:mm:ss"
  return f
}()
