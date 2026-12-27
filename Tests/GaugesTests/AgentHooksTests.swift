import XCTest

@testable import Gauges

final class AgentHooksTests: XCTestCase {
  private func temp(_ json: String?) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let file = dir.appendingPathComponent("settings.json")
    if let json { try Data(json.utf8).write(to: file) }
    return file
  }

  private func hooks(_ file: URL) throws -> [String: [[String: Any]]] {
    let root = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
    return root["hooks"] as? [String: [[String: Any]]] ?? [:]
  }

  func testCleanupRemovesOnlyTheEntriesOfEarlierVersions() throws {
    let ours = #"{"type":"command","command":"/Applications/GaugeMage.app/Contents/MacOS/GaugeMage --hook claude # GaugeMage run hook"}"#
    let file = try temp(
      #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]},{"hooks":["# + ours
        + #"]}],"PermissionRequest":[{"hooks":["# + ours + #"]}]},"theme":"dark"}"#)
    let target = AgentHooks.Target(agent: "Claude Code", file: file)
    XCTAssertTrue(AgentHooks.installed(target))
    try AgentHooks.remove(target)
    let root = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
    XCTAssertEqual(root["theme"] as? String, "dark")
    XCTAssertEqual(try hooks(file).keys.sorted(), ["Stop"])
    XCTAssertEqual(try hooks(file)["Stop"]?.count, 1)
    XCTAssertFalse(AgentHooks.installed(target))
    XCTAssertTrue(FileManager.default.fileExists(atPath: file.appendingPathExtension("gaugemage-backup").path))
  }

  func testNonObjectSettingsAreLeftUnchanged() throws {
    let file = try temp("[1, 2]")
    XCTAssertThrowsError(try AgentHooks.remove(AgentHooks.Target(agent: "Claude Code", file: file)))
    XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "[1, 2]")
  }
}
