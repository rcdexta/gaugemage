import MacProbe
import XCTest

@testable import Gauges

final class RunsTests: XCTestCase {
  private func run(
    _ directory: String, agent: String = "Claude Code", pid: Int32 = 10, state: String = "idle"
  )
    -> RunReading
  {
    RunReading(
      pid: pid, agent: agent, directory: directory, started: Date(timeIntervalSince1970: 0), cpu: 0,
      resident: 0, processes: 1, state: state)
  }

  func testProjectNamesGenericCheckoutFoldersByParent() {
    XCTAssertEqual(run("/Users/me/vibes/GaugeMage").project, "GaugeMage")
    XCTAssertEqual(run("/Users/me/jobs/1/sathish/worktree").project, "sathish/worktree")
    XCTAssertEqual(run("/Users/me/jobs/2/gina/Worktree").project, "gina/Worktree")
  }

  func testTrafficNameSplitsTrailingPid() {
    XCTAssertEqual(trafficName("codex.30782").name, "codex")
    XCTAssertEqual(trafficName("codex.30782").pid, "30782")
    XCTAssertEqual(trafficName("2.1.330.39051").name, "2.1.330")
    XCTAssertEqual(trafficName("com.apple.WebKit").name, "com.apple.WebKit")
    XCTAssertEqual(trafficName("com.apple.WebKit").pid, "")
    XCTAssertEqual(trafficName("kernel_task").name, "kernel_task")
    XCTAssertEqual(trafficName("trailing.").name, "trailing.")
  }

  func testProcessLabelNamesClaudeOnlyInsideAClaudeRun() {
    let claude = run("/tmp/a", pid: 7)
    let codex = run("/tmp/b", agent: "Codex", pid: 8)
    XCTAssertEqual(
      processLabel(ProcRow(pid: 9, name: "2.1.330", cpu: 0, resident: 0, run: 7), runs: [claude]),
      "claude 2.1.330")
    XCTAssertEqual(
      processLabel(ProcRow(pid: 9, name: "2.1.330", cpu: 0, resident: 0, run: 8), runs: [codex]),
      "2.1.330")
    XCTAssertEqual(
      processLabel(ProcRow(pid: 9, name: "2.1.330", cpu: 0, resident: 0), runs: [claude]), "2.1.330"
    )
    XCTAssertEqual(
      processLabel(ProcRow(pid: 9, name: "bash", cpu: 0, resident: 0, run: 7), runs: [claude]),
      "bash")
  }

  func testShortStampNamesTheDayOnlyWhenItIsNotToday() {
    let now = Date()
    XCTAssertEqual(shortStamp(now).count, 5)
    XCTAssertEqual(shortStamp(now.addingTimeInterval(-86_400)), "Yesterday")
    XCTAssertFalse(shortStamp(now.addingTimeInterval(-86_400 * 5)).contains(":"))
  }

  func testRosterOrderPutsWaitingFirstAndEndedLast() {
    let rows = [
      RunRow(run: run("/a", state: "idle"), ended: nil),
      RunRow(run: run("/b", state: "active"), ended: nil),
      RunRow(run: run("/c", state: "waiting"), ended: nil),
      RunRow(run: run("/d", state: "waiting"), ended: Date()),
    ].sorted { $0.rank < $1.rank }
    XCTAssertEqual(rows.map(\.project), ["c", "b", "a", "d"])
    XCTAssertTrue(rows[3].status.hasPrefix("Ended "))
  }

  func testAgentUnderAnotherAgentJoinsTheOuterRun() {
    // Claude Code runs its search tool as its own binary, from a shell it started.
    let procs = [
      RunProcess(pid: 10, ppid: 5, name: "claude", load: 0, resident: 0),
      RunProcess(pid: 11, ppid: 10, name: "zsh", load: 0, resident: 0),
      RunProcess(pid: 12, ppid: 11, name: "2.1.337", load: 6, resident: 0),
      RunProcess(pid: 20, ppid: 5, name: "codex", load: 0, resident: 0),
      RunProcess(pid: 30, ppid: 1, name: "claude", load: 0, resident: 0),
    ]
    let kinds: [Int32: String] = [10: "claude", 12: "claude", 20: "codex", 30: "claude"]
    XCTAssertEqual(Runs.roots(procs, kinds: kinds).map(\.pid), [10, 20])
  }

  func testRunThatStreamsItsReplyIsActive() {
    let me = RunProcess(pid: getpid(), ppid: getppid(), name: "claude", load: 0, resident: 0)
    XCTAssertEqual(RunTracker().sample([me], cores: 8).first?.state, "idle")
    XCTAssertEqual(
      RunTracker().sample([me], cores: 8, network: [getpid(): 4000]).first?.state, "active")
  }

  func testApprovalWaitLastsUntilWorkStarts() throws {
    let events = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: events) }
    func post(_ event: String, tool: String, at t: Date) throws {
      let line = HookEvent(t: t.timeIntervalSince1970, agent: "claude", pid: getpid(), event: event, tool: tool)
      let handle = try FileHandle(forWritingTo: events)
      defer { try? handle.close() }
      try handle.seekToEnd()
      try handle.write(contentsOf: JSONEncoder().encode(line) + Data([10]))
    }
    FileManager.default.createFile(atPath: events.path, contents: nil)
    let tracker = RunTracker(events: events)
    let start = Date()
    // The agent draws its prompt at 3 percent of one core, which is not an answer.
    let agent = RunProcess(pid: getpid(), ppid: getppid(), name: "claude", load: 3.0 / 8, resident: 0)
    let command = RunProcess(pid: Int32.max - 1, ppid: getpid(), name: "zsh", load: 0, resident: 0)
    // Claude Code restarts its keep-awake helper while the dialog is open.
    let awake = RunProcess(pid: Int32.max - 2, ppid: getpid(), name: "caffeinate", load: 0, resident: 0)
    XCTAssertEqual(tracker.sample([agent], cores: 8, now: start).first?.state, "active")
    try post("PermissionRequest", tool: "Bash", at: start)
    XCTAssertEqual(tracker.sample([agent, awake], cores: 8, now: start + 2).first?.state, "waiting")
    XCTAssertEqual(tracker.sample([agent, awake], cores: 8, now: start + 20).first?.tool, "Bash")
    // A hook that announces the request, such as a sound, runs for a few seconds.
    XCTAssertEqual(tracker.sample([agent, awake, command], cores: 8, now: start + 22).first?.state, "waiting")
    XCTAssertEqual(tracker.sample([agent, awake, command], cores: 8, now: start + 26).first?.state, "waiting")
    // The approved command keeps running.
    XCTAssertNotEqual(tracker.sample([agent, awake, command], cores: 8, now: start + 32).first?.state, "waiting")
    try post("PermissionRequest", tool: "AskUserQuestion", at: start + 40)
    let question = tracker.sample([agent], cores: 8, now: start + 42).first
    XCTAssertEqual(question?.state, "input")
    XCTAssertNil(question?.tool)
  }

  func testScriptAgentsAreFoundByTheScriptTheyRun() {
    XCTAssertEqual(Runs.kind(arguments: ["node", "/opt/homebrew/bin/gemini", "-y"]), "gemini")
    XCTAssertEqual(Runs.kind(arguments: ["node", "--no-warnings", "/Users/me/.npm/bin/pi"]), "pi")
    XCTAssertEqual(
      Runs.kind(arguments: ["node", "/x/node_modules/@sourcegraph/amp/dist/main.js"]), "amp")
    XCTAssertEqual(
      Runs.kind(arguments: ["node", "/x/node_modules/@anthropic-ai/claude-code/cli.js"]), "claude")
    XCTAssertEqual(Runs.kind(arguments: ["/usr/bin/python3", "/Users/me/.local/bin/aider"]), "aider")
    XCTAssertNil(Runs.kind(arguments: ["node", "/x/node_modules/some-mcp-server/index.js"]))
    XCTAssertNil(Runs.kind(arguments: ["node"]))
    XCTAssertTrue(Runs.interpreter("Python") && Runs.interpreter("python3.12") && Runs.interpreter("bun"))
    XCTAssertEqual(Runs.kind(pid: 0, name: "agy"), "agy")
  }

  func testRunTotalsWhatItsProcessesWriteAndHistoryKeepsIt() {
    let tracker = RunTracker()
    let tree = [
      RunProcess(pid: getpid(), ppid: getppid(), name: "claude", load: 0, resident: 0, wrote: 1000),
      RunProcess(pid: Int32.max - 1, ppid: getpid(), name: "zsh", load: 0, resident: 0, wrote: 24),
    ]
    XCTAssertEqual(tracker.sample(tree, cores: 8).first?.written, 1024)
    let run = tracker.sample(tree, cores: 8).first
    XCTAssertEqual(run?.written, 2048)
    XCTAssertEqual(RunReading.expand(run.map { [$0.details] }, run.map { [$0.load] } ?? [])?.first?.written, 2048)
  }

  func testProbeCountsBytesThisProcessWritesToDisk() throws {
    func written() -> UInt64 {
      var rows = [GMProcess](repeating: GMProcess(), count: max(4096, Int(proc_listallpids(nil, 0)) * 2))
      let n = Int(gm_processes(&rows, Int32(rows.count)))
      return rows.prefix(n).first { $0.pid == getpid() }?.written ?? 0
    }
    let before = written()
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    defer { unlink(path) }
    let fd = open(path, O_CREAT | O_WRONLY, 0o600)
    XCTAssertGreaterThanOrEqual(fd, 0)
    // Past the page cache, so the bytes reach the disk inside this test.
    _ = fcntl(fd, F_NOCACHE, 1)
    let chunk = [UInt8](repeating: 7, count: 1 << 20)
    for _ in 0..<4 { XCTAssertEqual(write(fd, chunk, chunk.count), chunk.count) }
    fsync(fd)
    close(fd)
    XCTAssertGreaterThanOrEqual(written() - before, 4 << 20)
  }

  func testArgumentsOfThisProcessAreRead() {
    XCTAssertFalse(Runs.arguments(getpid()).isEmpty)
  }
}
