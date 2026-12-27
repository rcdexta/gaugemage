import XCTest

@testable import Gauges

/// Design and architecture rules, checked against the app source. Each failure message states the rule.
/// An allowed line names the file and a fragment of the line, with the reason it is allowed.
final class SourceRulesTests: XCTestCase {
  private static let sources: [(file: String, lines: [String])] = {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../Sources/Gauges").standardized
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    return names.filter { $0.hasSuffix(".swift") }.sorted().map { name in
      let text = (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? ""
      return (name, text.components(separatedBy: "\n"))
    }
  }()

  /// Lines that match `pattern`, outside `skip` files and not allowed by a (file, fragment) pair.
  private func lines(
    matching pattern: String, skip: Set<String> = [], allow: [(String, String)] = []
  ) -> [String] {
    let regex = try! NSRegularExpression(pattern: pattern)
    var found: [String] = []
    for (file, lines) in Self.sources where !skip.contains(file) {
      for (number, line) in lines.enumerated() {
        let range = NSRange(line.startIndex..., in: line)
        guard regex.firstMatch(in: line, range: range) != nil,
          !allow.contains(where: { $0.0 == file && line.contains($0.1) })
        else { continue }
        found.append("\(file):\(number + 1): \(line.trimmingCharacters(in: .whitespaces))")
      }
    }
    return found
  }

  func testSourcesAreFound() {
    XCTAssertGreaterThan(Self.sources.count, 10, "The rule checks read no source files.")
  }

  func testTextUsesTheAppTypeface() {
    let found = lines(
      matching: #"\.system\(size|Font\.system\(|\.font\(\.(caption2?|callout|headline|body|title[23]?|subheadline|footnote|largeTitle)\b"#,
      skip: ["Theme.swift"],
      allow: [
        ("GaugeDetail.swift", "design: .monospaced"),  // The recipe editor edits JSON in SF Mono.
        ("WishView.swift", "design: .monospaced"),  // A spell is a script.
      ])
    XCTAssertEqual(
      found, [],
      "Set text with Font.ui from Theme.swift, so it draws in the app typeface at the system text sizes.")
  }

  func testReservedHuesStayInTheTheme() {
    let found = lines(
      matching: #"systemPurple|systemOrange|systemRed|systemPink|Color\.(purple|orange|red|pink)\b|\.foregroundStyle\(\.(purple|orange|red|pink)\)"#,
      skip: ["Theme.swift"])
    XCTAssertEqual(
      found, [],
      "Use InstrumentTheme.warning and .critical. Orange and red mean pressure, and no series or control uses them.")
  }

  func testColorsComeFromTheSystem() {
    let found = lines(
      matching: #"Color\((red|hue|white):|NSColor\((red|calibratedRed|srgbRed|white|calibratedWhite|deviceRed):|#colorLiteral|Color\(\.sRGB"#,
      skip: ["Theme.swift"])
    XCTAssertEqual(
      found, [], "Use system semantic colors or the theme. Literal colors do not follow dark mode or Increase Contrast.")
  }

  func testDepthComesFromMaterials() {
    let found = lines(
      matching: #"\.shadow\("#,
      allow: [("Glance.swift", ".shadow(color: .black.opacity(0.15), radius: 1, y: 0.5)")])  // Picked tab lifts like a segmented control.
    XCTAssertEqual(found, [], "Use system materials and window shadows for depth. Do not draw a custom shadow.")
  }

  func testTablesUseDenseTable() {
    for (file, lines) in Self.sources {
      let text = lines.joined(separator: "\n")
      let tables = text.components(separatedBy: " Table(").count - 1
      let dense = text.components(separatedBy: ".denseTable()").count - 1
      XCTAssertLessThanOrEqual(
        tables, dense, "\(file): build every Table with denseTable(), for Activity Monitor density.")
    }
  }

  func testMomentsUseTheSharedFormatters() {
    let found = lines(
      matching: #"DateFormatter\(\)|\.formatted\(date:|\.formatted\(\.dateTime"#,
      skip: ["Reading.swift", "Runs.swift"],
      allow: [("Window.swift", ".help(row.started.formatted(date:")])  // The tooltip gives the full date.
    XCTAssertEqual(
      found, [],
      "Show a moment with stamp(), a table date with shortStamp() and a clock time with timeFormat, so every age reads the same way.")
  }

  func testToolsRunThroughTool() {
    let found = lines(
      matching: #"\bProcess\(\)"#, skip: ["Tool.swift"],
      allow: [
        ("Model.swift", "let proc = Process()"), ("Wishes.swift", "private let process = Process()"),  // Long-running children.
        ("Updater.swift", "let relaunch = Process()"),  // Outlives GaugeMage to open the new copy.
      ])
    XCTAssertEqual(
      found, [],
      "Run command-line tools with Tool.run. It returns a failure as a value, so a failed read can show as unavailable instead of as an empty or safe result.")
  }

  func testRecorderFilesStayFreeOfTheUI() {
    for (file, lines) in Self.sources where ["Sampler.swift", "Reading.swift"].contains(file) {
      XCTAssertFalse(
        lines.contains { $0.hasPrefix("import SwiftUI") || $0.hasPrefix("import AppKit") },
        "\(file) runs in the recorder. Keep the sampling loop independent of the UI.")
    }
  }

  func testAccentChoicesAvoidReservedHues() {
    XCTAssertTrue(
      Set(InstrumentTheme.accents).isDisjoint(with: ["Orange", "Red", "Pink", "Purple"]),
      "Orange, red, pink and purple are not accent choices, so no accent reads as pressure.")
    for name in InstrumentTheme.accents { XCTAssertEqual(InstrumentTheme.accent(from: name), name) }
    XCTAssertEqual(InstrumentTheme.accent(from: "Phosphor"), "Green", "Retired themes map to an accent.")
    XCTAssertEqual(InstrumentTheme.accent(from: "Cobalt"), "Teal")
    XCTAssertEqual(InstrumentTheme.accent(from: "Ember"), "System")
    XCTAssertEqual(InstrumentTheme.accent(from: nil), "System")
  }

  /// The smallest journal line an earlier version wrote. A new Reading field must be optional.
  func testTheOldestJournalLineStillDecodes() throws {
    let line = #"""
      {"date":786500000,"session":"6F9619FF-8B86-D011-B42D-00C04FC964FF","cpu":12.5,"user":8,"system":4.5,\#
      "cores":[10,20],"processes":[{"pid":42,"name":"swift-frontend","cpu":9.5,"resident":1000000}],\#
      "processCPU":{"swift-frontend":9.5},"memory":8e9,"wired":1e9,"compressed":5e8,"swap":0,"pressure":1,\#
      "thermal":0,"interface":"en0","received":1000,"sent":500,"rx":10,"tx":5,"diskFree":5e11,\#
      "diskRead":0,"diskWrite":0,"gpu":3,"battery":null}
      """#
    let reading = try JSONDecoder().decode(Reading.self, from: Data(line.utf8))
    XCTAssertEqual(reading.processes.first?.name, "swift-frontend")
    XCTAssertNil(reading.runs, "A line without runs predates run tracking.")
  }

  func testARunThatWaitedInAnOldRecordingStillReads() throws {
    let line = #"""
      {"pid":42,"agent":"Claude Code","directory":"/work/api","started":786500000,"cpu":1,"resident":1000,\#
      "processes":2,"state":"waiting","tool":"Bash","hooked":true}
      """#
    let run = try JSONDecoder().decode(RunReading.self, from: Data(line.utf8))
    XCTAssertEqual(RunRow(run: run, ended: nil).status, "Idle")
  }
}
