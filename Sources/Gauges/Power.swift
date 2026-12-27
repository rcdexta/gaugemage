import Foundation
import MacProbe

/// What one agent, app or command uses, summed over every process it started.
struct PowerOwner: Codable, Identifiable, Equatable {
  var id: Int32 { pid }
  /// The process that started the rest. An agent uses its run's pid.
  let pid: Int32
  var name: String
  /// Set on the row for commands that ended before a sample could see them: how many processes
  /// this app starts per second.
  var short: Double? = nil
  /// The working folder of a command from a shell. nil for apps, and for agents, whose run has it.
  var directory: String? = nil
  var processes: Int
  /// Watts on the performance cores and on the efficiency cores, from the kernel's energy counters.
  var p = 0.0, e = 0.0
  /// Watts on the GPU: the GPU's energy counter, shared out by GPU time.
  var g = 0.0
  /// Billions of instructions per second on each kind of core.
  var ip = 0.0, ie = 0.0
  /// True while GaugeMage keeps this owner on the efficiency cores.
  var held: Bool? = nil
  /// "macOS" or "System service" for a program that runs as another user, which GaugeMage cannot move.
  var system: String? = nil
  /// True for GaugeMage. It does not move itself, because the recorder must stay on time.
  var own: Bool? = nil
  var movable: Bool { pid > 1 && system == nil && own != true && short == nil }
  var watts: Double { p + e + g }
  var instructions: Double { ip + ie }

  mutating func add(_ other: PowerOwner) {
    p += other.p
    e += other.e
    g += other.g
    ip += other.ip
    ie += other.ie
    processes += other.processes
  }
  var rounded: PowerOwner {
    func short(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
    var o = self
    (o.p, o.e, o.g, o.ip, o.ie) = (short(p), short(e), short(g), short(ip), short(ie))
    return o
  }
}

struct PowerReading: Codable {
  /// Watts of the whole Mac and of the GPU. nil when this Mac does not report them.
  var mac: Double? = nil, gpu: Double? = nil
  /// The biggest users, then one row for all the others.
  var owners: [PowerOwner]
  var others: PowerOwner
  /// What the runs of each agent use together, by the agent's name. nil in older recordings.
  var agents: [String: PowerOwner]? = nil
  /// All agents together. nil when none runs.
  var allAgents: PowerOwner? {
    guard let agents, var sum = agents.values.first else { return nil }
    for agent in agents.values.dropFirst() { sum.add(agent) }
    return sum
  }
  /// New processes per second on the whole Mac, with the ones that already ended.
  var started: Double? = nil
  var measured: Double { owners.reduce(others.watts) { $0 + $1.watts } }
  func sum(_ key: (PowerOwner) -> Double) -> Double { owners.reduce(key(others)) { $0 + key($1) } }
  /// The display, memory, storage and radios, and the parts of the chip outside the CPU and GPU.
  var rest: Double? { mac.flatMap { $0 >= measured ? $0 - measured : nil } }
}

/// Finds the agent, app or command that each process works for.
enum Owners {
  static let shells: Set = ["zsh", "bash", "sh", "fish", "dash", "ksh", "tcsh", "csh", "nu", "login"]

  /// An agent owns its whole tree. A command typed in a shell owns what it starts, so a build in
  /// a terminal is not the terminal's. Any other process belongs to the app that started it, or
  /// to the app that macOS holds responsible for it.
  static func map(
    _ procs: [RunProcess], agents: [Int32: Int32], responsible: (Int32) -> Int32
  ) -> [Int32: Int32] {
    var byPid = [Int32: RunProcess]()
    for p in procs { byPid[p.pid] = p }
    func top(_ start: RunProcess) -> Int32 {
      var chain = [start]
      while chain.count < 64, let last = chain.last, last.ppid > 1, let parent = byPid[last.ppid] {
        chain.append(parent)
      }
      // The outermost shell is the one the person types in. A shell deeper down is part of the work.
      if var shell = chain.lastIndex(where: { shells.contains($0.name) }) {
        if chain[shell].name == "login", shell > 0, shells.contains(chain[shell - 1].name) { shell -= 1 }
        if shell > 0 { return chain[shell - 1].pid }
      }
      return chain[chain.count - 1].pid
    }
    var owner = [Int32: Int32]()
    var tops = [Int32: Int32]()
    for p in procs {
      if let run = agents[p.pid] {
        owner[p.pid] = run
        continue
      }
      let root = top(p)
      if let known = tops[root] {
        owner[p.pid] = known
        continue
      }
      var result = root
      if let process = byPid[root], process.ppid <= 1 || shells.contains(process.name) {
        let app = responsible(root)
        if app > 1, app != root, let owner = byPid[app] { result = agents[app] ?? top(owner) }
      }
      tops[root] = result
      owner[p.pid] = result
    }
    return owner
  }
}

/// Turns energy counters into watts per owner. It runs in the recorder.
///
/// The kernel counts energy twice: per process, and per app group. A process disappears from the
/// first count when it ends, but not from the second. The difference is what short commands used.
final class PowerMeter {
  private struct Counters {
    var start: UInt64 = 0, energy: UInt64 = 0, energyP: UInt64 = 0, work: UInt64 = 0, workP: UInt64 = 0
    var time: UInt64 = 0, child: UInt64 = 0
    var owner: Int32 = 0
  }
  /// What a group used beyond the processes that are still there.
  private struct Group {
    var leader = Int32.max, live = false, processes = 0
    var energy = 0.0, work = 0.0, workP = 0.0, time = 0.0, started = 0.0
    /// CPU seconds of ended processes, by the owner that waited for them.
    var ended = [Int32: Double]()
    /// Live processes by owner. The owner with the most gives the group its name.
    var owners = [Int32: Int]()
  }
  private let source = gm_power_open()
  deinit { gm_power_close(source) }
  private var previous = [Int32: Counters]()
  /// When the last sample ended, on the clock that process start times use.
  private var sampled: UInt64 = 0
  private var previousGroups = [UInt64: GMGroupUse]()
  private var previousGPU = [Int32: UInt64]()
  private var places = [Int32: (start: UInt64, app: String?, directory: String?)]()
  private var responsible = [Int32: (start: UInt64, app: Int32)]()
  private var services = [Int32: (name: String, kind: String)]()
  private var gpuRows = [GMGPUTime](repeating: GMGPUTime(), count: 512)
  private var members = [GMMember](repeating: GMMember(), count: 8192)
  static let kept = 12
  /// Owners that a saved gauge names. They keep a row even when they use little.
  var watched = Set<String>()

  /// `rows` and `tree` describe the same processes. `kinds` names the agent of each run. `held` lists the owners on the efficiency cores.
  func sample(
    rows: ArraySlice<GMProcess>, tree: [RunProcess], agents: [Int32: Int32], kinds: [Int32: String] = [:],
    held: Set<Int32>, elapsed: Double
  ) -> (reading: PowerReading?, owner: [Int32: Int32]) {
    var starts = [Int32: UInt64]()
    for r in rows { starts[r.pid] = r.start }
    responsible = responsible.filter { starts[$0.key] == $0.value.start }
    let owner = Owners.map(tree, agents: agents) { pid in
      if let known = responsible[pid] { return known.app }
      let app = gm_responsible(pid)
      responsible[pid] = (starts[pid] ?? 0, app)
      return app
    }
    var groupOf = [Int32: UInt64](), groups = [UInt64: Group]()
    for m in members.prefix(Int(gm_members(&members, Int32(members.count)))) {
      groupOf[m.pid] = m.group
      groups[m.group, default: Group()].processes += 1
      // The kernel's own pid is 0, which stands for "everything else" here, so launchd's 1 takes its place.
      groups[m.group]!.leader = min(groups[m.group]!.leader, max(1, m.pid))
    }
    let power = gm_power_sample(source)
    let gpuTime = readGPU()
    let first = previous.isEmpty || elapsed <= 0
    var began = 0.0
    var nextGroups = [UInt64: GMGroupUse]()
    for id in groups.keys {
      var now = GMGroupUse()
      guard gm_group_use(id, &now) != 0 else { continue }
      nextGroups[id] = now
      // A group without an earlier sample can be days old, so it counts from now on. Its live
      // processes still count below.
      let old = previousGroups[id] ?? now
      func grew(_ key: KeyPath<GMGroupUse, UInt64>) -> Double {
        now[keyPath: key] > old[keyPath: key] ? Double(now[keyPath: key] - old[keyPath: key]) / 1e9 : 0
      }
      groups[id]!.energy = grew(\.energy)
      groups[id]!.work = grew(\.instructions)
      groups[id]!.workP = grew(\.instructions_p)
      groups[id]!.time = grew(\.time_ns)
      groups[id]!.started = grew(\.started) * 1e9
      began += groups[id]!.started
    }
    previousGroups = nextGroups

    var next = [Int32: Counters]()
    var totals = [Int32: PowerOwner]()
    func count(_ use: PowerOwner) {
      if totals[use.pid] == nil { totals[use.pid] = use } else { totals[use.pid]!.add(use) }
    }
    var known = [Int32: String]()
    for p in tree { known[p.pid] = p.name }
    for r in rows {
      let id = owner[r.pid] ?? r.pid
      let now = Counters(
        start: r.start, energy: r.energy, energyP: r.energy_p, work: r.instructions, workP: r.instructions_p,
        time: r.time_ns, child: r.child_ns, owner: id)
      next[r.pid] = now
      // Only a process that started since the last sample counts everything it did.
      let old = previous[r.pid].flatMap { $0.start == r.start ? $0 : nil }
        ?? (r.start >= sampled ? Counters() : now)
      var use = PowerOwner(pid: id, name: known[id] ?? "", processes: 1)
      if !first, now.energy >= old.energy, now.energyP >= old.energyP, now.work >= old.work, now.workP >= old.workP {
        let energy = Double(now.energy - old.energy) / 1e9, work = Double(now.work - old.work) / 1e9
        use.p = min(energy, Double(now.energyP - old.energyP) / 1e9)
        use.e = energy - use.p
        use.ip = min(work, Double(now.workP - old.workP) / 1e9)
        use.ie = work - use.ip
        if let group = groupOf[r.pid] {
          groups[group]!.live = true
          groups[group]!.owners[id, default: 0] += 1
          groups[group]!.energy -= energy
          groups[group]!.work -= work
          groups[group]!.workP -= use.ip
          groups[group]!.time -= Double(now.time - min(now.time, old.time)) / 1e9
          if now.child > old.child {
            groups[group]!.ended[id, default: 0] += Double(now.child - old.child) / 1e9
          }
        }
      }
      count(use)
    }
    // A child that lived through a sample is in the earlier counts, so take that part out again.
    for (pid, old) in previous where next[pid]?.start != old.start {
      for id in groups.keys where groups[id]!.ended[old.owner] != nil {
        groups[id]!.ended[old.owner]! -= Double(old.time + old.child) / 1e9
      }
    }
    previous = next
    sampled = mach_absolute_time()
    guard !first else { return (nil, owner) }

    // The kernel gives a group one energy total. Its split over the two kinds of core follows the
    // energy per instruction that the live processes show on each.
    let live = totals.values
    let costP = live.reduce(0) { $0 + $1.p } / max(0.001, live.reduce(0) { $0 + $1.ip })
    let costE = live.reduce(0) { $0 + $1.e } / max(0.001, live.reduce(0) { $0 + $1.ie })
    for (id, group) in groups where group.energy > 0 {
      let workP = min(max(0, group.workP), max(0, group.work)), workE = max(0, group.work - workP)
      let weightP = workP * costP, weightE = workE * costE
      let shareP = weightP + weightE > 0 ? weightP / (weightP + weightE) : 0
      func part(_ share: Double, _ pid: Int32, _ name: String, _ processes: Int) -> PowerOwner {
        PowerOwner(
          pid: pid, name: name, processes: processes, p: group.energy * shareP * share,
          e: group.energy * (1 - shareP) * share, ip: workP * share, ie: workE * share)
      }
      guard group.live else {
        let program = id == 1 ? ("macOS kernel", "macOS") : service(group.leader)
        var service = part(1, group.leader, program.0, group.processes)
        service.system = program.1
        count(service)
        continue
      }
      // Each owner gets the energy of the commands it waited for, by their CPU time.
      let ended = group.ended.filter { $0.value > 0 }
      let all = max(group.time, ended.values.reduce(0, +), 0.000_001)
      var left = 1.0
      for (pid, time) in ended where totals[pid] != nil {
        count(part(time / all, pid, "", 0))
        left -= time / all
      }
      if left > 0 {
        let app = group.owners.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? group.leader
        var short = part(left, -app, known[app] ?? service(app).name, 0)
        short.short = group.started / elapsed
        count(short)
      }
    }
    for id in totals.keys {
      for key in [\PowerOwner.p, \.e, \.ip, \.ie] { totals[id]![keyPath: key] /= elapsed }
    }

    let busy = gpuTime.values.reduce(0, +)
    if power.gpu > 0, busy > 0 {
      for (pid, time) in gpuTime {
        let leader = groupOf[pid].flatMap { groups[$0] }.map(\.leader) ?? pid
        let id = owner[pid] ?? leader
        var use = PowerOwner(
          pid: id, name: known[id] ?? service(id).name, processes: 0, g: power.gpu * time / busy)
        if owner[pid] == nil { use.system = service(id).kind }
        count(use)
      }
    }
    services = services.filter { groupOf[$0.key] != nil }
    return (
      reading(
        totals.values.sorted { ($0.watts, $1.pid) > ($1.watts, $0.pid) }, power, started: began / elapsed,
        agents: agents, kinds: kinds, held: held, own: owner[getppid()] ?? getppid(), starts: starts), owner
    )
  }

  private func reading(
    _ ranked: [PowerOwner], _ power: GMPower, started: Double, agents: [Int32: Int32], kinds: [Int32: String],
    held: Set<Int32>, own: Int32, starts: [Int32: UInt64]
  ) -> PowerReading {
    var shown = [PowerOwner](), others = PowerOwner(pid: 0, name: "Everything else", processes: 0)
    places = places.filter { starts[$0.key] == $0.value.start }
    var byAgent = [String: PowerOwner]()
    for item in ranked {
      guard let name = kinds[item.pid] else { continue }
      byAgent[name, default: PowerOwner(pid: 0, name: name, processes: 0)].add(item)
    }
    let agentsWatched = !watched.isDisjoint(with: Runs.agents.values)
    for var item in ranked {
      if held.contains(item.pid) { item.held = true }
      let top = shown.count < Self.kept && item.watts >= 0.001, agent = agents[item.pid] != nil
      // A row for short commands has the negative pid of the app that ran them.
      if !agent, top || item.held == true || !watched.isEmpty, let start = starts[abs(item.pid)] {
        let place = place(abs(item.pid), start)
        if let app = place.app { item.name = app }
        item.directory = place.directory
      }
      if top || item.held == true || (agent ? agentsWatched : watched.contains(item.name)) {
        if item.pid == own { item.own = true }
        shown.append(item.rounded)
      } else {
        others.add(item)
      }
    }
    return PowerReading(
      mac: power.mac > 0 ? (power.mac * 100).rounded() / 100 : nil,
      gpu: power.gpu >= 0 ? (power.gpu * 1000).rounded() / 1000 : nil, owners: shown,
      others: others.rounded, agents: byAgent.mapValues(\.rounded), started: started.rounded())
  }

  /// GPU nanoseconds per process since the last sample.
  private func readGPU() -> [Int32: Double] {
    var used = [Int32: Double](), next = [Int32: UInt64]()
    for row in gpuRows.prefix(Int(gm_gpu_times(source, &gpuRows, Int32(gpuRows.count)))) {
      next[row.pid] = row.time_ns
      if let before = previousGPU[row.pid], row.time_ns > before { used[row.pid] = Double(row.time_ns - before) }
    }
    previousGPU = next
    return used
  }

  /// What to call a program that runs as another user. macOS gives its path, but not its use.
  private func service(_ pid: Int32) -> (name: String, kind: String) {
    if let known = services[pid] { return known }
    var text = [CChar](repeating: 0, count: 4096)
    let found = proc_pidpath(pid, &text, UInt32(text.count)) > 0
    let result = found ? Self.service(path: String(cString: text)) : ("System service", "System service")
    services[pid] = result
    return result
  }

  static func service(path: String) -> (name: String, kind: String) {
    let apple = ["/System/", "/usr/libexec/", "/usr/sbin/", "/usr/bin/", "/sbin/", "/bin/"]
    let name = app(path: path) ?? String(path.split(separator: "/").last ?? "System service")
    return (name, apple.contains { path.hasPrefix($0) } ? "macOS" : "System service")
  }

  /// The app that a program belongs to, or the working folder of a plain command.
  private func place(_ pid: Int32, _ start: UInt64) -> (start: UInt64, app: String?, directory: String?) {
    if let known = places[pid] { return known }
    var text = [CChar](repeating: 0, count: 4096)
    var app: String?, directory: String?
    if proc_pidpath(pid, &text, UInt32(text.count)) > 0 {
      app = Self.app(path: String(cString: text))
      var began: UInt64 = 0
      if app == nil, gm_cwd(pid, &text, Int32(text.count), &began) > 0 {
        let folder = String(cString: text)
        if folder != "/", folder != NSHomeDirectory() { directory = folder }
      }
    }
    places[pid] = (start, app, directory)
    return (start, app, directory)
  }

  /// "Docker" for /Applications/Docker.app/Contents/MacOS/com.docker.backend.
  static func app(path: String) -> String? {
    path.split(separator: "/").first { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }
  }
}

/// Keeps chosen owners on the efficiency cores, and lets every process go again. It runs in the
/// recorder, so a stalled window cannot delay a release.
final class EfficiencyCores {
  private struct Moved: Codable { let pid: Int32, start: UInt64 }
  private let file: URL
  private let move: (Int32, Bool) -> Bool
  private var wanted = [Int32: UInt64]()
  private var moved = [Int32: UInt64]()
  /// The processes of the latest sample.
  private var seen = [Int32: UInt64]()
  var owners: Set<Int32> { Set(wanted.keys) }

  init(file: URL, move: @escaping (Int32, Bool) -> Bool = { gm_efficiency($0, $1 ? 1 : 0) != 0 }) {
    self.file = file
    self.move = move
  }

  /// Lets go of processes that an earlier recorder moved before it was killed, and of what they started.
  func recover(starts: [Int32: UInt64], parents: [Int32: Int32]) {
    guard let data = try? Data(contentsOf: file),
      let left = try? JSONDecoder().decode([Moved].self, from: data)
    else { return }
    let stranded = Set(left.filter { starts[$0.pid] == $0.start }.map(\.pid))
    for pid in starts.keys where Self.inherits(pid, from: stranded, parents) { _ = move(pid, false) }
    save()
  }

  /// True when the process, or one that led to it, is in `moved`.
  private static func inherits(_ pid: Int32, from moved: Set<Int32>, _ parents: [Int32: Int32]) -> Bool {
    var next = pid
    for _ in 0..<64 {
      if moved.contains(next) { return true }
      guard let parent = parents[next], parent > 1 else { return false }
      next = parent
    }
    return false
  }

  func hold(_ owner: Int32, start: UInt64?) { if owner > 1, let start { wanted[owner] = start } }
  func release(_ owner: Int32) { wanted[owner] = nil }

  /// Moves new processes of the wanted owners, and lets go of the ones that no longer belong.
  func apply(owner: [Int32: Int32], starts: [Int32: UInt64], parents: [Int32: Int32]) {
    // macOS reuses pids. An owner with another start time is another process.
    wanted = wanted.filter { starts[$0.key] == $0.value }
    let before = moved
    for (pid, start) in moved where starts[pid] != start || wanted[owner[pid] ?? pid] == nil {
      if starts[pid] == start { _ = move(pid, false) }
      moved[pid] = nil
    }
    for (pid, id) in owner where wanted[id] != nil && moved[pid] == nil {
      if let start = starts[pid], move(pid, true) { moved[pid] = start }
    }
    // A command typed in a moved terminal inherits the move, but it is not part of the terminal.
    let slow = Set(before.filter { starts[$0.key] == $0.value }.keys)
    if !slow.isEmpty {
      for (pid, start) in starts where seen[pid] != start && moved[pid] == nil {
        if Self.inherits(pid, from: slow, parents) { _ = move(pid, false) }
      }
    }
    seen = starts
    if moved != before { save() }
  }

  func releaseAll() {
    wanted = [:]
    for pid in moved.keys { _ = move(pid, false) }
    moved = [:]
    save()
  }

  private func save() {
    if moved.isEmpty {
      try? FileManager.default.removeItem(at: file)
    } else if let data = try? JSONEncoder().encode(moved.map { Moved(pid: $0.key, start: $0.value) }) {
      try? data.write(to: file, options: .atomic)
    }
  }
}
