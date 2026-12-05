import Darwin
import SwiftUI

/// Listening TCP sockets, read from `lsof -nP -iTCP -sTCP:LISTEN`, and the application firewall state.
enum OpenPorts {
  struct Listener: Equatable {
    let process: String, pid: Int32, port: UInt16, address: String
    /// false for loopback (127.0.0.0/8, ::1, scoped to lo0). Other machines can reach the rest.
    let exposed: Bool
  }

  /// One Listener per listening socket line, in input order. The header and other lines are skipped.
  static func parse(_ output: String) -> [Listener] {
    output.split(whereSeparator: \.isNewline).compactMap { line in
      // COMMAND PID USER FD TYPE DEVICE SIZE/OFF NODE NAME (LISTEN). lsof escapes spaces in COMMAND.
      let f = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
      guard f.count >= 4, let pid = Int32(f[1]), f[f.count - 1] == "(LISTEN)",
        case let (address, port)? = endpoint(f[f.count - 2])
      else { return nil }
      return Listener(
        process: unescape(f[0]), pid: pid, port: port, address: address,
        exposed: !isLoopback(address))
    }
  }

  /// Splits host:port or [v6]:port.
  static func endpoint(_ name: Substring) -> (String, UInt16)? {
    guard let colon = name.lastIndex(of: ":"),
      name[name.index(after: colon)...].allSatisfy(\.isASCII),
      let port = UInt16(name[name.index(after: colon)...])
    else { return nil }
    var host = name[..<colon]
    if host.hasPrefix("["), host.hasSuffix("]") { host = host.dropFirst().dropLast() }
    return host.isEmpty ? nil : (String(host), port)
  }

  static func isLoopback(_ address: String) -> Bool {
    let parts = address.split(separator: "%", maxSplits: 1)
    if parts.count == 2, parts[1] == "lo0" { return true }
    let bare = String(parts.first ?? "")
    var v4 = in_addr()
    if inet_pton(AF_INET, bare, &v4) == 1 { return UInt32(bigEndian: v4.s_addr) >> 24 == 127 }
    var v6 = in6_addr()
    guard inet_pton(AF_INET6, bare, &v6) == 1 else { return false }
    let b = withUnsafeBytes(of: &v6) { Array($0) }
    if b == [UInt8](repeating: 0, count: 15) + [1] { return true }
    // An IPv4-mapped 127.x address.
    return b[0..<10].allSatisfy { $0 == 0 } && b[10] == 0xff && b[11] == 0xff && b[12] == 127
  }

  /// Decodes lsof's \xNN and C escapes.
  static func unescape(_ s: Substring) -> String {
    let u = Array(s.utf8)
    var out: [UInt8] = []
    var i = 0
    let controls: [UInt8: UInt8] = [
      UInt8(ascii: "b"): 8, UInt8(ascii: "f"): 12, UInt8(ascii: "n"): 10, UInt8(ascii: "r"): 13,
      UInt8(ascii: "t"): 9,
    ]
    while i < u.count {
      if u[i] == UInt8(ascii: "\\"), i + 1 < u.count {
        if u[i + 1] == UInt8(ascii: "x"), i + 3 < u.count,
          let hi = Character(Unicode.Scalar(u[i + 2])).hexDigitValue,
          let lo = Character(Unicode.Scalar(u[i + 3])).hexDigitValue
        {
          out.append(UInt8(hi * 16 + lo))
          i += 4
          continue
        }
        if let c = controls[u[i + 1]] {
          out.append(c)
          i += 2
          continue
        }
      }
      out.append(u[i])
      i += 1
    }
    return String(decoding: out, as: UTF8.self)
  }

  enum Firewall: Equatable {
    case off, on, blockAll
    /// Reads "(State = N)" from `socketfilterfw --getglobalstate`.
    static func parse(_ output: String) -> Firewall? {
      guard let r = output.range(of: "State = "),
        let n = Int(output[r.upperBound...].prefix(while: \.isNumber))
      else { return nil }
      return [0: .off, 1: .on, 2: .blockAll][n]
    }
    var label: String {
      switch self {
      case .off: "Firewall off"
      case .on: "Firewall on"
      case .blockAll: "Firewall blocks all incoming"
      }
    }
  }

  /// nil listeners or firewall means that command failed, not that nothing was found.
  struct Check {
    let date: Date, listeners: [Listener]?, firewall: Firewall?
    /// Why lsof gave no listeners.
    var failure: String? = nil
    /// Full process names. lsof cuts COMMAND at nine characters.
    var names: [Int32: String] = [:]
    /// The agent run whose process tree holds each listener, by the run's PID.
    var runs: [Int32: Int32] = [:]
  }

  /// Runs both commands on a utility queue, off the sampling loop and the main thread.
  static func check(runs: Set<Int32>) async -> Check {
    await withCheckedContinuation { continuation in
      DispatchQueue.global(qos: .utility).async {
        // lsof exits 1 when it finds no listening socket.
        var listeners: [Listener]?, failure: String?
        switch Tool.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN"], environment: ["LC_ALL": "C"]) {
        case .success(let lsof) where lsof.status <= 1: listeners = parse(lsof.text)
        case .success(let lsof): failure = "lsof exited with status \(lsof.status)"
        case .failure(let f): failure = f.reason
        }
        let firewall: Firewall? =
          switch Tool.run("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getglobalstate"]) {
          case .success(let fw) where fw.status == 0: Firewall.parse(fw.text)
          default: nil
          }
        var check = Check(date: Date(), listeners: listeners, firewall: firewall, failure: failure)
        for pid in Set((listeners ?? []).map(\.pid)) {
          var buffer = [CChar](repeating: 0, count: 64)
          if proc_name(pid, &buffer, UInt32(buffer.count)) > 0 { check.names[pid] = String(cString: buffer) }
          check.runs[pid] = run(of: pid, among: runs)
        }
        continuation.resume(returning: check)
      }
    }
  }

  /// The first of `runs` among `pid` and its ancestors, as the recorder attributes processes to runs.
  static func run(of pid: Int32, among runs: Set<Int32>) -> Int32? {
    var current = pid
    for _ in 0..<64 {
      if runs.contains(current) { return current }
      var info = proc_bsdinfo()
      let size = Int32(MemoryLayout<proc_bsdinfo>.size)
      guard proc_pidinfo(current, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
      let parent = Int32(info.pbi_ppid)
      guard parent > 1, parent != current else { return nil }
      current = parent
    }
    return nil
  }
}

/// The Network tab's list of processes that accept connections from other machines.
/// It checks while it is on screen, every 10 seconds, and keeps nothing in the journal.
struct ListeningPorts: View {
  let runs: [RunReading]
  /// The last check, shown with its time while a new one runs, so reopening the panel never flashes empty.
  @MainActor static var last: OpenPorts.Check?
  @State private var check = Self.last

  private struct Owner: Identifiable {
    let pid: Int32, name: String, run: Int32?
    var ports: [String]
    var id: Int32 { pid }
  }

  var body: some View {
    // The same 8 pt rhythm as the Links and Processes rows above.
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text("Open to other machines")
        Spacer()
        Text("Ports")
      }.font(.ui(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 4)
      if let check {
        if let listeners = check.listeners {
          let owners = Self.owners(listeners.filter(\.exposed), check)
          if owners.isEmpty {
            Text("None of your processes accept connections from other machines.")
              .font(.ui(.callout)).foregroundStyle(.secondary)
          }
          ForEach(owners.prefix(5)) { owner in
            HStack(spacing: 6) {
              Text(owner.name).lineLimit(1).truncationMode(.middle).layoutPriority(1)
              // A port an agent run opened carries the run's project, as in the traffic list.
              if let run = runs.first(where: { $0.pid == owner.run }) {
                Text(run.project).font(.ui(.caption)).foregroundStyle(.secondary).lineLimit(1)
              }
              Spacer()
              Text(owner.ports.joined(separator: ", ")).monospacedDigit().foregroundStyle(.secondary)
                .lineLimit(1).help(owner.ports.joined(separator: ", "))
            }.font(.ui(.callout)).help("PID " + String(owner.pid))
          }
          if owners.count > 5 {
            Text("\(owners.count - 5) more processes").font(.ui(.callout)).foregroundStyle(.secondary)
          }
          let local = Set(listeners.filter { !$0.exposed }.map(\.pid)).subtracting(owners.map(\.pid))
          Text(
            (check.firewall?.label ?? "Firewall —") + " · at " + timeFormat.string(from: check.date)
              + (local.isEmpty ? "" : " · \(local.count) more listen only on this Mac")
          ).font(.ui(.caption)).monospacedDigit().foregroundStyle(.secondary)
            .help("lsof sees only processes that run as your user. The firewall can still block a listed port.")
        } else {
          Text("Listening ports unavailable: " + (check.failure ?? "no output"))
            .font(.ui(.callout)).foregroundStyle(.secondary)
        }
      } else {
        Text("Checking…").font(.ui(.callout)).foregroundStyle(.secondary)
      }
    }.task(id: Set(runs.map(\.pid))) {
      while !Task.isCancelled {
        check = await OpenPorts.check(runs: Set(runs.map(\.pid)))
        Self.last = check
        try? await Task.sleep(for: .seconds(10))
      }
    }
  }

  /// One row per process, in lsof order. IPv4 and IPv6 sockets on one port share an entry.
  private static func owners(_ exposed: [OpenPorts.Listener], _ check: OpenPorts.Check) -> [Owner] {
    var owners: [Owner] = []
    for l in exposed {
      let port =
        l.address == "*"
        ? String(l.port)
        : (l.address.contains(":") ? "[" + l.address + "]" : l.address) + ":" + String(l.port)
      if let i = owners.firstIndex(where: { $0.pid == l.pid }) {
        if !owners[i].ports.contains(port) { owners[i].ports.append(port) }
      } else {
        owners.append(
          Owner(pid: l.pid, name: check.names[l.pid] ?? l.process, run: check.runs[l.pid], ports: [port]))
      }
    }
    return owners
  }
}
