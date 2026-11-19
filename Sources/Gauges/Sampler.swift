import Foundation
import IOKit
import IOKit.ps
import MacProbe
import SystemConfiguration

private func primaryInterface() -> String {
  for family in ["IPv4", "IPv6"] {
    if let state = SCDynamicStoreCopyValue(nil, "State:/Network/Global/\(family)" as CFString)
      as? [String: Any], let name = state["PrimaryInterface"] as? String
    {
      return name
    }
  }
  return ""
}
private func deviceStats(_ service: String, _ key: String) -> [[String: Any]] {
  var it: io_iterator_t = 0
  guard
    IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(service), &it)
      == KERN_SUCCESS
  else { return [] }
  defer { IOObjectRelease(it) }
  var out = [[String: Any]]()
  while true {
    let dev = IOIteratorNext(it)
    if dev == 0 { break }
    if let dict = IORegistryEntryCreateCFProperty(dev, key as CFString, kCFAllocatorDefault, 0)?
      .takeRetainedValue() as? [String: Any]
    {
      out.append(dict)
    }
    IOObjectRelease(dev)
  }
  return out
}
private func batteryLevel() -> Double? {
  guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
    let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
  else { return nil }
  for source in list {
    if let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
      let now = d["Current Capacity"] as? Double, let max = d["Max Capacity"] as? Double, max > 0
    {
      return now / max * 100
    }
  }
  return nil
}

final class Sampler {
  private var previousTicks = [UInt32](), previousTime = ProcessInfo.processInfo.systemUptime
  private var previousProcs = [Int32: (UInt64, UInt64)]()
  private var previousNet: (String, UInt64, UInt64)?, previousDisk: (Double, Double)?
  private let session = UUID(), traffic = TrafficSampler(), files = FileSampler()
  private var raw = [GMProcess](repeating: GMProcess(), count: max(4096, Int(procCount()) * 2))
  private static func procCount() -> Int32 { proc_listallpids(nil, 0) }
  func sample() -> Reading? {
    let now = ProcessInfo.processInfo.systemUptime
    let elapsed = now - previousTime
    previousTime = now
    var ticks = [UInt32](repeating: 0, count: 4 * 256)
    let count = Int(gm_cpu(&ticks, 256))
    guard count > 0 else { return nil }
    ticks = Array(ticks.prefix(count * 4))
    let valid = previousTicks.count == ticks.count && elapsed > 0 && elapsed < 15
    var user = 0.0
    var system = 0.0
    var all = 0.0
    var cores = [Double]()
    if valid {
      for i in 0..<count {
        let d = (0..<4).map { Double(ticks[i * 4 + $0] &- previousTicks[i * 4 + $0]) }
        let total = d.reduce(0, +)
        cores.append(total > 0 ? (total - d[2]) / total * 100 : 0)
        user += d[0] + d[3]
        system += d[1]
        all += total
      }
    }
    previousTicks = ticks
    let cap = raw.count
    let n = Int(gm_processes(&raw, Int32(cap)))
    var procs = [ProcRow]()
    var rollup = [String: Double]()
    var next = [Int32: (UInt64, UInt64)]()
    for i in 0..<n {
      var r = raw[i]
      next[r.pid] = (r.start, r.time_ns)
      guard valid, let prev = previousProcs[r.pid], prev.0 == r.start, r.time_ns >= prev.1 else {
        continue
      }
      let load = min(100, Double(r.time_ns - prev.1) / 1e9 / elapsed / Double(count) * 100)
      let name = withUnsafeBytes(of: &r.name) {
        String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
      }
      if load > 0 { rollup[name, default: 0] += load }
      procs.append(ProcRow(pid: r.pid, name: name, cpu: load, resident: Double(r.resident)))
    }
    previousProcs = next
    let busiest = procs.sorted { $0.cpu > $1.cpu }.prefix(24)
    let biggest = procs.sorted { $0.resident > $1.resident }.prefix(12)
    var seen = Set<Int32>()
    let rows = (Array(busiest) + biggest).filter { seen.insert($0.pid).inserted }
    let iface = primaryInterface()
    var rx: UInt64 = 0
    var tx: UInt64 = 0
    var down: Double?
    var up: Double?
    let net = gm_network(iface, &rx, &tx) != 0
    if net, valid, let prev = previousNet, prev.0 == iface, rx >= prev.1, tx >= prev.2 {
      down = Double(rx - prev.1) / elapsed
      up = Double(tx - prev.2) / elapsed
    }
    previousNet = net ? (iface, rx, tx) : nil
    let disks = deviceStats("IOBlockStorageDriver", "Statistics")
    let read = disks.compactMap { $0["Bytes (Read)"] as? Double }.reduce(0, +)
    let write = disks.compactMap { $0["Bytes (Write)"] as? Double }.reduce(0, +)
    var diskR: Double?
    var diskW: Double?
    if !disks.isEmpty, valid, let (r, w) = previousDisk, read >= r, write >= w {
      diskR = (read - r) / elapsed
      diskW = (write - w) / elapsed
    }
    previousDisk = disks.isEmpty ? nil : (read, write)
    guard valid, all > 0 else { return nil }
    let m = gm_memory()
    let free =
      (try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())[.systemFreeSize]
      as? NSNumber)?.doubleValue
    return Reading(
      date: Date(), session: session, cpu: (user + system) / all * 100, user: user / all * 100,
      system: system / all * 100, cores: cores, processes: rows, processCPU: rollup,
      memory: Double(m.active + m.wired + m.compressed), wired: Double(m.wired),
      compressed: Double(m.compressed), swap: Double(m.swap), pressure: Int(m.pressure),
      thermal: ProcessInfo.processInfo.thermalState.rawValue, interface: iface,
      received: net ? Double(rx) : nil, sent: net ? Double(tx) : nil, rx: down, tx: up,
      traffic: traffic.latest(), external: files.latest(), diskFree: free, diskRead: diskR,
      diskWrite: diskW,
      gpu: deviceStats("IOAccelerator", "PerformanceStatistics").compactMap {
        $0["Device Utilization %"] as? Double
      }.max(), battery: batteryLevel())
  }
}

// A suspended UI cannot block this process. Journal writes run on a separate, bounded queue.
func runSampler(parent: pid_t) throws {
  try Paths.prepare()
  let sampler = Sampler()
  let encoder = JSONEncoder()
  let writer = DispatchQueue(label: "GaugeMage.history", qos: .utility)
  let slots = DispatchSemaphore(value: 8)
  final class JournalStatus {
    private let lock = NSLock()
    private var warning: String?
    func get() -> String? {
      lock.lock()
      defer { lock.unlock() }
      return warning
    }
    func set(_ next: String?) {
      lock.lock()
      warning = next
      lock.unlock()
    }
  }
  let status = JournalStatus()
  var lastHour = -1
  while getppid() == parent {
    if var sample = sampler.sample() {
      sample.storageWarning = status.get()
      guard let data = try? encoder.encode(sample) else {
        Thread.sleep(forTimeInterval: 2)
        continue
      }
      let sampleDate = sample.date
      if slots.wait(timeout: .now()) == .success {
        writer.async {
          defer { slots.signal() }
          let hour = Int(sampleDate.timeIntervalSince1970) / 3600
          let file = Paths.history.appendingPathComponent("\(hour).jsonl")
          if !FileManager.default.fileExists(atPath: file.path) {
            FileManager.default.createFile(
              atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
          }
          do {
            let h = try FileHandle(forWritingTo: file)
            defer { try? h.close() }
            try h.seekToEnd()
            try h.write(contentsOf: data + Data([10]))
            status.set(nil)
          } catch { status.set("History writer failed: " + error.localizedDescription) }
        }
      } else {
        status.set("History writer is behind. Some samples could not be saved.")
      }
      if lastHour != Int(sampleDate.timeIntervalSince1970) / 3600 {
        lastHour = Int(sampleDate.timeIntervalSince1970) / 3600
        let cutoff = lastHour - 24
        writer.async {
          for url
            in (try? FileManager.default.contentsOfDirectory(
              at: Paths.history, includingPropertiesForKeys: nil)) ?? []
          where url.pathExtension == "jsonl"
            && (Int(url.deletingPathExtension().lastPathComponent) ?? Int.max) < cutoff
          { try? FileManager.default.removeItem(at: url) }
        }
      }
      // Datagram boundaries let us drop a frame safely while the reader is suspended.
      data.withUnsafeBytes { ptr in
        _ = send(STDOUT_FILENO, ptr.baseAddress, ptr.count, MSG_DONTWAIT)
      }
    }
    Thread.sleep(forTimeInterval: 2)
  }
  writer.sync {}
}
