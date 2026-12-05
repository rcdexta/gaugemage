import XCTest

@testable import Gauges

final class ToolTests: XCTestCase {
  /// Tool.run asserts that it is off the main thread, where XCTest runs.
  private func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 5) -> Result<Tool.Output, Tool.Failure> {
    var result: Result<Tool.Output, Tool.Failure>!
    let done = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      result = Tool.run(path, arguments, timeout: timeout)
      done.signal()
    }
    done.wait()
    return result
  }

  func testReturnsStatusAndOutput() {
    XCTAssertEqual(run("/bin/echo", ["ok"]), .success(Tool.Output(status: 0, text: "ok\n")))
    XCTAssertEqual(
      run("/usr/bin/false", []), .success(Tool.Output(status: 1, text: "")),
      "A nonzero exit is still a result, because some tools use it to mean nothing found.")
  }

  func testFailuresAreValues() {
    XCTAssertEqual(run("/nonexistent/tool", []), .failure(Tool.Failure(reason: "tool could not start")))
    XCTAssertEqual(run("/bin/sleep", ["5"], timeout: 0.3), .failure(Tool.Failure(reason: "sleep timed out")))
  }
}

final class TrafficFailureTests: XCTestCase {
  func testAFailedNettopIsReportedNotSilent() {
    let sampler = TrafficSampler(nettop: "/nonexistent/nettop")
    let reported = expectation(description: "failure reported")
    DispatchQueue.global().async {
      for _ in 0..<50 where sampler.failure() == nil { Thread.sleep(forTimeInterval: 0.05) }
      reported.fulfill()
    }
    wait(for: [reported], timeout: 5)
    XCTAssertEqual(sampler.failure(), "nettop could not start")
    XCTAssertNil(sampler.latest(), "No sample is invented when nettop fails.")
  }
}
