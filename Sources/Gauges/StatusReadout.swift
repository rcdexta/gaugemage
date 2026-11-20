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
  static func cpu(_ title: String, points: [Double], perCore: Bool) -> NSImage {
    let digits = line(title, cpuFont)
    let w = max(width(line("99%", cpuFont)), width(digits))
    let chartWidth: CGFloat = perCore ? min(96, max(28, CGFloat(points.count) * 2)) : 28
    let pitch = chartWidth / CGFloat(perCore ? max(1, points.count) : 20)
    return image(chartWidth + 3 + w) { ctx in
      ctx.setFillColor(NSColor.black.withAlphaComponent(0.22).cgColor)
      ctx.fill(CGRect(x: 0, y: 4, width: chartWidth, height: 12))
      ctx.setFillColor(NSColor.black.cgColor)
      for (i, v) in points.enumerated() {
        ctx.fill(
          CGRect(
            x: CGFloat(i + (perCore ? 0 : max(0, 20 - points.count))) * pitch, y: 4,
            width: max(pitch * 0.68, 0.3), height: max(1, (min(100, max(0, v)) * 0.12).rounded())))
      }
      ctx.textPosition = CGPoint(
        x: chartWidth + 3 + w - width(digits), y: (10 - cpuFont.capHeight / 2).rounded(.down))
      CTLineDraw(digits, ctx)
    }
  }
  static func network(down: String, up: String, symbol: String?, stale: Bool) -> NSImage {
    let rows = [line("↓ " + down, rateFont), line("↑ " + up, rateFont)]
    let icon = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
    let inset: CGFloat = (icon == nil ? 0 : 15) + (stale ? 4 : 0)
    let w = max(width(line("↓ 99.9 MB/s", rateFont)), rows.map(width).max() ?? 0)
    return image(inset + w) { ctx in
      if stale { ctx.fillEllipse(in: CGRect(x: 0, y: 9, width: 2, height: 2)) }
      if let icon {
        let scale = min(12 / icon.size.width, 12 / icon.size.height)
        let size = CGSize(width: icon.size.width * scale, height: icon.size.height * scale)
        icon.draw(
          in: NSRect(
            x: stale ? 4 : 0, y: 10 - size.height / 2, width: size.width, height: size.height))
      }
      for (i, row) in rows.enumerated() {
        ctx.textPosition = CGPoint(
          x: inset, y: (15 - CGFloat(i * 10) - rateFont.capHeight / 2).rounded(.down))
        CTLineDraw(row, ctx)
      }
    }
  }
}
