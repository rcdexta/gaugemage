import XCTest

@testable import Gauges

final class OpenPortsTests: XCTestCase {
  private let fixture = """
    COMMAND     PID USER   FD   TYPE             DEVICE SIZE/OFF NODE NAME
    rapportd    995   rc   12u  IPv4 0x30eb84ec4fec7080      0t0  TCP *:63118 (LISTEN)
    rapportd    995   rc   13u  IPv6 0x8a7e9b39d5afa728      0t0  TCP *:63118 (LISTEN)
    node       4987   rc  142u  IPv4 0xb6a37920f55b8a6f      0t0  TCP 127.0.0.1:7265 (LISTEN)
    postgres  26564   rc    7u  IPv6 0xe8193f2010130f6e      0t0  TCP [::1]:5432 (LISTEN)
    Okta\\x20V 71373   rc   31u  IPv4  0x38db148ef7c4993      0t0  TCP 127.0.0.1:8769 (LISTEN)
    ax        64506   rc    6u  IPv4 0x6eb4bc7f34a1c01d      0t0  TCP 192.168.1.20:50997 (LISTEN)
    cupsd       512 root    5u  IPv6 0x1111111111111111      0t0  TCP [fe80::1%lo0]:631 (LISTEN)
    sshd        600 root    3u  IPv6 0x2222222222222222      0t0  TCP [::]:22 (LISTEN)
    vite        700   rc    3u  IPv6 0x3333333333333333      0t0  TCP [fe80::1%en0]:5173 (LISTEN)
    lsof: WARNING: can't stat() nfs file system /Volumes/share
    broken      abc   rc    3u  IPv4 0x4444444444444444      0t0  TCP *:80 (LISTEN)
    noport      800   rc    3u  IPv4 0x5555555555555555      0t0  TCP *:http (LISTEN)

    """

  func testParsesEveryListeningLineInOrder() {
    let found = OpenPorts.parse(fixture)
    XCTAssertEqual(
      found.map(\.process),
      ["rapportd", "rapportd", "node", "postgres", "Okta V", "ax", "cupsd", "sshd", "vite"])
    XCTAssertEqual(found.map(\.pid), [995, 995, 4987, 26564, 71373, 64506, 512, 600, 700])
    XCTAssertEqual(found.map(\.port), [63118, 63118, 7265, 5432, 8769, 50997, 631, 22, 5173])
    XCTAssertEqual(
      found.map(\.address),
      ["*", "*", "127.0.0.1", "::1", "127.0.0.1", "192.168.1.20", "fe80::1%lo0", "::", "fe80::1%en0"])
    XCTAssertEqual(
      found.map(\.exposed), [true, true, false, false, false, true, false, true, true],
      "Loopback and lo0-scoped addresses stay on this Mac. Wildcards and other addresses are exposed.")
  }

  func testEmptyOrHeaderOnlyOutputHasNoListeners() {
    XCTAssertEqual(OpenPorts.parse(""), [])
    XCTAssertEqual(OpenPorts.parse("COMMAND PID USER FD TYPE DEVICE SIZE/OFF NODE NAME\n"), [])
  }

  func testLoopbackCoversTheWhole127Block() {
    XCTAssertTrue(OpenPorts.isLoopback("127.0.0.1"))
    XCTAssertTrue(OpenPorts.isLoopback("127.45.6.7"))
    XCTAssertTrue(OpenPorts.isLoopback("::1"))
    XCTAssertTrue(OpenPorts.isLoopback("0:0:0:0:0:0:0:1"))
    XCTAssertTrue(OpenPorts.isLoopback("::ffff:127.0.0.1"))
    XCTAssertFalse(OpenPorts.isLoopback("128.0.0.1"))
    XCTAssertFalse(OpenPorts.isLoopback("*"))
    XCTAssertFalse(OpenPorts.isLoopback("::"))
    XCTAssertFalse(OpenPorts.isLoopback("0.0.0.0"))
  }

  func testDecodesLsofEscapes() {
    XCTAssertEqual(OpenPorts.unescape("Code\\x20Helper"), "Code Helper")
    XCTAssertEqual(OpenPorts.unescape("caf\\xc3\\xa9"), "café")
    XCTAssertEqual(OpenPorts.unescape("a\\tb"), "a\tb")
    XCTAssertEqual(OpenPorts.unescape("plain\\xZZ"), "plain\\xZZ", "A broken escape stays as written.")
  }

  func testListenersBelongToTheRunAboveThem() {
    let me = getpid(), parent = getppid()
    XCTAssertEqual(OpenPorts.run(of: me, among: [parent]), parent, "A run owns its whole process tree.")
    XCTAssertEqual(OpenPorts.run(of: me, among: [me]), me)
    XCTAssertNil(OpenPorts.run(of: me, among: []), "A process outside every run has no run.")
  }

  func testFirewallState() {
    XCTAssertEqual(OpenPorts.Firewall.parse("Firewall is disabled. (State = 0)\n"), .off)
    XCTAssertEqual(OpenPorts.Firewall.parse("Firewall is enabled. (State = 1)\n"), .on)
    XCTAssertEqual(
      OpenPorts.Firewall.parse("Firewall is blocking all non-essential incoming connections. (State = 2)"),
      .blockAll)
    XCTAssertNil(OpenPorts.Firewall.parse(""), "Unreadable output is missing, not off.")
  }
}
