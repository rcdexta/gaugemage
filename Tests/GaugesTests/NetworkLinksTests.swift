import XCTest

@testable import Gauges

final class NetworkLinksTests: XCTestCase {
  func testMenuFollowsRecordedRouteWhileWiFiCarriesMoreTraffic() throws {
    let fixture = """
      {"date":0,"session":"00000000-0000-0000-0000-000000000000","cpu":0,"user":0,"system":0,
      "cores":[],"processes":[],"processCPU":{},"memory":0,"wired":0,"compressed":0,"swap":0,
      "pressure":0,"thermal":0,"interface":"en0 + en13",
      "links":[{"device":"en0","transport":"Wi-Fi","received":0,"sent":0,"down":10000,"up":50},
      {"device":"en13","transport":"Ethernet","received":0,"sent":0,"down":0,"up":0}]}
      """
    var reading = try JSONDecoder().decode(Reading.self, from: Data(fixture.utf8))
    XCTAssertNil(reading.routeLabel)
    reading.defaultDevice = "en13"
    XCTAssertEqual(reading.networkSymbol, "cable.connector.horizontal")
    XCTAssertEqual(reading.routeLabel, "Ethernet (en13)")
    reading.defaultDevice = "en0"
    XCTAssertEqual(reading.networkSymbol, "wifi")
    reading.defaultDevice = "utun3"
    XCTAssertEqual(reading.networkSymbol, "network")
    reading.defaultDevice = ""
    XCTAssertNil(reading.networkSymbol)
  }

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
