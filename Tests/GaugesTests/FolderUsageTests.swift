import Darwin
import XCTest

@testable import Gauges

final class FolderUsageTests: XCTestCase {
  func testRanksAllocatedSpaceAndIgnoresLinksToOtherTrees() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: root) }
    var expected = [String: Int64]()
    for i in 1...7 {
      let directory = root.appendingPathComponent("folder-\(i)")
      try fm.createDirectory(at: directory, withIntermediateDirectories: false)
      let file = directory.appendingPathComponent("data")
      try Data(repeating: 62, count: i * 65536).write(to: file)
      var stats = stat()
      XCTAssertEqual(lstat(file.path, &stats), 0)
      let fileBytes = stats.st_blocks * 512
      try fm.linkItem(at: file, to: directory.appendingPathComponent("second-name"))
      XCTAssertEqual(lstat(directory.path, &stats), 0)
      expected[directory.lastPathComponent] = fileBytes + stats.st_blocks * 512
    }
    let sparse = root.appendingPathComponent("folder-1/hole")
    XCTAssertTrue(fm.createFile(atPath: sparse.path, contents: nil))
    XCTAssertEqual(truncate(sparse.path, 100_000_000), 0)
    try fm.createSymbolicLink(at: root.appendingPathComponent("alias"), withDestinationURL: root)
    let result = try FolderScanner.scan([root]) { _ in }
    XCTAssertEqual(
      result.largest.map(\.name), ["folder-7", "folder-6", "folder-5", "folder-4", "folder-3"])
    for row in result.largest { XCTAssertEqual(row.allocated, expected[row.name]) }
    XCTAssertEqual(result.skipped, 0)
  }

  func testAgentFoldersAreMeasuredWholeAndNamedByAgent() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let sessions = root.appendingPathComponent("sessions/2026")
    try fm.createDirectory(at: sessions, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    try Data(repeating: 1, count: 300_000).write(to: sessions.appendingPathComponent("a.jsonl"))
    try Data(repeating: 2, count: 40_000).write(to: root.appendingPathComponent("state.json"))
    let file = root.appendingPathComponent("state.json")
    let missing = root.appendingPathComponent("missing")
    let result = try FolderScanner.scan([root, file, missing], byRoot: true) { _ in }
    XCTAssertEqual(
      result.largest.map(\.name),
      [root.path, file.path].map { ($0 as NSString).abbreviatingWithTildeInPath })
    XCTAssertGreaterThan(result.largest[0].allocated, 340_000)
    XCTAssertEqual(result.skipped, 1)
    XCTAssertEqual(AgentFolders.agent("~/.codex"), "Codex")
    XCTAssertEqual(AgentFolders.agent("~/.claude.json.backup"), "Claude Code")
    XCTAssertEqual(AgentFolders.agent(AgentFolders.claudeTemp), "Claude Code")
    XCTAssertNil(AgentFolders.agent("~/Documents"))
    XCTAssertEqual(
      FolderScope.agents.url("~/.codex").path, (("~/.codex") as NSString).expandingTildeInPath)
  }
}
