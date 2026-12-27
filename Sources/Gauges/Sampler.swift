import Foundation
import IOKit
import IOKit.ps
import MacProbe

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

/// Activity Monitor's memory pressure: 100 minus the kernel's memory status level.
private func memoryPressurePercent() -> Double? {
  var level: Int32 = 0
  var size = MemoryLayout<Int32>.size
  guard sysctlbyname("kern.memorystatus_level", &level, &size, nil, 0) == 0, (0...100).contains(level)
  else { return nil }
  return Double(100 - level)
}

final class Sampler {
  private let clocks = gm_clocks_open(), dram = gm_dram_open()
  private let power = PowerMeter()
  let efficiency = EfficiencyCores(file: Paths.root.appendingPathComponent("EfficiencyCores.json"))
  /// The owner, start time and parent of each process in the latest sample.
  private var owner = [Int32: Int32](), starts = [Int32: UInt64](), parents = [Int32: Int32]()

  /// Holds or releases an owner now, from the latest sample's processes.
  func setEfficiency(_ pid: Int32, _ on: Bool) {
    if on { efficiency.hold(pid, start: starts[pid]) } else { efficiency.release(pid) }
    efficiency.apply(owner: owner, starts: starts, parents: parents)
  }
  deinit {
    gm_clocks_close(clocks)
    gm_dram_close(dram)
  }
  private var previousTicks = [UInt32](), previousTime = ProcessInfo.processInfo.systemUptime
  private var previousProcs = [Int32: (UInt64, UInt64, UInt64)]()
  private var fullNames = [Int32: (start: UInt64, name: String)]()
  private let network = NetworkLinks()
  private var previousSwapouts: UInt64?
  private var previousDisk: (Double, Double)?
  private let session = UUID(), traffic = TrafficSampler(), files = FileSampler()
  private let runs = RunTracker()
  /// Bytes per second by pid in the latest nettop sample, and in the sample before it.
  private var rates: (date: Date, now: [Int32: Double], before: [Int32: Double])?
  private var raw = [GMProcess](repeating: GMProcess(), count: max(4096, Int(procCount()) * 2))
  private static func procCount() -> Int32 { proc_listallpids(nil, 0) }
  func sample() -> Reading? {
    let now = ProcessInfo.processInfo.systemUptime
    let clusterMHz = gm_clocks_sample(clocks) as? [String: Double]
    let memoryUse = gm_dram_sample(dram)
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
    var next = [Int32: (UInt64, UInt64, UInt64)]()
    var tree = [RunProcess]()
    tree.reserveCapacity(n)
    for i in 0..<n {
      var r = raw[i]
      next[r.pid] = (r.start, r.time_ns, r.written)
      // Bytes written to disk since the last sample. A process seen for the first time counts all
      // of its writes, so a session's total includes what it wrote before GaugeMage started.
      let before = previousProcs[r.pid].flatMap { $0.0 == r.start && r.written >= $0.2 ? $0.2 : nil }
      let wrote = Double(r.written - (before ?? 0))
      var name = withUnsafeBytes(of: &r.name) {
        String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
      }
      // The kernel keeps 32 bytes of a name. The executable path has the rest.
      if name.utf8.count >= 30 {
        if let full = fullNames[r.pid], full.start == r.start {
          name = full.name
        } else {
          var path = [CChar](repeating: 0, count: 4096)
          let last =
            proc_pidpath(r.pid, &path, UInt32(path.count)) > 0
            ? URL(fileURLWithPath: String(cString: path)).lastPathComponent : ""
          if last.hasPrefix(name) { name = last }
          fullNames[r.pid] = (r.start, name)
        }
      }
      guard valid, let prev = previousProcs[r.pid], prev.0 == r.start, r.time_ns >= prev.1 else {
        tree.append(
          RunProcess(pid: r.pid, ppid: r.ppid, name: name, load: 0, resident: Double(r.resident), wrote: wrote))
        continue
      }
      let load = min(100, Double(r.time_ns - prev.1) / 1e9 / elapsed / Double(count) * 100)
      tree.append(
        RunProcess(pid: r.pid, ppid: r.ppid, name: name, load: load, resident: Double(r.resident), wrote: wrote))
      if load > 0 { rollup[name, default: 0] += load }
      procs.append(ProcRow(pid: r.pid, name: name, cpu: load, resident: Double(r.resident)))
    }
    previousProcs = next
    fullNames = fullNames.filter { next[$0.key] != nil }
    var flows = traffic.latest()
    if let flows, flows.date != rates?.date {
      var now = [Int32: Double]()
      for row in flows.rows {
        if let id = Int32(trafficName(row.name).pid) { now[id, default: 0] += row.down + row.up }
      }
      rates = (flows.date, now, rates?.now ?? [:])
    }
    // A run that streams its model's reply works even when its CPU is low. It must stream in two
    // samples in a row, so an idle agent's keepalive burst does not count.
    var streamed = [Int32: Double]()
    if let rates, Date().timeIntervalSince(rates.date) < 12 {
      for (pid, rate) in rates.now { streamed[pid] = min(rate, rates.before[pid] ?? 0) }
    }
    let runReadings = runs.sample(tree, cores: count, network: streamed)
    for i in procs.indices { procs[i].run = runs.owner[procs[i].pid] }
    let recovered = !starts.isEmpty
    starts = next.mapValues { $0.0 }
    parents = Dictionary(tree.map { ($0.pid, $0.ppid) }, uniquingKeysWith: { first, _ in first })
    if !recovered { efficiency.recover(starts: starts, parents: parents) }
    power.watched = files.watched()
    let energy = power.sample(
      rows: raw[0..<n], tree: tree, agents: runs.owner,
      kinds: Dictionary(runReadings.map { ($0.pid, $0.agent) }, uniquingKeysWith: { first, _ in first }),
      held: efficiency.owners, elapsed: valid ? elapsed : 0)
    owner = energy.owner
    efficiency.apply(owner: owner, starts: starts, parents: parents)
    // nettop shortens names. Use the process table's name for the same pid, and its run.
    if let rows = flows?.rows {
      var names = [Int32: String]()
      for p in tree { names[p.pid] = p.name }
      flows?.rows = rows.map { row in
        let (short, pid) = trafficName(row.name)
        guard let id = Int32(pid) else { return row }
        return TrafficRow(
          name: (names[id] ?? short) + "." + pid, down: row.down, up: row.up, run: runs.owner[id])
      }
    }
    let busiest = procs.sorted { $0.cpu > $1.cpu }.prefix(24)
    let biggest = procs.sorted { $0.resident > $1.resident }.prefix(12)
    var seen = Set<Int32>()
    let rows = (Array(busiest) + biggest).filter { seen.insert($0.pid).inserted }
    let (links, defaultDevice) = network.sample(now: now, elapsed: elapsed)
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
    let m = gm_memory()
    let swapouts = m.has_vm_stats == 0 ? nil : m.swapouts
    var swapRate: Double?
    if valid, let swapouts, let previousSwapouts, swapouts >= previousSwapouts {
      swapRate = Double(swapouts - previousSwapouts) / elapsed
    }
    previousSwapouts = swapouts
    guard valid, all > 0 else { return nil }
    let storage = try? FileManager.default.attributesOfFileSystem(forPath: "/System/Volumes/Data")
    let free = (storage?[.systemFreeSize] as? NSNumber)?.doubleValue
    let capacity = (storage?[.systemSize] as? NSNumber)?.doubleValue
    let gpu = deviceStats("IOAccelerator", "PerformanceStatistics")
    func tenth(_ v: Double) -> Double? { v >= 0 ? (v * 10).rounded() / 10 : nil }
    return Reading(
      date: Date(), session: session, cpu: (user + system) / all * 100, user: user / all * 100,
      system: system / all * 100, cores: cores, processes: rows, processCPU: rollup,
      memory: Double(m.active + m.wired + m.compressed), wired: Double(m.wired),
      compressed: Double(m.compressed), swap: Double(m.swap), pressure: Int(m.pressure),
      thermal: ProcessInfo.processInfo.thermalState.rawValue,
      interface: links.map(\.device).joined(separator: " + "),
      received: links.isEmpty ? nil : links.reduce(0) { $0 + Double($1.received) },
      sent: links.isEmpty ? nil : links.reduce(0) { $0 + Double($1.sent) },
      rx: links.combined(\.down), tx: links.combined(\.up), links: links,
      defaultDevice: defaultDevice, clusterMHz: clusterMHz,
      traffic: flows, trafficFailure: traffic.failure(), external: files.latest(), fizzled: files.problems(), swapOutPagesPerSecond: swapRate,
      pressurePercent: memoryPressurePercent(), memoryBandwidth: tenth(memoryUse.bandwidth),
      memoryStall: tenth(memoryUse.stall), gpuMemory: gpu.compactMap { $0["In use system memory"] as? Double }.max(),
      power: energy.reading, runs: runReadings, diskCapacity: capacity, diskFree: free,
      diskRead: diskR,
      diskWrite: diskW,
      gpu: gpu.compactMap { $0["Device Utilization %"] as? Double }.max(), battery: batteryLevel())
  }
}

/// The process names the journal keeps CPU for: the 32 busiest, and every name a saved
/// gauge watches. The live stream to the app keeps every name.
final class JournalNames {
  private var watched = Set<String>()
  private var checked = Date.distantPast
  func slim(_ all: [String: Double]) -> [String: Double] {
    if Date().timeIntervalSince(checked) > 60 {
      checked = Date()
      let files =
        (try? FileManager.default.contentsOfDirectory(
          at: Paths.recipes, includingPropertiesForKeys: nil)) ?? []
      watched = Set(
        files.filter { $0.pathExtension == "json" }.compactMap {
          try? JSONDecoder().decode(Recipe.self, from: Data(contentsOf: $0))
        }.flatMap(\.processes))
    }
    var kept = [String: Double]()
    for (name, load) in all.sorted(by: { $0.value > $1.value }).prefix(32) { kept[name] = load }
    for name in watched { if let load = all[name] { kept[name] = load } }
    return kept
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
  let names = JournalNames()
  /// The run details of the last full line queued for the journal.
  var lastDetails: [RunReading]?
  var lastHour = -1
  var deadline = ProcessInfo.processInfo.systemUptime
  var pendingWake: (date: Date, delay: Double)?
  var open = true
  while open, getppid() == parent {
    let tick = ProcessInfo.processInfo.systemUptime
    let delay = max(0, tick - deadline)
    let wakeDate = Date()
    deadline = tick + 2
    defer {
      open = waitForCommands(until: deadline) { sampler.setEfficiency($0, $1) }
    }
    if var sample = sampler.sample() {
      // After a long stall, CPU deltas need a new baseline. Keep the actual wake time.
      if let wake = pendingWake, wake.delay > delay {
        sample.recorderDelay = wake.delay
        sample.recorderDelayDate = wake.date
      } else {
        sample.recorderDelay = delay
        sample.recorderDelayDate = wakeDate
      }
      pendingWake = nil
      sample.storageWarning = status.get()
      guard let data = try? encoder.encode(sample) else {
        continue
      }
      let sampleDate = sample.date
      let hour = Int(sampleDate.timeIntervalSince1970) / 3600
      // The app gets the full sample. The journal line is slimmer: CPU for the names that
      // matter, and run numbers alone while no run changed since the last full line. Each
      // hour file starts with full runs, so a file reads back on its own.
      var line = sample
      line.processCPU = names.slim(sample.processCPU)
      if let runs = sample.runs {
        // Runs are sorted by state and CPU, so compare their details in pid order.
        let details = runs.map(\.details).sorted { $0.pid < $1.pid }
        if hour == lastHour && status.get() == nil && details == lastDetails {
          line.runs = nil
          line.runLoads = runs.map(\.load)
        } else {
          lastDetails = details
        }
      }
      guard let journal = try? encoder.encode(line) else { continue }
      if slots.wait(timeout: .now()) == .success {
        writer.async {
          defer { slots.signal() }
          let file = Paths.history.appendingPathComponent("\(hour).jsonl")
          if !FileManager.default.fileExists(atPath: file.path) {
            FileManager.default.createFile(
              atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
          }
          do {
            let h = try FileHandle(forWritingTo: file)
            defer { try? h.close() }
            try h.seekToEnd()
            try h.write(contentsOf: journal + Data([10]))
            status.set(nil)
          } catch { status.set("History writer failed: " + error.localizedDescription) }
        }
      } else {
        // This line is lost, so the next one must carry full runs again.
        lastDetails = nil
        status.set("History writer is behind. Some samples could not be saved.")
      }
      if lastHour != hour {
        lastHour = hour
        // The app shows 15 minutes, so the current and the previous hour are enough.
        let cutoff = lastHour - 1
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
    } else if delay > (pendingWake?.delay ?? 0) {
      pendingWake = (wakeDate, delay)
    }
  }
  sampler.efficiency.releaseAll()
  writer.sync {}
}

/// Waits for the next sample. Until then it runs each `hold <pid>` or `free <pid>` line from the
/// app. Returns false when the app closed the pipe, so the recorder ends and releases every process.
private func waitForCommands(until deadline: Double, run: (Int32, Bool) -> Void) -> Bool {
  while true {
    let remaining = deadline - ProcessInfo.processInfo.systemUptime
    guard remaining > 0 else { return true }
    var input = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
    guard poll(&input, 1, Int32((remaining * 1000).rounded(.up))) > 0 else { continue }
    var bytes = [UInt8](repeating: 0, count: 4096)
    let count = read(STDIN_FILENO, &bytes, bytes.count)
    guard count > 0 else { return false }
    for line in String(decoding: bytes.prefix(count), as: UTF8.self).split(separator: "\n") {
      let words = line.split(separator: " ")
      if words.count == 2, let pid = Int32(words[1]) { run(pid, words[0] == "hold") }
    }
  }
}
