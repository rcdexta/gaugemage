import XCTest

@testable import Gauges

/// These tests run real scripts in the real sandbox.
final class SpellTests: XCTestCase {
  private func cast(_ script: String, reads: [String] = [], network: Bool = false, timeout: TimeInterval = 8) async
    -> Result<Double, Failure>
  {
    await Task.detached {
      SpellBox.run(Spell(script: script, reads: reads, network: network), timeout: timeout)
    }.value
  }
  private func value(_ script: String, reads: [String] = [], network: Bool = false) async throws -> Double {
    try await cast(script, reads: reads, network: network).get()
  }
  private var home: URL { URL(fileURLWithPath: NSHomeDirectory()) }

  func testASpellGivesTheNumberOnItsLastLine() async throws {
    let sum = try await value("echo starting\necho $((40 + 2))")
    XCTAssertEqual(sum, 42)
    let processes = try await value("ps -axo pid | wc -l")
    XCTAssertGreaterThan(processes, 10)
    let named = try await value("pgrep -x logd | wc -l")
    XCTAssertGreaterThanOrEqual(named, 1)
    let volume = try await value("df -k / | awk 'END { print $2 }'")
    XCTAssertGreaterThan(volume, 1000)
  }

  func testASpellCannotChangeAnything() async throws {
    let mark = "gaugemage-test-" + UUID().uuidString
    for place in [home.appendingPathComponent(mark).path, "/tmp/" + mark, "/Users/Shared/" + mark] {
      let result = await cast("echo x > '\(place)' && echo 1")
      XCTAssertThrowsError(try result.get(), place)
      XCTAssertFalse(FileManager.default.fileExists(atPath: place))
    }
    for script in [
      "open -a TextEdit && echo 1", "osascript -e 'tell application \"Finder\" to count windows' && echo 1",
      "launchctl submit -l \(mark) -- /usr/bin/true && echo 1", "kill -0 \(getpid()) && echo 1",
      "defaults write org.gaugemage.\(mark) a 1; defaults read org.gaugemage.\(mark) a",
    ] {
      let result = await cast(script)
      XCTAssertThrowsError(try result.get(), script)
    }
    let own = try await value("echo 7 > note && cat note")
    XCTAssertEqual(own, 7, "A spell can use its own temporary folder.")
    let here = try await value("/usr/bin/python3 -I - <<'EOF'\nprint(4 + 4)\nEOF")
    XCTAssertEqual(here, 8)
    // /dev/fd lets a tool write to its own output, but not to a file that is open only for reading.
    let open = FileManager.default.temporaryDirectory.appendingPathComponent(mark)
    try Data("5\n".utf8).write(to: open)
    defer { try? FileManager.default.removeItem(at: open) }
    let again = await cast("exec 3< '\(open.path)'\necho 9 > /dev/fd/3 && echo 1")
    XCTAssertThrowsError(try again.get())
    XCTAssertEqual(try String(contentsOf: open, encoding: .utf8), "5\n")
  }

  func testASpellCanAskTheHardware() async throws {
    for form in ["", "-a"] {
      let size = try await value("ioreg \(form) -r -d 1 -c IOPlatformExpertDevice | wc -c")
      XCTAssertGreaterThan(size, 300, "ioreg " + form)
    }
  }

  func testASpellReadsOnlyWhatTheUserApproved() async throws {
    let folder = home.appendingPathComponent(".gaugemage-test-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    try Data("5\n".utf8).write(to: folder.appendingPathComponent("number"))
    try Data("6\n".utf8).write(to: folder.appendingPathComponent(".env.local"))
    let path = "~/" + folder.lastPathComponent
    let approved = try await value("cat \(path)/number", reads: [path])
    XCTAssertEqual(approved, 5)
    for (script, reads) in [
      ("cat \(path)/number", []), ("cat \(path)/number", ["~/Downloads"]), ("cat \(path)/.env.local", [path]),
      ("ls \(path) | wc -l", []),
    ] {
      let result = await cast(script, reads: reads)
      XCTAssertThrowsError(try result.get(), script)
    }
    for secret in SpellBox.secrets {
      XCTAssertTrue(SpellBox.profile(Spell(script: "ls"), 0).contains("/" + secret), secret)
    }
  }

  func testASpellStaysOffTheNetwork() async throws {
    // A server on this Mac, so the test needs no internet.
    let listener = socket(AF_INET, SOCK_STREAM, 0)
    defer { close(listener) }
    var address = sockaddr_in()
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    var size = socklen_t(MemoryLayout<sockaddr_in>.size)
    let bound = withUnsafeMutablePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.bind(listener, $0, size) == 0 && listen(listener, 4) == 0 && getsockname(listener, $0, &size) == 0
      }
    }
    XCTAssertTrue(bound)
    let script = "nc -z -G 2 127.0.0.1 \(UInt16(bigEndian: address.sin_port)) && echo 1"
    let result = await cast(script)
    XCTAssertThrowsError(try result.get())
    let allowed = try await value(script, network: true)
    XCTAssertEqual(allowed, 1)
  }

  func testASlowSpellEndsWithEverythingItStarted() async throws {
    let began = Date()
    let result = await cast("sleep 47.25 | cat; echo 1", timeout: 1)
    XCTAssertThrowsError(try result.get())
    XCTAssertLessThan(Date().timeIntervalSince(began), 5)
    // A killed process stays in the list until launchd collects it, so look for up to two seconds.
    var left = 1
    for _ in 0..<10 where left > 0 {
      let found = await Task.detached { Tool.run("/bin/ps", ["-axo", "args"]) }.value
      left = try found.get().text.split(separator: "\n").filter { $0 == "sleep 47.25" }.count
      if left > 0 { try await Task.sleep(for: .milliseconds(200)) }
    }
    XCTAssertEqual(left, 0)
  }

  func testAFailedReadIsNeverAZero() {
    func read(_ text: String, _ errors: String = "") -> Double? { try? SpellBox.read(text, errors: errors).get() }
    XCTAssertEqual(read("  1,234.5 \n\n"), 1234.5)
    XCTAssertEqual(read("-61 dBm"), -61)
    XCTAssertEqual(read("0"), 0)
    XCTAssertNil(read("0", "ls: Operation not permitted"))
    XCTAssertEqual(read("3", "warning: slow"), 3)
    for text in ["", "none", "1 2", "nan", "load 1.2 1.3"] { XCTAssertNil(read(text), text) }
  }

  func testAChangedSpellNeedsANewApproval() {
    let spell = Spell(script: "echo 1", every: 5, reads: ["~/a"], note: "One")
    var other = spell
    (other.every, other.note) = (60, "Another note")
    XCTAssertEqual(spell.id, other.id, "How often it runs and its note change nothing that it can do.")
    for change: (inout Spell) -> Void in [
      { $0.script = "echo 2" }, { $0.reads = ["~/b"] }, { $0.reads = [] }, { $0.network = true },
    ] {
      var changed = spell
      change(&changed)
      XCTAssertNotEqual(spell.id, changed.id)
    }
  }

  func testAmountsReadLikeNumbersOnAGauge() {
    XCTAssertEqual(amount(65504, "stars"), "65,504 stars")
    XCTAssertEqual(amount(49866.41, "$"), "$49,866")
    XCTAssertEqual(amount(4.234, "ms"), "4.23 ms")
    XCTAssertEqual(amount(134.6, "ms"), "134.6 ms")
    XCTAssertEqual(amount(49.4, "°F"), "49.40°F")
    XCTAssertEqual(amount(0, ""), "0")
    XCTAssertEqual(amount(-61, "dBm"), "-61 dBm")
    XCTAssertEqual(amount(1_678_979_831, "tokens"), "1.7B tokens")
    XCTAssertEqual(amount(nil, "ms"), "—")
  }

  func testTheGraphOfASpellShowsWhereTheNumberMoves() {
    func range(_ values: [Double]) -> ClosedRange<Double> {
      let recipe = Recipe(title: "A", sensor: .spell, spell: Spell(script: "ls"))
      return recipe.range(values.map { reading([recipe.sourceKey: $0]) })
    }
    XCTAssertEqual(range([0, 3]), 0...3)
    XCTAssertEqual(range([2, 9]), 0...9)
    XCTAssertEqual(range([100, 110]), 98...112)
    XCTAssertEqual(range([-60, -50]), -62 ... -48)
    XCTAssertLessThan(range([65505, 65505]).lowerBound, 65505)
    XCTAssertGreaterThan(range([0, 0]).upperBound, 0)
  }
  private func reading(_ external: [String: Double]) -> Reading {
    var r = Reading(
      date: Date(), session: UUID(), cpu: 0, user: 0, system: 0, cores: [], processes: [], processCPU: [:],
      memory: 0, wired: 0, compressed: 0, swap: 0, pressure: 0, thermal: 0, interface: "", received: nil, sent: nil,
      rx: nil, tx: nil, diskFree: nil, diskRead: nil, diskWrite: nil, gpu: nil, battery: nil)
    r.external = external
    return r
  }

  func testARecipeWithASpellSurvivesSavingAndSharing() throws {
    let recipe = Recipe(
      title: "Stars", sensor: .spell, unit: "", pane: "CPU", symbol: "star", spell: Spell(script: "echo \"1\"\n", network: true))
    let copy = try JSONDecoder().decode(Recipe.self, from: Data(recipe.json.utf8))
    XCTAssertEqual(copy, recipe)
    XCTAssertNil(recipe.shared.pane)
    XCTAssertEqual(recipe.shared.spell?.id, recipe.spell?.id)
    XCTAssertThrowsError(try Recipe(title: "No script", sensor: .spell).validate())
  }
}
