import Foundation
import SwiftUI

struct TrafficRow: Codable, Identifiable {
  let name: String, down: Double, up: Double
  /// The agent run whose process tree owns this process.
  var run: Int32? = nil
  var id: String { name }
}
struct TrafficSample: Codable {
  let date: Date
  var rows: [TrafficRow]
}

// nettop is a slower, independent source. CPU and interface counters never wait for it.
final class TrafficSampler {
  private let lock = NSLock(), queue = DispatchQueue(label: "GaugeMage.traffic", qos: .utility)
  private var cached: TrafficSample?, previous = [String: (Double, Double)](), previousTime = Date()
  private var timer: DispatchSourceTimer?
  init() {
    let t = DispatchSource.makeTimerSource(queue: queue)
    t.schedule(deadline: .now(), repeating: 8, leeway: .milliseconds(500))
    t.setEventHandler { [weak self] in self?.collect() }
    t.resume()
    timer = t
  }
  func latest() -> TrafficSample? {
    lock.lock()
    defer { lock.unlock() }
    return cached
  }
  private func collect() {
    let p = Process()
    let pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
    p.arguments = ["-P", "-L", "1", "-x", "-n", "-t", "external", "-J", "bytes_in,bytes_out"]
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return }
    let timeout = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 4, execute: timeout)
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    timeout.cancel()
    guard p.terminationStatus == 0 else { return }
    let now = Date()
    let dt = now.timeIntervalSince(previousTime)
    var next = [String: (Double, Double)]()
    var rows = [TrafficRow]()
    for line in String(decoding: data, as: UTF8.self).split(separator: "\n").dropFirst() {
      let fields = line.split(separator: ",", omittingEmptySubsequences: false)
      guard fields.count >= 3, let rx = Double(fields[fields.count - 3]),
        let tx = Double(fields[fields.count - 2])
      else { continue }
      let name = fields.dropLast(3).joined(separator: ",")
      next[name] = (rx, tx)
      if let prev = previous[name], rx >= prev.0, tx >= prev.1, dt > 0, dt < 20 {
        rows.append(TrafficRow(name: name, down: (rx - prev.0) / dt, up: (tx - prev.1) / dt))
      }
    }
    if !previous.isEmpty && !next.isEmpty {
      let top = rows.sorted { $0.down + $0.up > $1.down + $1.up }.prefix(8)
      lock.lock()
      cached = TrafficSample(date: now, rows: Array(top))
      lock.unlock()
    }
    previousTime = now
    previous = next
  }
}
struct NetworkTrace: View {
  let frames: [Reading], selected: Date, skin: InstrumentTheme
  let scrub: (Date) -> Void
  var body: some View {
    // One scale for both directions, so equal bar heights mean equal rates.
    let peak = max(1, frames.compactMap(\.rx).max() ?? 1, frames.compactMap(\.tx).max() ?? 1)
    return HStack(alignment: .top, spacing: 4) {
      VStack(spacing: 2) {
      GeometryReader { geo in
        Canvas { ctx, size in
          guard let first = frames.first, let final = frames.last else { return }
          let span = max(1, final.date.timeIntervalSince(first.date))
          let middle = size.height / 2
          let width = max(1, min(5, size.width / CGFloat(max(1, frames.count)) - 0.5))
          skin.drawGrid(ctx, size)
          for f in frames {
            let x = (size.width - width) * f.date.timeIntervalSince(first.date) / span
            if let d = f.rx {
              let h = middle * d / peak
              ctx.fill(
                Path(CGRect(x: x, y: middle - h, width: width, height: h)), with: .color(skin.trace)
              )
            }
            if let u = f.tx {
              ctx.fill(
                Path(CGRect(x: x, y: middle, width: width, height: middle * u / peak)),
                with: .color(skin.secondary))
            }
          }
          let cx = (size.width - width) * selected.timeIntervalSince(first.date) / span
          var mark = Path()
          mark.move(to: CGPoint(x: cx, y: 0))
          mark.addLine(to: CGPoint(x: cx, y: size.height))
          ctx.stroke(mark, with: .color(skin.ink), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
        }.contentShape(Rectangle()).gesture(
          DragGesture(minimumDistance: 0).onChanged { e in
            guard let first = frames.first, let last = frames.last else { return }
            let time = first.date.addingTimeInterval(
              last.date.timeIntervalSince(first.date)
                * min(1, max(0, e.location.x / max(1, geo.size.width))))
            if let sample = frames.min(by: {
              abs($0.date.timeIntervalSince(time)) < abs($1.date.timeIntervalSince(time))
            }) {
              scrub(sample.date)
            }
          })
      }.frame(height: 95)
      SpanCaption(from: frames.first?.date, to: frames.last?.date, skin: skin)
      }
      VStack(alignment: .trailing) {
        Text("↓ " + rate(peak))
        Spacer()
        Text("0")
        Spacer()
        Text("↑ " + rate(peak))
      }.font(.ui(.caption2)).foregroundStyle(skin.muted).frame(height: 95)
    }.accessibilityElement(children: .ignore).accessibilityLabel(
      "Network history. Download above zero, upload below, on one scale.")
  }
}
