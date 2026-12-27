import MacProbe
import XCTest

@testable import Gauges

final class PowerTests: XCTestCase {
  private func process(_ pid: Int32, _ ppid: Int32, _ name: String) -> RunProcess {
    RunProcess(pid: pid, ppid: ppid, name: name, load: 0, resident: 0)
  }

  func testEachProcessBelongsToTheAgentAppOrCommandItWorksFor() {
    let procs = [
      process(10, 1, "iTerm2"), process(11, 10, "login"), process(12, 11, "zsh"),
      process(13, 12, "swift-build"), process(14, 13, "sh"), process(15, 14, "clang"),
      process(20, 12, "claude"), process(21, 20, "zsh"), process(22, 21, "node"),
      process(30, 1, "Safari"), process(31, 1, "WebContent"),
      process(40, 1, "tmux"), process(41, 40, "fish"), process(42, 41, "make"),
      process(50, 1, "zsh"), process(51, 50, "backup"),
    ]
    let agents: [Int32: Int32] = [20: 20, 21: 20, 22: 20]
    let owner = Owners.map(procs, agents: agents) { $0 == 31 ? 30 : $0 == 12 ? 10 : -1 }
    XCTAssertEqual(owner[12], 10, "An idle shell belongs to its terminal.")
    XCTAssertEqual([13, 14, 15].map { owner[$0] }, [13, 13, 13], "A command owns what it starts.")
    XCTAssertEqual([20, 21, 22].map { owner[$0] }, [20, 20, 20], "An agent owns its whole tree.")
    XCTAssertEqual(owner[31], 30, "macOS holds Safari responsible for its helper.")
    XCTAssertEqual(owner[42], 42, "A command in tmux is its own.")
    XCTAssertEqual(owner[51], 51)
  }

  func testAnAppIsNamedAfterItsOutermostBundle() {
    XCTAssertEqual(PowerMeter.app(path: "/Applications/Docker.app/Contents/MacOS/com.docker.backend"), "Docker")
    XCTAssertEqual(
      PowerMeter.app(path: "/Applications/A.app/Contents/Helpers/B.app/Contents/MacOS/B"), "A")
    XCTAssertNil(PowerMeter.app(path: "/opt/homebrew/bin/ffmpeg"))
  }

  func testARootProgramOutsideTheSystemFoldersIsNotCalledMacOS() {
    let apple = PowerMeter.service(path: "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer")
    XCTAssertEqual(apple.name, "WindowServer")
    XCTAssertEqual(apple.kind, "macOS")
    let other = PowerMeter.service(path: "/Library/Vendor/daemon")
    XCTAssertEqual(other.name, "daemon")
    XCTAssertEqual(other.kind, "System service")
    XCTAssertEqual(PowerMeter.service(path: "/usr/local/bin/agentd").kind, "System service")
  }

  /// Records what the class asks macOS to do, instead of doing it.
  private final class Moves {
    var held = Set<Int32>(), log = [String]()
    func move(_ pid: Int32, _ on: Bool) -> Bool {
      log.append((on ? "hold " : "free ") + String(pid))
      if on { held.insert(pid) } else { held.remove(pid) }
      return true
    }
  }
  private func file() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
  }

  func testAMoveFollowsTheTreeAndReleasesEveryProcess() {
    let moves = Moves(), file = file()
    let cores = EfficiencyCores(file: file, move: moves.move)
    cores.hold(20, start: 5)
    cores.apply(owner: [20: 20, 21: 20, 30: 30], starts: [20: 5, 21: 6, 30: 7], parents: [21: 20])
    XCTAssertEqual(moves.held, [20, 21])
    cores.apply(owner: [20: 20, 21: 20, 22: 20, 30: 30], starts: [20: 5, 21: 6, 22: 9, 30: 7], parents: [21: 20, 22: 21])
    XCTAssertEqual(moves.held, [20, 21, 22], "A process that starts later joins the move.")
    XCTAssertEqual(moves.log.count, 3, "A process is not moved twice.")
    XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    cores.release(20)
    cores.apply(owner: [20: 20, 21: 20, 22: 20], starts: [20: 5, 21: 6, 22: 9], parents: [21: 20, 22: 21])
    XCTAssertEqual(moves.held, [], "Every process of the tree can use all cores again.")
    XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
  }

  func testACommandTypedInAMovedTerminalUsesEveryCore() {
    let moves = Moves()
    let cores = EfficiencyCores(file: file(), move: moves.move)
    cores.hold(10, start: 1)
    cores.apply(owner: [10: 10, 12: 10], starts: [10: 1, 12: 2], parents: [12: 10])
    let owner: [Int32: Int32] = [10: 10, 12: 10, 13: 13, 14: 13, 40: 40]
    let starts: [Int32: UInt64] = [10: 1, 12: 2, 13: 5, 14: 6, 40: 7]
    let parents: [Int32: Int32] = [12: 10, 13: 12, 14: 13, 40: 1]
    cores.apply(owner: owner, starts: starts, parents: parents)
    XCTAssertEqual(moves.held, [10, 12])
    XCTAssertEqual(moves.log.suffix(2).sorted(), ["free 13", "free 14"], "Other new processes are left alone.")
    cores.apply(owner: owner, starts: starts, parents: parents)
    XCTAssertEqual(moves.log.count, 4, "A process is let go once.")
  }

  func testAReusedPidIsNotMovedOrReleased() {
    let moves = Moves()
    let cores = EfficiencyCores(file: file(), move: moves.move)
    cores.hold(20, start: 5)
    cores.apply(owner: [20: 20], starts: [20: 5], parents: [:])
    cores.apply(owner: [20: 20], starts: [20: 99], parents: [:])
    XCTAssertEqual(moves.log, ["hold 20"])
    XCTAssertTrue(cores.owners.isEmpty)
  }

  func testARecorderThatWasKilledLeavesNoProcessBehind() {
    let moves = Moves(), file = file()
    let killed = EfficiencyCores(file: file, move: moves.move)
    killed.hold(20, start: 5)
    killed.apply(owner: [20: 20, 21: 20], starts: [20: 5, 21: 6], parents: [21: 20])
    let next = EfficiencyCores(file: file, move: moves.move)
    next.recover(starts: [20: 5, 21: 77, 23: 9], parents: [21: 1, 23: 20])
    XCTAssertEqual(moves.held, [21], "Only the same process is released, not one that got its pid.")
    XCTAssertTrue(moves.log.contains("free 23"), "A process that started after the crash inherited the move.")
    XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
  }

  /// Instructions per second on the performance cores and on all cores, over half a second.
  private func work(_ pid: Int32) -> (fast: Double, all: Double) {
    func read() -> GMProcess {
      var rows = [GMProcess](repeating: GMProcess(), count: 16384)
      let count = Int(gm_processes(&rows, Int32(rows.count)))
      return rows.prefix(count).first { $0.pid == pid } ?? GMProcess()
    }
    let before = read()
    usleep(500_000)
    let after = read()
    return (
      Double(after.instructions_p - before.instructions_p), Double(after.instructions - before.instructions)
    )
  }

  func testMacOSMovesARunningProcessAndLetsItGo() throws {
    var hasLevels: Int32 = 0
    var size = MemoryLayout<Int32>.size
    try XCTSkipUnless(
      sysctlbyname("hw.nperflevels", &hasLevels, &size, nil, 0) == 0 && hasLevels > 1,
      "This Mac has one kind of core.")
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/usr/bin/yes")
    child.standardOutput = FileHandle.nullDevice
    try child.run()
    defer { child.terminate() }
    let pid = child.processIdentifier
    XCTAssertEqual(gm_efficiency(pid, 1), 1)
    usleep(300_000)
    let moved = work(pid)
    XCTAssertGreaterThan(moved.all, 0)
    XCTAssertLessThan(moved.fast / moved.all, 0.05, "A moved process stays off the performance cores.")
    XCTAssertEqual(gm_efficiency(pid, 0), 1)
    usleep(300_000)
    let free = work(pid)
    XCTAssertGreaterThan(free.fast / free.all, 0.05, "A released process can use them again.")
    XCTAssertEqual(gm_efficiency(1, 1), 0, "macOS refuses to move a system process.")
  }

  func testTheFlowKeepsMovedOwnersAndAddsUpToTheTotal() throws {
    let owners = (1...12).map {
      PowerOwner(pid: Int32($0), name: "job\($0)", processes: 1, p: Double(13 - $0), held: $0 == 12 ? true : nil)
    }
    let power = PowerReading(
      mac: 100, gpu: 0, owners: owners, others: PowerOwner(pid: 0, name: "", processes: 3, p: 2))
    XCTAssertEqual(power.rest, 20)
    let line = #"""
      {"date":786500000,"session":"6F9619FF-8B86-D011-B42D-00C04FC964FF","cpu":1,"user":1,"system":0,"cores":[],\#
      "processes":[],"processCPU":{},"memory":0,"wired":0,"compressed":0,"swap":0,"pressure":1,"thermal":0,"interface":"en0",\#
      "received":0,"sent":0,"rx":0,"tx":0,"diskFree":0,"diskRead":0,"diskWrite":0}
      """#
    var reading = try JSONDecoder().decode(Reading.self, from: Data(line.utf8))
    reading.power = power
    let rows = FlowRow.rows(reading, history: [reading], limit: 5)
    XCTAssertEqual(rows.map(\.id), [1, 2, 3, 12, 0])
    XCTAssertEqual(rows.reduce(0) { $0 + $1.use.watts }, power.measured, accuracy: 0.001)
  }

  func testWattsReadAtEverySize() {
    XCTAssertEqual([31.4, 9.96, 4.21, 0.1, 0.0801, 0].map { watts($0) }, ["31 W", "10 W", "4.2 W", "0.1 W", "80 mW", "0 mW"])
    XCTAssertEqual(watts(nil), "—")
  }
}
