import Foundation
import IOKit
import MacProbe
import SystemConfiguration

struct LinkReading: Codable, Identifiable {
  var id: String { device }
  let device, transport: String
  let received, sent: UInt64
  let down, up: Double?
}

struct LinkCounter {
  let device, transport: String
  let index: UInt32
  let received, sent: UInt64
}

struct LinkRates {
  private var previous = [String: LinkCounter]()
  mutating func update(_ counters: [LinkCounter], elapsed: Double) -> [LinkReading] {
    defer { previous = Dictionary(uniqueKeysWithValues: counters.map { ($0.device, $0) }) }
    return counters.map { current in
      let old = previous[current.device]
      func delta(_ value: UInt64, _ prior: UInt64?) -> Double? {
        guard elapsed > 0, elapsed < 15, old?.index == current.index, let prior, value >= prior
        else { return nil }
        return Double(value - prior) / elapsed
      }
      return LinkReading(
        device: current.device, transport: current.transport,
        received: current.received, sent: current.sent,
        down: delta(current.received, old?.received), up: delta(current.sent, old?.sent))
    }.sorted { $0.device < $1.device }
  }
}

extension Array where Element == LinkReading {
  func combined(_ key: KeyPath<Element, Double?>) -> Double? {
    let values = compactMap { $0[keyPath: key] }
    return values.isEmpty ? nil : values.reduce(0, +)
  }
}

final class NetworkLinks {
  private var hardware = [String: String]()
  private var nextDiscovery: TimeInterval = 0
  private var rates = LinkRates()

  func sample(now: TimeInterval, elapsed: Double) -> (links: [LinkReading], defaultDevice: String?)
  {
    let ipv4 = "State:/Network/Global/IPv4"
    let ipv6 = "State:/Network/Global/IPv6"
    let state =
      SCDynamicStoreCopyMultiple(
        nil, [ipv4, ipv6] as CFArray, ["State:/Network/Interface/.*/Link"] as CFArray)
      as? [String: [String: Any]]
    let defaultDevice = state.map {
      $0[ipv4]?["PrimaryInterface"] as? String ?? $0[ipv6]?["PrimaryInterface"] as? String ?? ""
    }
    if now >= nextDiscovery {
      var discovered = [String: String]()
      // Count the physical ports beneath bridges, VLANs and VPNs exactly once.
      for port in SCNetworkInterfaceCopyAll() as! [SCNetworkInterface] {
        guard let device = SCNetworkInterfaceGetBSDName(port) as String?,
          let type = SCNetworkInterfaceGetInterfaceType(port) as String?
        else { continue }
        switch type {
        case "IEEE80211": discovered[device] = "Wi-Fi"
        case "Ethernet": discovered[device] = "Ethernet"
        case "WWAN", "Modem": discovered[device] = "Cellular"
        case "FireWire", "Bluetooth": discovered[device] = type
        default: continue
        }
      }
      // Direct USB network links can exist without a configured network service.
      for path in (state ?? [:]).keys where path.hasSuffix("/Link") {
        guard let device = path.split(separator: "/").dropLast().last.map(String.init),
          discovered[device] == nil, device.hasPrefix("en"),
          device.dropFirst(2).first?.isNumber == true
        else { continue }
        let service = IOServiceGetMatchingService(
          kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, device))
        guard service != 0 else { continue }
        defer { IOObjectRelease(service) }
        guard IOObjectConformsTo(service, "IOEthernetInterface") != 0 else { continue }
        let usb =
          IORegistryEntrySearchCFProperty(
            service, kIOServicePlane, "idVendor" as CFString,
            kCFAllocatorDefault,
            IOOptionBits(kIORegistryIterateParents | kIORegistryIterateRecursively)) != nil
        discovered[device] = usb ? "USB Ethernet" : "Ethernet"
      }
      hardware = discovered
      nextDiscovery = now + 8
    }
    var current = [LinkCounter]()
    for (device, transport) in hardware {
      if state?["State:/Network/Interface/" + device + "/Link"]?["Active"] as? Bool == false {
        continue
      }
      var rx: UInt64 = 0
      var tx: UInt64 = 0
      let index = gm_network(device, &rx, &tx)
      if index > 0 {
        current.append(
          LinkCounter(
            device: device, transport: transport, index: UInt32(index),
            received: rx, sent: tx))
      }
    }
    return (rates.update(current, elapsed: elapsed), defaultDevice)
  }
}
