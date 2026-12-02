import XCTest

@testable import Gauges

final class WishesTests: XCTestCase {
  func testSuggestionsAreScopedAndPrefixSearchable() {
    let network = Wishes.suggestions(view: "Network", process: "swift-frontend", query: "")
    XCTAssertEqual(network.first?.recipe.sensor, .download)
    XCTAssertEqual(Set(network.map(\.id)).count, network.count)
    XCTAssertEqual(network.filter { $0.matches("net upl") }.map(\.recipe.sensor), [.upload])
    XCTAssertTrue(network.contains { $0.matches("cpu rust") })
    XCTAssertFalse(network.contains { $0.matches("predict next week") })
    XCTAssertEqual(
      Wishes.suggestions(view: "CPU", process: "Xcode", query: "", names: ["Xcode"]).first?.recipe
        .processes, ["Xcode"])
  }
  func testWidgetPaneSurvivesReloadAndLegacyWidgetsOpenInOverview() throws {
    let legacy = Data(#"{"version":1,"title":"Download","sensor":"download"}"#.utf8)
    var recipe = try JSONDecoder().decode(Recipe.self, from: legacy)
    XCTAssertEqual(recipe.owningPane, "Overview")
    for pane in ["Overview"] + Model.builtInSignals {
      recipe.pane = pane
      let restored = try JSONDecoder().decode(Recipe.self, from: Data(recipe.json.utf8))
      XCTAssertEqual(restored.owningPane, pane)
    }
  }
  func testFileMeasurementAndTruncatedTail() throws {
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    try Data("{\"elapsed\":1}\n{\"run\":{\"seconds\":3.5},\"ok\":true}\n{\"run\":".utf8).write(
      to: temp)
    XCTAssertEqual(try JSONReading.fields(JSONReading.lastObject(temp.path)), ["run.seconds": 3.5])
  }
  func testRecipeRoundTripAndMissingFile() throws {
    let r = Recipe(
      title: "Build time", sensor: .fileValue, file: "/tmp/test.json", field: "run.seconds",
      unit: "s")
    let copy = try JSONDecoder().decode(Recipe.self, from: Data(r.json.utf8))
    try copy.validate()
    try copy.validateFile()
    XCTAssertEqual(copy, r)
    XCTAssertThrowsError(try Recipe(title: "Bad", sensor: .fileValue).validateFile())
    XCTAssertThrowsError(try Recipe(title: "Missing process", sensor: .processCPU).validate())
  }
  func testSubscribedProviderWhenRequested() throws {
    guard let provider = ProcessInfo.processInfo.environment["GAUGEMAGE_TEST_PROVIDER"] else {
      throw XCTSkip("Opt-in live provider test")
    }
    let r = try Wishes.providerRecipe(
      "Show swap used as a line chart called Swap history", provider: provider)
    XCTAssertEqual(r.sensor, .swap)
    XCTAssertEqual(r.chart, "line")
  }
}
