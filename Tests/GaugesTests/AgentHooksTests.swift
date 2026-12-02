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

  func testInstallTwiceKeepsOtherHooksAndAddsOneEntryPerEvent() throws {
    let file = try temp(
      #"{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]}}"#)
    let target = AgentHooks.Target(agent: "Claude Code", file: file)
    try AgentHooks.install(target)
    try AgentHooks.install(target)
    let installed = try hooks(file)
    XCTAssertEqual(installed["Stop"]?.count, 2)
    XCTAssertEqual(installed["PermissionRequest"]?.count, 1)
    XCTAssertEqual(installed["Notification"]?.first?["matcher"] as? String, "idle_prompt|elicitation_dialog")
    let handler = (installed["PermissionRequest"]?.first?["hooks"] as? [[String: Any]])?.first
    XCTAssertEqual(handler?["async"] as? Bool, true)
    XCTAssertTrue(AgentHooks.installed(target))
    XCTAssertTrue(
      FileManager.default.fileExists(atPath: file.appendingPathExtension("gaugemage-backup").path))
  }

  func testRemoveRestoresOnlyTheUsersHooks() throws {
    let file = try temp(
      #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]},"theme":"dark"}"#)
    let target = AgentHooks.Target(agent: "Claude Code", file: file)
    try AgentHooks.install(target)
    try AgentHooks.remove(target)
    let root = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
    XCTAssertEqual(root["theme"] as? String, "dark")
    XCTAssertEqual(try hooks(file).keys.sorted(), ["Stop"])
    XCTAssertFalse(AgentHooks.installed(target))
  }

  func testCodexEntriesStayMinimalAndMissingFileIsCreated() throws {
    let file = try temp(nil)
    let target = AgentHooks.Target(agent: "Codex", file: file)
    try AgentHooks.install(target)
    let handler = (try hooks(file)["PermissionRequest"]?.first?["hooks"] as? [[String: Any]])?.first
    XCTAssertEqual(handler?.keys.sorted(), ["command", "type"])
    XCTAssertTrue((handler?["command"] as? String)?.contains("--hook codex") == true)
    try AgentHooks.remove(target)
    XCTAssertTrue(try hooks(file).isEmpty)
  }

  func testNonObjectSettingsAreLeftUnchanged() throws {
    let file = try temp("[1, 2]")
    XCTAssertThrowsError(try AgentHooks.install(AgentHooks.Target(agent: "Claude Code", file: file)))
    XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "[1, 2]")
  }
}
