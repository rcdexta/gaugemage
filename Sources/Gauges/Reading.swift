import Foundation

struct ProcRow: Codable, Identifiable {
  var id: Int32 { pid }
  let pid: Int32, name: String, cpu: Double, resident: Double
}
struct Reading: Codable, Identifiable {
  var id: Date { date }
  let date: Date, session: UUID
  let cpu: Double, user: Double, system: Double, cores: [Double], processes: [ProcRow]
  let processCPU: [String: Double]
  let memory: Double, wired: Double, compressed: Double, swap: Double, pressure: Int, thermal: Int
  let interface: String, received: Double?, sent: Double?, rx: Double?, tx: Double?
  var links: [LinkReading]? = nil
  var networkLabel: String {
    guard let links else { return interface.isEmpty ? "Unavailable" : interface }
    return links.isEmpty
      ? "No active links"
      : links.map { $0.transport + " (" + $0.device + ")" }.joined(separator: " + ")
  }
  var networkSymbol: String? {
    guard
      let busiest = links?.max(by: {
        ($0.down ?? 0) + ($0.up ?? 0) < ($1.down ?? 0) + ($1.up ?? 0)
      })
    else { return nil }
    if busiest.transport.contains("Ethernet") { return "cable.connector.horizontal" }
    if busiest.transport == "Wi-Fi" { return "wifi" }
    return nil
  }
  var traffic: TrafficSample? = nil
  var external: [String: Double]? = nil
  var storageWarning: String? = nil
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
func pct(_ value: Double?) -> String { value.map { String(format: "%.1f%%", $0) } ?? "—" }
let timeFormat: DateFormatter = {
  let f = DateFormatter()
  f.dateFormat = "HH:mm:ss"
  return f
}()
