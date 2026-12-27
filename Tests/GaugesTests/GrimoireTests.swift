import MacProbe
import XCTest

@testable import Gauges

/// Runs the spells that come with GaugeMage in a made-up home folder with known sessions.
final class GrimoireTests: XCTestCase {
  private var home = URL(fileURLWithPath: "/")
  override func setUpWithError() throws {
    home = FileManager.default.temporaryDirectory.appendingPathComponent("grimoire-" + UUID().uuidString)
  }
  override func tearDown() { try? FileManager.default.removeItem(at: home) }

  private func write(_ path: String, _ lines: [String]) throws {
    let file = home.appendingPathComponent(path)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(lines.joined(separator: "\n").utf8).write(to: file)
  }
  private func time(_ ago: Double) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.string(from: Date().addingTimeInterval(-ago))
  }
  private func claude(_ id: String, _ ago: Double, sent: Int, cached: Int, written: Int, helper: Bool = false) -> String {
    #"{"type":"assistant","isSidechain":\#(helper),"timestamp":"\#(time(ago))","message":{"id":"\#(id)","content":"output_tokens","usage":{"input_tokens":\#(sent),"cache_read_input_tokens":\#(cached),"cache_creation_input_tokens":0,"output_tokens":\#(written)}}}"#
  }
  private func codex(_ total: Int, _ ago: Double, sent: Int, cached: Int, written: Int) -> String {
    #"{"type":"event_msg","timestamp":"\#(time(ago))","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":\#(total)},"last_token_usage":{"input_tokens":\#(sent),"cached_input_tokens":\#(cached),"output_tokens":\#(written)}}}}"#
  }
  private func record(_ ago: Double, claude: Double, other: Double) -> String {
    let date = Date().addingTimeInterval(-ago).timeIntervalSinceReferenceDate
    func use(_ w: Double) -> String { #"{"pid":0,"name":"","processes":1,"p":\#(w),"e":0,"g":0,"ip":1,"ie":0}"# }
    return #"{"date":\#(date),"power":{"agents":{"Claude Code":\#(use(claude)),"Goose":\#(use(other))}}}"#
  }
  private func cast(_ recipe: Recipe) async throws -> (value: Double?, text: String) {
    let home = home.path, script = try XCTUnwrap(recipe.spell?.script)
    let output = try await Task.detached {
      try Tool.run("/bin/zsh", ["-f", "-c", "{\n" + script + "\n} 2>&1"], environment: ["HOME": home, "PATH": "/usr/bin:/bin"]).get()
    }.value
    let text = output.text.trimmingCharacters(in: .whitespacesAndNewlines)
    return (Double(text), text)
  }
  /// Two Claude Code folders and Codex: 100 + 200 + 300 tokens in the last minutes.
  private func sessions() throws {
    try write(".claude/projects/a/one.jsonl", [
      #"cut line with "output_tokens" in it"#,
      claude("old", 5000, sent: 1, cached: 0, written: 9999),
      claude("m1", 200, sent: 10, cached: 90, written: 40),
      claude("m1", 199, sent: 10, cached: 90, written: 100),  // The same answer again, now complete.
      #"{"type":"user","timestamp":"\#(time(100))","message":"output_tokens"}"#,
    ])
    try write(".claude-b/projects/b/two.jsonl", [
      claude("m2", 60, sent: 100, cached: 900, written: 200),
      claude("m3", 20, sent: 5, cached: 0, written: 0, helper: true),
    ])
    let event = codex(5000, 100, sent: 1000, cached: 500, written: 300)
    try write(".codex/sessions/2026/12/27/r.jsonl", [
      event, event, #"{"type":"event_msg","timestamp":"\#(time(90))","payload":{"type":"token_count","info":null,"note":"\"output_tokens\""}}"#,
    ])
  }

  func testTokensCountEveryAnswerOnceInEveryFolder() async throws {
    try sessions()
    let minute = try await cast(Grimoire.tokensPerMinute)
    XCTAssertEqual(minute.value ?? -1, 600 / 5, accuracy: 0.001, minute.text)
    let context = try await cast(Grimoire.context)
    XCTAssertEqual(context.value, 1200, "The newest answer that is not from a helper. " + context.text)
    let hits = try await cast(Grimoire.cacheHits)
    XCTAssertEqual(hits.value ?? -1, 100 * 1490 / 2105, accuracy: 0.001, hits.text)
  }

  func testEnergyPerTokenJoinsPowerAndTokens() async throws {
    try sessions()
    let history = "Library/Application Support/GaugeMage/History/"
    let few = try await cast(Grimoire.energyPerToken)
    XCTAssertNil(few.value)
    XCTAssertTrue(few.text.contains("a minute of its own recording"), few.text)
    // 6 W for 300 seconds over two files. Goose wrote no tokens that the spell counts, so its watts stay out.
    try write(history + "499000.jsonl", stride(from: 300.0, to: 150, by: -2).map { record($0, claude: 6, other: 50) })
    try write(history + "499001.jsonl", stride(from: 150.0, through: 0, by: -2).map { record($0, claude: 6, other: 50) })
    let energy = try await cast(Grimoire.energyPerToken)
    XCTAssertEqual(energy.value ?? -1, 1000 * 6 * 300 / 600, accuracy: 50, energy.text)
  }

  func testWithoutSessionsASpellSaysSo() async throws {
    try write("empty", [])
    let context = try await cast(Grimoire.context)
    XCTAssertEqual(context.text, "No session got an answer in the last hour.")
  }

  func testTheSpellsAreValidAndReadOnlyWhatTheyName() throws {
    for recipe in [Grimoire.energyPerToken, Grimoire.tokensPerMinute, Grimoire.context, Grimoire.cacheHits] {
      XCTAssertNoThrow(try recipe.validate(), recipe.title)
      XCTAssertEqual(recipe.spell?.network, false, recipe.title)
    }
    XCTAssertNoThrow(try Spell(script: "ls", reads: ["~/.claude*/projects"]).validate())
    for reads in ["~/*", "~/D*/x", "~/**/projects", "/Users/*"] {
      XCTAssertThrowsError(try Spell(script: "ls", reads: [reads]).validate(), reads)
    }
  }

  func testAgentReadingsJoinTheChipAndTheAgents() {
    var reading = Self.reading()
    reading.power = PowerReading(
      owners: [], others: PowerOwner(pid: 0, name: "", processes: 0),
      agents: [
        "Claude Code": PowerOwner(pid: 0, name: "Claude Code", processes: 3, p: 3, e: 0.5, g: 0.5, ip: 6, ie: 1),
        "Codex": PowerOwner(pid: 0, name: "Codex", processes: 1, p: 0, e: 0.5, g: 0, ip: 0, ie: 1),
      ])
    func value(_ sensor: Sensor) -> Double? { Recipe(title: "A", sensor: sensor).value(reading) }
    XCTAssertEqual(value(.agentPower), 4.5)
    XCTAssertEqual(value(.agentInstructions), 8)
    XCTAssertEqual(value(.agentEnergyPerInstruction), 0.5, "4 W of CPU over 8 billion instructions per second")
    XCTAssertEqual(value(.agentPerformanceShare), 75)
    reading.power?.agents = [:]
    for sensor in [Sensor.agentPower, .agentEnergyPerInstruction, .agentPerformanceShare, .memoryStall] {
      XCTAssertNil(value(sensor), "No agent and no counter is no value, not a zero.")
      XCTAssertFalse(Wishes.ideas(reading).contains { $0.recipe.sensor == sensor })
    }
  }

  func testTheMemoryCountersOfThisChipAreInRange() throws {
    guard let source = gm_dram_open() else { throw XCTSkip("This chip does not report its memory traffic.") }
    defer { gm_dram_close(source) }
    XCTAssertEqual(gm_dram_sample(source).bandwidth, -1, "The first sample has nothing to compare with.")
    usleep(300_000)
    let use = gm_dram_sample(source)
    XCTAssertGreaterThan(use.bandwidth, 0)
    XCTAssertLessThan(use.bandwidth, 2000)
    XCTAssertTrue((-1...100).contains(use.stall))
  }

  static func reading(battery: Double? = nil) -> Reading {
    Reading(
    date: Date(), session: UUID(), cpu: 0, user: 0, system: 0, cores: [], processes: [], processCPU: [:],
    memory: 0, wired: 0, compressed: 0, swap: 0, pressure: 0, thermal: 0, interface: "", received: nil, sent: nil,
    rx: nil, tx: nil, diskFree: nil, diskRead: nil, diskWrite: nil, gpu: nil, battery: battery)
  }
}
