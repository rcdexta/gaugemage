import SwiftUI
import SystemConfiguration

struct ProbeRoute: Equatable {
  let device: String
  let gateway: String?

  static func current() -> Self? {
    guard let state = SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv4" as CFString)
            as? [String: Any], let device = state["PrimaryInterface"] as? String
    else { return nil }
    let router = state["Router"] as? String
    var address = in_addr()
    let gateway = router.flatMap { inet_pton(AF_INET, $0, &address) == 1 ? $0 : nil }
    return Self(device: device, gateway: gateway)
  }
}

enum EchoResult: Equatable {
  case reply(Double), noReply, unavailable

  static func parse(_ text: String, status: Int32) -> Self {
    if status == 2 { return .noReply }
    guard status == 0, let range = text.range(of: "time="),
          let ms = Double(text[range.upperBound...].prefix { $0.isNumber || $0 == "." }),
          ms.isFinite, ms >= 0 else { return .unavailable }
    return .reply(ms)
  }

  var display: String {
    switch self {
    case .reply(let ms): return String(format: "%.1f ms", ms)
    case .noReply: return "No reply"
    case .unavailable: return "Unavailable"
    }
  }

  static func measure(_ target: String, via device: String) async -> Self {
    // The utility queue owns the bounded system ping, independently of UI and sampler.
    await withCheckedContinuation { continuation in
      DispatchQueue.global(qos: .utility).async {
        let ping = Process(), pipe = Pipe()
        ping.executableURL = URL(fileURLWithPath: "/sbin/ping")
        ping.arguments = ["-n", "-c", "1", "-t", "2", "-W", "1000", "-b", device, target]
        ping.environment = ["LC_ALL": "C"]
        ping.standardOutput = pipe
        ping.standardError = FileHandle.nullDevice
        do {
          try ping.run()
          let data = pipe.fileHandleForReading.readDataToEndOfFile()
          ping.waitUntilExit()
          continuation.resume(returning: parse(String(decoding: data, as: UTF8.self),
                                               status: ping.terminationStatus))
        } catch { continuation.resume(returning: .unavailable) }
      }
    }
  }
}

struct LatencyView: View {
  let device: String?, stale: Bool
  @AppStorage("networkLatencyEnabled") private var enabled = false
  @State private var gateway = "Measuring…"
  @State private var remote = "Measuring…"
  @State private var measured: Date?

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack {
        Toggle("Measure latency", isOn: $enabled)
        Spacer()
        if enabled, let measured {
          Text(timeFormat.string(from: measured)).font(.ui(.caption)).monospacedDigit()
            .foregroundStyle(.secondary).accessibilityLabel("Last measured at " + timeFormat.string(from: measured))
        }
      }
      if enabled {
        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 2) {
          GridRow { Text("Gateway"); Text("1.1.1.1") }.foregroundStyle(.secondary)
          GridRow { Text(gateway); Text(remote) }.monospacedDigit()
        }.font(.ui(.caption))
      } else {
        Text("Ping the IPv4 gateway and 1.1.1.1 while this window is open.")
          .font(.ui(.caption)).foregroundStyle(.secondary)
      }
    }.task(id: enabled && !stale ? device : nil) {
      measured = nil
      gateway = "Unavailable"
      remote = "Unavailable"
      guard enabled, !stale, let device, !device.isEmpty else { return }
      gateway = "Measuring…"
      remote = "Measuring…"
      while !Task.isCancelled {
        if let route = ProbeRoute.current(), route.device == device {
          let local = if let ip = route.gateway { await EchoResult.measure(ip, via: device).display }
                      else { "No IPv4 gateway" }
          guard !Task.isCancelled else { return }
          let outside = await EchoResult.measure("1.1.1.1", via: device)
          guard !Task.isCancelled else { return }
          if ProbeRoute.current() == route {
            gateway = local
            remote = outside.display
            measured = Date()
          } else { gateway = "Route changed"; remote = "Route changed"; measured = nil }
        } else { gateway = "No IPv4 route"; remote = "No IPv4 route"; measured = nil }
        do { try await Task.sleep(for: .seconds(15)) } catch { return }
      }
    }
  }
}
