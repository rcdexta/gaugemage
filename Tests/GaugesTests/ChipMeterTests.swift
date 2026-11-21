import XCTest

@testable import Gauges

final class ChipMeterTests: XCTestCase {
  private func sample(_ second: Int, load: Double = 100) -> Reading {
    Reading(
      date: Date(timeIntervalSinceReferenceDate: Double(second)), session: session,
      cpu: load, user: load, system: 0, cores: [load], processes: [], processCPU: [:],
      memory: 0, wired: 0, compressed: 0, swap: 0, pressure: 0, thermal: 0,
      interface: "", received: nil, sent: nil, rx: nil, tx: nil, diskFree: nil,
      diskRead: nil, diskWrite: nil, gpu: nil, battery: nil)
  }
  private let session = UUID()

  func testMissingSamplesKeepTheirColumnsDuringOutageAndRecovery() {
    var frames = stride(from: 0, through: 60, by: 2).map { sample($0, load: 0) }
    let stale = ChipMinute(frames: frames, end: sample(74).date)
    XCTAssertTrue(stale.slots.suffix(7).allSatisfy { $0 == nil })
    XCTAssertEqual(stale.slots[22]?.cores, [0])
    frames.append(sample(76))
    let resumed = ChipMinute(frames: frames, end: sample(76).date)
    XCTAssertEqual(resumed.missingSeconds, 14)
    XCTAssertTrue(resumed.slots[22..<29].allSatisfy { $0 == nil })
    XCTAssertEqual(resumed.slots[29]?.cores, [100])
    XCTAssertNil(resumed.saturated)
  }

  func testFindingRequiresThirtySecondsOfContinuousCoreSamples() {
    let frames = stride(from: 0, through: 28, by: 2).map { sample($0) }
    XCTAssertNil(ChipMinute(frames: Array(frames.dropLast()), end: frames[13].date).saturated)
    XCTAssertEqual(ChipMinute(frames: frames, end: frames[14].date).saturated?.seconds, 30)
    var withGap = frames
    withGap.remove(at: 7)
    XCTAssertNil(ChipMinute(frames: withGap, end: frames[14].date).saturated)
  }

  func testMenuItemWidthsStayFixedAsDigitsUnitsAndRoutesChange() {
    for style in ["Clusters", "Cores", "History"] {
      func width(_ label: String, _ values: [Double]) -> CGFloat {
        StatusReadout.cpu(label, points: values, style: style, coreCount: 16).size.width
      }
      XCTAssertEqual(width("9%", [9]), width("· 100%", [100]))
      XCTAssertEqual(width("…", []), width("100%", [100]))
    }
    let idle = StatusReadout.network(down: "840 B/s", up: "—", symbol: nil, stale: true)
    let busy = StatusReadout.network(
      down: "12.4 MB/s", up: "312 KB/s", symbol: "wifi", stale: false)
    XCTAssertEqual(idle.size, busy.size)
    XCTAssertEqual(StatusReadout.rate(999_000), "999 KB/s")
    XCTAssertEqual(StatusReadout.rate(999_999), "1.00 MB/s")
    XCTAssertEqual(StatusReadout.rate(nil), "—")
  }

  func testShortRowHostsOneGPUAcrossTopologies() {
    for counts in [[4, 6, 6], [4, 4, 6, 6, 6, 6], [16], [6, 6], [5], []] {
      var start = 0
      let banks = counts.map { count in
        defer { start += count }
        return CoreBank(title: "Cluster", channel: nil, ids: Array(start..<(start + count)))
      }
      let rows = ChipLayout(banks).rows
      XCTAssertEqual(rows.flatMap(\.ids), Array(0..<start))
      XCTAssertTrue(rows.allSatisfy { $0.ids.count <= 6 })
      XCTAssertEqual(rows.filter(\.gpu).count, 1)
      XCTAssertEqual(rows.firstIndex(where: \.gpu), rows.firstIndex { $0.ids.count <= 4 })
    }
  }
}
