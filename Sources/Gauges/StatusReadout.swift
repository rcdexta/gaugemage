import AppKit
import CoreText

/// Both status buttons use the same optical center, regardless of the status bar height.
enum StatusReadout {
  private static let cpuFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
  private static let rateFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold)

  private static func line(_ text: String, _ font: NSFont) -> CTLine {
    CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
  }
  private static func width(_ line: CTLine) -> CGFloat {
    ceil(CTLineGetTypographicBounds(line, nil, nil, nil))
  }
  private static func image(_ width: CGFloat, draw: @escaping (CGContext) -> Void) -> NSImage {
    let image = NSImage(size: NSSize(width: width, height: 20), flipped: false) { _ in
      guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
      ctx.textMatrix = .identity
      ctx.setFillColor(NSColor.black.cgColor)
      draw(ctx)
      return true
    }
    image.isTemplate = true
    return image
  }
  static func cpu(_ title: String, points: [Double], style: String, coreCount: Int) -> NSImage {
    let digits = line(title, cpuFont)
    let w = width(line("· 100%", cpuFont))
    let perCore = style != "History"
    let chartWidth: CGFloat =
      style == "Clusters" ? 18 : perCore ? CGFloat(coreCount) * 3 : 28
    let pitch = chartWidth / CGFloat(perCore ? max(1, points.count) : 20)
    return image(chartWidth + 3 + w) { ctx in
      ctx.setFillColor(NSColor.black.withAlphaComponent(0.22).cgColor)
      ctx.fill(CGRect(x: 0, y: 4, width: chartWidth, height: 12))
      ctx.setFillColor(NSColor.black.cgColor)
      for (i, v) in points.enumerated() {
        ctx.fill(
          CGRect(
            x: CGFloat(i + (perCore ? 0 : max(0, 20 - points.count))) * pitch, y: 4,
            width: style == "Cores" ? max(1, pitch - 1) : max(pitch * 0.68, 0.3), height: max(1, (min(100, max(0, v)) * 0.12).rounded())))
      }
      ctx.textPosition = CGPoint(
        x: chartWidth + 3 + w - width(digits), y: (10 - cpuFont.capHeight / 2).rounded(.down))
      CTLineDraw(digits, ctx)
    }
  }
  static func rate(_ value: Double?) -> String {
    guard var value, value.isFinite, value >= 0 else { return "—" }
    let units = ["B/s", "KB/s", "MB/s", "GB/s", "TB/s"]
    var index = 0
    while value >= 999.5 && index < units.count - 1 {
      value /= 1000
      index += 1
    }
    let places = index == 0 || value >= 99.95 ? 0 : value >= 9.995 ? 1 : 2
    return String(format: "%.*f %@", places, value, units[index])
  }

  static func network(down: String, up: String, symbol: String?, stale: Bool) -> NSImage {
    let unitX: CGFloat = 21 + width(line("↓", rateFont)) + width(line("0.00", rateFont))
    let icon = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
    return image(unitX + width(line("MB/s", rateFont)) + 3) { ctx in
      if stale { ctx.fillEllipse(in: CGRect(x: 0, y: 9, width: 2, height: 2)) }
      if let icon {
        let scale = min(12 / icon.size.width, 12 / icon.size.height)
        let size = CGSize(width: icon.size.width * scale, height: icon.size.height * scale)
        icon.draw(in: NSRect(x: 3, y: 10 - size.height / 2, width: size.width, height: size.height))
      }
      for (i, value) in [down, up].enumerated() {
        let parts = value.split(separator: " ", maxSplits: 1)
        let number = line(String(parts.first ?? "—"), rateFont)
        let y = (15 - CGFloat(i * 10) - rateFont.capHeight / 2).rounded(.down)
        for (x, text) in [
          (CGFloat(17), line(i == 0 ? "↓" : "↑", rateFont)),
          (unitX - 2 - width(number), number),
          (unitX, line(parts.count == 2 ? String(parts[1]) : "", rateFont)),
        ] {
          ctx.textPosition = CGPoint(x: x, y: y)
          CTLineDraw(text, ctx)
        }
      }
    }
  }
}
