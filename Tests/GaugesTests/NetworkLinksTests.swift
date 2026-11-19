import XCTest

@testable import Gauges

final class NetworkLinksTests: XCTestCase {
  func testConcurrentLinksHotPlugAndCounterReset() {
    var sampler = LinkRates()
    func port(_ name: String, _ index: UInt32, _ rx: UInt64, _ tx: UInt64) -> LinkCounter {
      LinkCounter(
        device: name, transport: name == "en0" ? "Wi-Fi" : "Ethernet",
        index: index, received: rx, sent: tx)
    }
    _ = sampler.update([port("en0", 3, 100, 50)], elapsed: 2)
    var links = sampler.update([port("en0", 3, 160, 70), port("en7", 4, 10000, 5000)], elapsed: 2)
    XCTAssertEqual(links.combined(\.down), 30)
    XCTAssertNil(links.last?.down)
    links = sampler.update([port("en0", 3, 220, 100), port("en7", 4, 10140, 5050)], elapsed: 2)
    XCTAssertEqual(links.combined(\.down), 100)
    XCTAssertEqual(links.combined(\.up), 40)
    links = sampler.update([port("en7", 4, 10200, 5060)], elapsed: 2)
    XCTAssertEqual(links.map(\.transport), ["Ethernet"])
    XCTAssertEqual(links.combined(\.down), 30)
    links = sampler.update([port("en7", 4, 0, 5090)], elapsed: 2)
    XCTAssertNil(links.combined(\.down))
    XCTAssertEqual(links.combined(\.up), 15)
    XCTAssertNil(sampler.update([port("en7", 9, 20000, 9000)], elapsed: 2).combined(\.up))
    XCTAssertNil(sampler.update([], elapsed: 2).combined(\.down))
  }
}
