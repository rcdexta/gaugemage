import CryptoKit
import XCTest

@testable import Gauges

final class UpdaterTests: XCTestCase {
  func testOnlyTheReleaseKeyOpensAnUpdate() throws {
    let key = Curve25519.Signing.PrivateKey(), other = Curve25519.Signing.PrivateKey()
    let image = Data("GaugeMage disk image".utf8)
    let signature = try key.signature(for: image).base64EncodedString()
    let publicKey = key.publicKey.rawRepresentation.base64EncodedString()
    XCTAssertTrue(Updater.verify(image, signature: signature, key: publicKey))
    XCTAssertFalse(Updater.verify(image + Data([0]), signature: signature, key: publicKey), "A changed download.")
    XCTAssertFalse(
      Updater.verify(image, signature: signature, key: other.publicKey.rawRepresentation.base64EncodedString()),
      "Another key.")
    XCTAssertFalse(Updater.verify(image, signature: signature, key: nil), "A build without a key never updates.")
    XCTAssertFalse(Updater.verify(image, signature: "not base64", key: publicKey))
  }

  func testTheFeedReadsWhatSignUpdateWrites() throws {
    let json = """
      {
        "build" : 12,
        "signature" : "c2ln",
        "size" : 2306048,
        "url" : "https://gaugemage.app/GaugeMage.dmg?v=0.3.3",
        "version" : "0.3.3"
      }
      """
    let feed = try JSONDecoder().decode(Updater.Feed.self, from: Data(json.utf8))
    XCTAssertEqual(feed.build, 12)
    XCTAssertEqual(feed.url.query, "v=0.3.3")
  }

  func testTheShippedKeyIsAValidPublicKey() throws {
    let plist = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../Info.plist").standardized
    let key = try XCTUnwrap(NSDictionary(contentsOf: plist)?["GaugeMageUpdateKey"] as? String)
    XCTAssertNoThrow(try Curve25519.Signing.PublicKey(rawRepresentation: XCTUnwrap(Data(base64Encoded: key))))
  }
}
