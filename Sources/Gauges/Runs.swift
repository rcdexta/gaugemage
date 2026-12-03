import Foundation
import MacProbe

/// One Claude Code or Codex session, measured as the agent process and all of its descendants.
struct RunReading: Codable, Identifiable, Equatable {
  var id: String { agent + "-" + String(pid) + "-" + String(Int(started.timeIntervalSince1970)) }
  let pid: Int32, agent: String, directory: String, started: Date
  /// Percent of the whole Mac, summed over the process tree, like every other CPU figure.
  let cpu: Double, resident: Double, processes: Int
  /// The descendant that led measured CPU in this sample.
  var busiest: String? = nil
  /// "waiting" for approval, "input" requested, "active", or "idle".
  let state: String
  var since: Date? = nil
  var tool: String? = nil
  /// True when an installed hook reported this run. Approval state is only known with a hook.
  var hooked: Bool? = nil
  /// A wait for approval that began within the last hour. Older waits are usually
  /// sessions left open, so they stay in the Runs list but do not raise the banner.
  func waitsNow(at date: Date) -> Bool {
    state == "waiting" && (since.map { date.timeIntervalSince($0) < 3600 } ?? true)
  }
  /// Everything except what changes from sample to sample: the numbers and the state, which
  /// flips between active and idle often. When any run's details change, the next history
  /// line writes the full runs again.
  var details: RunReading { with(RunLoad(p: pid, c: 0, r: 0, n: 0, s: "")) }
  var load: RunLoad {
    RunLoad(p: pid, c: cpu, r: resident, n: processes, s: state, b: busiest, w: since)
  }
  func with(_ load: RunLoad) -> RunReading {
    RunReading(
      pid: pid, agent: agent, directory: directory, started: started, cpu: load.c,
      resident: load.r, processes: load.n, busiest: load.b, state: load.s, since: load.w,
      tool: tool, hooked: hooked)
  }
  /// The full runs of a slim history line: the last full line's details, matched by pid, with
  /// this line's loads in this line's order. nil when a load has no details, so a mismatch
  /// never shows wrong numbers.
  static func expand(_ details: [RunReading]?, _ loads: [RunLoad]) -> [RunReading]? {
    guard let details else { return nil }
    let byPid = Dictionary(details.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
    let runs = loads.compactMap { load in byPid[load.p].map { $0.with(load) } }
    return runs.count == loads.count ? runs : nil
  }
  /// The folder name. Generic checkout folders such as worktree also show their parent.
  var project: String {
    #if DEBUG
      if let demo = DemoNames.project(directory) { return demo }
    #endif
    let url = URL(fileURLWithPath: directory)
    let name = url.lastPathComponent
    guard ["worktree", "repo", "src", "workspace", "checkout"].contains(name.lowercased()) else { return name }
    return url.deletingLastPathComponent().lastPathComponent + "/" + name
  }
}

/// A run's numbers in a slim history line, with short keys because every line repeats them.
struct RunLoad: Codable, Equatable {
  /// pid, CPU, resident memory, process count and state.
  let p: Int32, c: Double, r: Double, n: Int, s: String
  /// The busiest descendant, and when the state began.
  var b: String? = nil, w: Date? = nil
}

enum Runs {
  static let agents = ["claude": "Claude Code", "codex": "Codex"]
  static let directory = Paths.root.appendingPathComponent("Runs")
  static var events: URL { directory.appendingPathComponent("events.jsonl") }
  static let rank = ["waiting": 0, "input": 1, "active": 2, "idle": 3]

  /// The agent key for a process, or nil. Claude Code's native installer runs a binary named
  /// after its version, such as `~/.local/share/claude/versions/2.1.334`.
  static func kind(pid: Int32, name: String) -> String? {
    if agents[name] != nil { return name }
    guard name.first?.isNumber == true, name.allSatisfy({ $0.isNumber || $0 == "." }) else {
      return nil
    }
    var path = [CChar](repeating: 0, count: 4096)
    guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return nil }
    return String(cString: path).contains("/claude/versions/") ? "claude" : nil
  }
}

/// A hook event, reduced to metadata. Prompts, tool input and replies are never stored.
struct HookEvent: Codable {
  let t: Double, agent: String, pid: Int32, event: String
  var kind: String? = nil, tool: String? = nil, session: String? = nil
  var transcript: String? = nil, cwd: String? = nil
}

/// Claude Code's kernel process name is its version, such as 2.1.330. Inside a Claude Code run,
/// show it as claude 2.1.330.
func processLabel(_ name: String, run: Int32?, runs: [RunReading]) -> String {
  guard name.first?.isNumber == true, runs.contains(where: { $0.pid == run && $0.agent == "Claude Code" })
  else { return name }
  return "claude " + name
}

func processLabel(_ p: ProcRow, runs: [RunReading]) -> String {
  processLabel(p.name, run: p.run, runs: runs)
}

private let dayFormat: DateFormatter = {
  let f = DateFormatter()
  f.setLocalizedDateFormatFromTemplate("MMMd")
  return f
}()

/// A time that names its day when it is not today, so the age of the evidence is clear.
func stamp(_ date: Date) -> String {
  let time = timeFormat.string(from: date)
  if Calendar.current.isDateInToday(date) { return time }
  if Calendar.current.isDateInYesterday(date) { return "Yesterday " + time }
  return dayFormat.string(from: date) + " " + time
}

/// Mail's date column: the time today, then "Yesterday", then the day alone.
func shortStamp(_ date: Date) -> String {
  if Calendar.current.isDateInToday(date) { return String(timeFormat.string(from: date).prefix(5)) }
  if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
  return dayFormat.string(from: date)
}

/// nettop names a process name.pid. Split the two so tables can show a PID column.
func trafficName(_ raw: String) -> (name: String, pid: String) {
  guard let dot = raw.lastIndex(of: "."), raw[raw.index(after: dot)...].allSatisfy(\.isNumber),
    dot != raw.startIndex, raw.index(after: dot) != raw.endIndex
  else { return (raw, "") }
  return (String(raw[..<dot]), String(raw[raw.index(after: dot)...]))
}

struct RunRow: Identifiable {
  let run: RunReading
  /// The last sample that saw this run, when it is no longer running.
  let ended: Date?
  var id: String { run.id }
  var rank: Int { ended == nil ? Runs.rank[run.state] ?? 9 : 10 }
  var agent: String { run.agent }
  var project: String { run.project }
  var started: Date { run.started }
  var cpu: Double { ended == nil ? run.cpu : -1 }
  var resident: Double { ended == nil ? run.resident : -1 }
  var processes: Int { ended == nil ? run.processes : -1 }
  var status: String {
    if let ended { return "Ended " + shortStamp(ended) }
    switch run.state {
    case "waiting": return "Waiting for approval" + (run.tool.map { " · " + $0 } ?? "")
    case "input": return "Waiting for your reply"
    case "active": return "Active" + (run.busiest.map { " · " + $0 } ?? "")
    default: return "Idle" + (run.since.map { " since " + shortStamp($0) } ?? "")
    }
  }
}

/// A short duration such as "45 s", "3 min" or "2 h 5 min".
func elapsed(_ seconds: TimeInterval) -> String {
  let s = max(0, Int(seconds))
  if s < 60 { return "\(s) s" }
  if s < 3600 { return "\(s / 60) min" }
  return "\(s / 3600) h" + (s % 3600 >= 60 ? " \(s % 3600 / 60) min" : "")
}

struct RunProcess {
  let pid: Int32, ppid: Int32, name: String, load: Double, resident: Double
}

/// Runs in the recorder process. Hook events arrive through a file that hooks append to.
final class RunTracker {
  private var meta = [Int32: (directory: String, started: Date)]()
  private var lastActive = [Int32: Date]()
  private var latest = [Int32: HookEvent]()
  private var offset: UInt64 = 0
  /// Process to run, from the latest sample.
  private(set) var owner = [Int32: Int32]()

  func sample(_ procs: [RunProcess], cores: Int, now: Date = Date()) -> [RunReading] {
    var byPid = [Int32: RunProcess]()
    var children = [Int32: [Int32]]()
    for p in procs {
      byPid[p.pid] = p
      children[p.ppid, default: []].append(p.pid)
    }
    // A daemon reparented to launchd is not a session. Nested agents belong to their parent run.
    var kinds = [Int32: String]()
    for p in procs { kinds[p.pid] = Runs.kind(pid: p.pid, name: p.name) }
    let roots = procs.filter { kinds[$0.pid] != nil && $0.ppid > 1 && kinds[$0.ppid] == nil }
    readHookEvents()
    // A launcher can start sibling agent processes for one session, such as a Codex app-server
    // and its terminal client. Siblings of one agent in one directory are one run.
    var groups = [String: [(root: RunProcess, members: [RunProcess])]]()
    for root in roots {
      if meta[root.pid] == nil {
        var path = [CChar](repeating: 0, count: 1024)
        var started: UInt64 = 0
        guard gm_cwd(root.pid, &path, Int32(path.count), &started) > 0 else { continue }
        meta[root.pid] = (
          String(cString: path), Date(timeIntervalSince1970: TimeInterval(started))
        )
      }
      guard let info = meta[root.pid] else { continue }
      var members = [RunProcess]()
      var stack = [root.pid]
      while let pid = stack.popLast(), members.count < 4096 {
        if let p = byPid[pid] { members.append(p) }
        stack += children[pid] ?? []
      }
      groups[(kinds[root.pid] ?? "") + "|" + String(root.ppid) + "|" + info.directory, default: []].append(
        (root, members))
    }
    var runs = [RunReading]()
    owner = [:]
    for group in groups.values {
      guard let lead = group.max(by: { $0.members.count < $1.members.count }),
        let info = meta[lead.root.pid]
      else { continue }
      let pid = lead.root.pid
      let started = group.compactMap { meta[$0.root.pid]?.started }.min() ?? info.started
      let members = group.flatMap(\.members)
      for member in members { owner[member.pid] = pid }
      let roots = Set(group.map(\.root.pid))
      let cpu = members.reduce(0) { $0 + $1.load }
      let busiest = members.filter { !roots.contains($0.pid) }.max { $0.load < $1.load }
        .flatMap { $0.load * Double(cores) >= 1 ? $0.name : nil }
      // Two percent of one core separates a working agent from one at its prompt.
      if cpu * Double(cores) >= 2 { lastActive[pid] = now }
      let event = group.compactMap { latest[$0.root.pid] }.max { $0.t < $1.t }.flatMap {
        $0.t >= started.timeIntervalSince1970 - 1 ? $0 : nil
      }
      var state = lastActive[pid].map { now.timeIntervalSince($0) < 6 } == true ? "active" : "idle"
      var since = state == "idle" ? lastActive[pid] ?? started : nil
      var tool: String?
      if let event {
        let at = Date(timeIntervalSince1970: event.t)
        switch event.event {
        case "PermissionRequest" where !answered(event, pid):
          state = "waiting"
          since = at
          tool = event.tool
        case "Notification" where !answered(event, pid):
          state = "input"
          since = at
        case "Stop" where state == "idle":
          since = max(at, since ?? at)
        default: break
        }
      }
      runs.append(
        RunReading(
          pid: pid, agent: Runs.agents[kinds[pid] ?? ""] ?? lead.root.name,
          directory: info.directory, started: started, cpu: (cpu * 100).rounded() / 100,
          resident: members.reduce(0) { $0 + $1.resident }.rounded(), processes: members.count,
          busiest: busiest, state: state, since: since, tool: tool,
          hooked: event == nil ? nil : true))
    }
    let alive = Set(roots.map(\.pid))
    meta = meta.filter { alive.contains($0.key) }
    lastActive = lastActive.filter { alive.contains($0.key) }
    latest = latest.filter { alive.contains($0.key) }
    return runs.sorted {
      (Runs.rank[$0.state] ?? 9, $1.cpu) < (Runs.rank[$1.state] ?? 9, $0.cpu)
    }
  }

  /// Work in the process tree or a transcript write after the request means someone answered it.
  /// No hook fires between an approval and the end of a long command, so activity is the signal.
  private func answered(_ event: HookEvent, _ pid: Int32) -> Bool {
    if let active = lastActive[pid], active.timeIntervalSince1970 > event.t + 2 { return true }
    guard let path = event.transcript,
      let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[
        .modificationDate] as? Date
    else { return false }
    return modified.timeIntervalSince1970 > event.t + 2
  }

  private func readHookEvents() {
    guard let handle = try? FileHandle(forUpdating: Runs.events) else { return }
    defer { try? handle.close() }
    let size = (try? handle.seekToEnd()) ?? 0
    if size < offset { offset = 0 }
    guard size > offset else { return }
    try? handle.seek(toOffset: offset)
    guard let data = try? handle.readToEnd() else { return }
    // Only complete lines count. A hook mid-write finishes its line before the next read.
    guard let end = data.lastIndex(of: 10) else { return }
    let decoder = JSONDecoder()
    for line in data[..<end].split(separator: 10) {
      if let e = try? decoder.decode(HookEvent.self, from: Data(line)),
        e.t >= (latest[e.pid]?.t ?? 0)
      {
        latest[e.pid] = e
      }
    }
    offset += UInt64(end - data.startIndex + 1)
    if offset > 1_000_000, offset == size {
      try? handle.truncate(atOffset: 0)
      offset = 0
    }
  }
}

/// `GaugeMage --hook claude|codex`: append one metadata line, print nothing, exit 0.
func recordHook(agent: String) {
  let input = FileHandle.standardInput.readData(ofLength: 4 << 20)
  guard let json = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any],
    let name = json["hook_event_name"] as? String
  else { return }
  // Hooks run below the agent process, so the nearest agent ancestor is the run.
  var pid = getppid()
  var owner: Int32 = 0
  for _ in 0..<8 where pid > 1 {
    var buffer = [CChar](repeating: 0, count: 64)
    _ = proc_name(pid, &buffer, UInt32(buffer.count))
    if Runs.kind(pid: pid, name: String(cString: buffer)) != nil {
      owner = pid
      break
    }
    pid = gm_parent(pid, nil, 0)
  }
  guard owner > 0 else { return }
  let event = HookEvent(
    t: Date().timeIntervalSince1970, agent: agent, pid: owner, event: name,
    kind: json["notification_type"] as? String, tool: json["tool_name"] as? String,
    session: json["session_id"] as? String, transcript: json["transcript_path"] as? String,
    cwd: json["cwd"] as? String)
  guard var line = try? JSONEncoder().encode(event) else { return }
  line.append(10)
  try? FileManager.default.createDirectory(
    at: Runs.directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
  let fd = open(Runs.events.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
  guard fd >= 0 else { return }
  _ = line.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
  close(fd)
}
