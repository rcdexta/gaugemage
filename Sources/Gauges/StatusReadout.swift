import AppKit
import CoreText

/// Both status buttons use the same optical center, regardless of the status bar height.
enum StatusReadout {
  private static let cpuFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
  private static let rateFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold)

  /// The space between a chart or a symbol and its number.
  private static let markGap: CGFloat = 4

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
    // The number starts right after the chart. The room is for two digits, so only 100% or an overdue
    // recorder widens the item.
    let w = max(width(line("00%", cpuFont)), width(digits))
    let perCore = style != "History"
    let chartWidth: CGFloat =
      style == "Clusters" ? 18 : perCore ? CGFloat(coreCount) * 3 : 28
    let pitch = chartWidth / CGFloat(perCore ? max(1, points.count) : 20)
    return image(chartWidth + markGap + w) { ctx in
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
        x: chartWidth + markGap, y: (10 - cpuFont.capHeight / 2).rounded(.down))
      CTLineDraw(digits, ctx)
    }
  }
  private static let textFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

  /// An SF Symbol and a short text, the way a menu bar item shows a title beside its image.
  /// With a tint the symbol keeps that color, and the text draws in the menu bar's label color.
  static func symbolText(_ symbol: String?, _ text: String, tint: NSColor? = nil) -> NSImage {
    let plain = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
    let icon = tint.flatMap { plain?.withSymbolConfiguration(.init(paletteColors: [$0])) } ?? plain
    // The symbol's own width, so a narrow bolt sits as close to its number as a wide memory chip.
    let scale = icon.map { min(15 / $0.size.width, 15 / $0.size.height) } ?? 0
    let iconSize = icon.map { CGSize(width: $0.size.width * scale, height: $0.size.height * scale) } ?? .zero
    let iconWidth = ceil(iconSize.width)
    // A symbol image has about a point of empty edge.
    let gap: CGFloat = icon != nil && !text.isEmpty ? markGap - 1 : 0
    let label = line(text, textFont)
    let image = NSImage(
      size: NSSize(width: max(1, iconWidth + gap + (text.isEmpty ? 0 : width(label))), height: 20),
      flipped: false
    ) { _ in
      guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
      if let icon {
        icon.draw(in: NSRect(origin: CGPoint(x: 0, y: 10 - iconSize.height / 2), size: iconSize))
      }
      if !text.isEmpty {
        ctx.textMatrix = .identity
        ctx.setFillColor((tint == nil ? NSColor.black : NSColor.labelColor).cgColor)
        ctx.textPosition = CGPoint(x: iconWidth + gap, y: (10 - textFont.capHeight / 2).rounded(.down))
        CTLineDraw(label, ctx)
      }
      return true
    }
    image.isTemplate = tint == nil
    return image
  }

  /// Every readout side by side in one image, for one menu bar item, so nothing can sit between
  /// them. Returns each readout's horizontal span, for mapping clicks.
  static func combined(_ parts: [NSImage], gap: CGFloat = 10) -> (
    image: NSImage, spans: [ClosedRange<CGFloat>]
  ) {
    var x: CGFloat = 0
    var spans = [ClosedRange<CGFloat>]()
    for (i, part) in parts.enumerated() {
      if i > 0 { x += gap }
      spans.append(x...(x + part.size.width))
      x += part.size.width
    }
    // A tinted readout makes the whole image full color. Template
    // readouts then draw in the menu bar's label color.
    let template = parts.allSatisfy(\.isTemplate)
    let image = NSImage(size: NSSize(width: max(1, x), height: 20), flipped: false) { _ in
      for (part, span) in zip(parts, spans) {
        let rect = NSRect(x: span.lowerBound, y: 0, width: part.size.width, height: 20)
        if template || !part.isTemplate {
          part.draw(in: rect)
        } else {
          NSImage(size: part.size, flipped: false) { bounds in
            part.draw(in: bounds)
            NSColor.labelColor.set()
            bounds.fill(using: .sourceAtop)
            return true
          }.draw(in: rect)
        }
      }
      return true
    }
    image.isTemplate = template
    return (image, spans)
  }

  /// The readout at an offset in the combined image. A click in a gap belongs to the nearest one.
  static func index(at x: CGFloat, in spans: [ClosedRange<CGFloat>]) -> Int {
    func distance(_ r: ClosedRange<CGFloat>) -> CGFloat { max(r.lowerBound - x, x - r.upperBound, 0) }
    return spans.indices.min { distance(spans[$0]) < distance(spans[$1]) } ?? 0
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
