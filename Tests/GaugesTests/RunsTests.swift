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
}
