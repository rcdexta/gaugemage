import XCTest

@testable import Gauges

final class MenuBarTests: XCTestCase {
  /// Every point of the menu bar item opens a readout, so a click in a gap goes to the nearest one.
  func testAClickOpensTheReadoutUnderThePointer() {
    let spans: [ClosedRange<CGFloat>] = [0...96, 106...180, 190...240]
    func hit(_ x: CGFloat) -> Int { StatusReadout.index(at: x, in: spans) }
    XCTAssertEqual([0, 50, 96].map(hit), [0, 0, 0])
    XCTAssertEqual([106, 150, 180].map(hit), [1, 1, 1])
    XCTAssertEqual([99, 103, 184, 187].map(hit), [0, 1, 1, 2])
    XCTAssertEqual([-6, 300].map(hit), [0, 2])
  }

  func testANewInstallShowsCPUAndNetworkAndTheUserAddsTheRest() {
    let saved = UserDefaults.standard.object(forKey: "pins")
    UserDefaults.standard.removeObject(forKey: "pins")
    defer { UserDefaults.standard.set(saved, forKey: "pins") }
    let model = Model()
    XCTAssertEqual(model.pins, ["CPU", "Network"])
    model.pin("Power", true)
    XCTAssertEqual(model.pins, ["CPU", "Network", "Power"])
    model.pin("CPU", false)
    XCTAssertEqual(Model().pins, ["Network", "Power"])
  }
}
