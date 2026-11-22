import Darwin
import XCTest

@testable import Gauges

final class FolderUsageTests: XCTestCase {
  func testRanksAllocatedSpaceAndIgnoresLinksToOtherTrees() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: root) }
    var expected = [String: Int64]()
    for i in 1...7 {
      let directory = root.appendingPathComponent("folder-\(i)")
      try fm.createDirectory(at: directory, withIntermediateDirectories: false)
      let file = directory.appendingPathComponent("data")
      try Data(repeating: 62, count: i * 65536).write(to: file)
      var stats = stat()
      XCTAssertEqual(lstat(file.path, &stats), 0)
      let fileBytes = stats.st_blocks * 512
      try fm.linkItem(at: file, to: directory.appendingPathComponent("second-name"))
      XCTAssertEqual(lstat(directory.path, &stats), 0)
      expected[directory.lastPathComponent] = fileBytes + stats.st_blocks * 512
    }
    let sparse = root.appendingPathComponent("folder-1/hole")
    XCTAssertTrue(fm.createFile(atPath: sparse.path, contents: nil))
    XCTAssertEqual(truncate(sparse.path, 100_000_000), 0)
    try fm.createSymbolicLink(at: root.appendingPathComponent("alias"), withDestinationURL: root)
    let result = try FolderScanner.scan(root) { _ in }
    XCTAssertEqual(
      result.largest.map(\.name), ["folder-7", "folder-6", "folder-5", "folder-4", "folder-3"])
    for row in result.largest { XCTAssertEqual(row.allocated, expected[row.name]) }
    XCTAssertEqual(result.skipped, 0)
  }
}
