import XCTest

@testable import Gauges

final class WishesTests: XCTestCase {
  /// A MacBook: one example is only for a Mac with a battery.
  private let charged = GrimoireTests.reading(battery: 80)
  private func idea(_ words: String) -> Recipe? { Wishes.matches(words, nil).first?.recipe }

  func testAWishInPlainWordsFindsABuiltInReading() {
    XCTAssertEqual(idea("show me my upload speed")?.sensor, .upload)
    XCTAssertEqual(idea("net upl")?.sensor, .upload)
    XCTAssertEqual(idea("how much memory is used")?.sensor, .memory)
    XCTAssertEqual(idea("how fast is my download")?.sensor, .download)
    XCTAssertEqual(idea("how much disk space is left on this mac")?.sensor, .diskFree)
    XCTAssertNil(idea("gpu temperature"), "Every telling word must match.")
    for dream in Wishes.dreams(charged) { XCTAssertNil(idea(dream), dream) }
    XCTAssertEqual(idea("ping")?.sensor, .spell)
    XCTAssertNil(idea("github stars of ghostty"))
    let texts = Wishes.ideas(nil).map(\.text)
    XCTAssertEqual(Set(texts).count, texts.count)
    for idea in Wishes.ideas(nil) { XCTAssertNoThrow(try idea.recipe.validate(), idea.text) }
  }

  func testAnAnswerBecomesARecipeWithinItsLimits() throws {
    let spell = try Wishes.recipe(from: """
      Here it is: {"title":"Ghostty stars","unit":"","symbol":"star","script":"echo 1\\n","every":1,"network":true,"reads":["~/x/"]}
      """)
    XCTAssertEqual(spell.sensor, .spell)
    XCTAssertEqual(spell.spell?.every, 15, "A spell on the network runs at most every 15 seconds.")
    XCTAssertEqual(spell.spell?.reads, ["~/x"])
    XCTAssertEqual(try Wishes.recipe(from: #"{"title":"Swap","sensor":"swap"}"#).sensor, .swap)
    for bad in [
      "no json", #"{"error":"cannot"}"#, #"{"title":"A","sensor":"fileValue"}"#, #"{"title":"A","sensor":"spell"}"#,
      #"{"title":"A","script":"  "}"#, #"{"title":"A","script":"ls","reads":["~/"]}"#,
      #"{"title":"A","script":"ls","reads":["/"]}"#, #"{"title":"A","script":"ls","reads":["/Users"]}"#,
      #"{"title":"A","script":"ls","reads":["~/../.."]}"#, #"{"title":"A","sensor":"processCPU"}"#,
    ] { XCTAssertThrowsError(try Wishes.recipe(from: bad), bad) }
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
  func testSubscribedProviderWhenRequested() async throws {
    guard let provider = ProcessInfo.processInfo.environment["GAUGEMAGE_TEST_PROVIDER"] else {
      throw XCTSkip("Opt-in live provider test")
    }
    XCTAssertEqual(try Wishes.Question(provider).ask("how much swap is in use").sensor, .swap)
    XCTAssertEqual(try Wishes.Question(provider).ask("memory traffic of the chip").sensor, .memoryBandwidth)
    for recipe in [Grimoire.energyPerToken, Grimoire.tokensPerMinute, Grimoire.context, Grimoire.cacheHits] {
      let spell = try XCTUnwrap(recipe.spell), began = Date()
      let result = await Task.detached { SpellBox.run(spell, timeout: 40) }.value
      print("READY \(recipe.title) | \(result.map(recipe.display)) | \(String(format: "%.2f", Date().timeIntervalSince(began))) s")
      XCTAssertGreaterThan(try result.get(), 0, recipe.title)
    }
    // The examples in the app must really work.
    for dream in Wishes.dreams(charged) {
      let began = Date()
      let recipe = try Wishes.Question(provider).ask(dream), spell = try XCTUnwrap(recipe.spell, dream)
      let wrote = Date().timeIntervalSince(began)
      guard spell.reads.isEmpty || !spell.network else { XCTFail("\(dream) reads files and uses the network"); continue }
      let result = await Task.detached { SpellBox.run(spell, timeout: 40) }.value
      print("WISH \(dream) | \(recipe.title) | \(recipe.symbol ?? "") | \(String(format: "%.1f", wrote)) s | every \(spell.every) | reads \(spell.reads) | \(result.map(recipe.display))\n\(spell.script)\nEND")
      XCTAssertGreaterThan(try result.get(), 0, dream)
    }
  }
}
