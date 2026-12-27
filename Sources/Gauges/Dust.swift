import AppKit
import SwiftUI

/// Dust that drifts while a wish is open, and forms the first number of the new gauge.
struct Dust: View {
  let skin: InstrumentTheme
  /// The number to form and when that started. nil while the dust drifts.
  let form: (text: String, since: Date)?
  /// The top left corner and the font of the number, the same as the text that takes over.
  let origin: CGPoint, font: NSFont
  /// The dust needs this long. Then the real text is there, and the drawing stops.
  static let duration = 1.6
  @State private var settled: Bool
  @Environment(\.accessibilityReduceMotion) private var still

  init(skin: InstrumentTheme, form: (text: String, since: Date)?, origin: CGPoint, font: NSFont) {
    (self.skin, self.form, self.origin, self.font) = (skin, form, origin, font)
    _settled = State(initialValue: form.map { Date().timeIntervalSince($0.since) > Self.duration } ?? false)
  }

  private struct Grain { let a, b, c, d: Double }
  private static let grains: [Grain] = {
    var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
    func next() -> Double {
      seed ^= seed << 13
      seed ^= seed >> 7
      seed ^= seed << 17
      return Double(seed >> 11) / Double(1 << 53)
    }
    return (0..<460).map { _ in Grain(a: next(), b: next(), c: next(), d: next()) }
  }()
  private static let loose = 150

  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 30, paused: settled || still)) { clock in
      Canvas { ctx, size in
        if !(still && form != nil) { draw(ctx, size, clock.date) }
      }
    }
    .opacity(settled ? 0 : 1)
    .task(id: form?.since) {
      settled = false
      guard let form else { return }
      try? await Task.sleep(for: .seconds(max(0, Self.duration - Date().timeIntervalSince(form.since))))
      if !Task.isCancelled { settled = true }
    }
    .accessibilityHidden(true).allowsHitTesting(false)
  }

  private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ now: Date) {
    let t = now.timeIntervalSinceReferenceDate
    let age = form.map { now.timeIntervalSince($0.since) }
    let targets = form.map { Self.points($0.text, font, Self.grains.count) } ?? []
    for (i, grain) in Self.grains.enumerated() {
      if form == nil, i >= Self.loose { break }
      // Every grain circles the middle, faster near it, like a slow whirl.
      let radius = grain.b.squareRoot()
      let angle = grain.a * 2 * .pi + t * (0.22 + 0.6 * (1 - radius))
      var x = size.width * (0.5 + 0.47 * radius * cos(angle))
      var y = size.height * (0.5 + 0.40 * radius * sin(angle)) + 3 * sin(t * 1.1 + grain.c * 6.28)
      var alpha = 0.2 + 0.6 * (0.5 + 0.5 * sin(t * (1 + grain.d * 2) + grain.c * 6.28))
      var width = 0.9 + grain.d * 1.5
      if let age, targets.indices.contains(i) {
        let part = min(1, max(0, (age - 0.35 * grain.c) / 0.75))
        let eased = part * part * (3 - 2 * part)
        x += (origin.x + targets[i].x - x) * eased
        y += (origin.y + targets[i].y - y) * eased
        alpha += (0.9 - alpha) * eased
        if i >= Self.loose { alpha *= min(1, age / 0.4) }
        // The real text takes over from here.
        alpha *= 1 - min(1, max(0, (age - 1.15) / 0.4))
        width += (1.3 - width) * eased
      }
      ctx.fill(
        Path(ellipseIn: CGRect(x: x - width / 2, y: y - width / 2, width: width, height: width)),
        with: .color((i % 4 == 0 ? skin.ink : skin.trace).opacity(alpha)))
    }
  }

  private static var last: (key: String, points: [CGPoint])?
  /// Points spread over the ink of a text, measured from its top left corner.
  static func points(_ text: String, _ font: NSFont, _ count: Int) -> [CGPoint] {
    let key = text + font.fontName + String(Double(font.pointSize))
    if let last, last.key == key { return last.points }
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
    var ascent: CGFloat = 0, descent: CGFloat = 0
    let scale = 2
    let width = Int(CTLineGetTypographicBounds(line, &ascent, &descent, nil).rounded(.up)) * scale
    let height = Int((ascent + descent).rounded(.up)) * scale
    guard width > 0, height > 0,
      let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { return [] }
    ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    ctx.setFillColor(gray: 1, alpha: 1)
    ctx.textPosition = CGPoint(x: 0, y: descent)
    ctx.setTextDrawingMode(.fill)
    let white = NSAttributedString(
      string: text, attributes: [.font: font, .foregroundColor: CGColor(gray: 1, alpha: 1)])
    CTLineDraw(CTLineCreateWithAttributedString(white), ctx)
    guard let data = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return [] }
    var ink = [CGPoint]()
    for y in 0..<height {
      for x in 0..<width where data[y * width + x] > 120 {
        ink.append(CGPoint(x: Double(x) / Double(scale), y: Double(y) / Double(scale)))
      }
    }
    guard !ink.isEmpty else { return [] }
    // An even step in a shuffled order covers every letter.
    let points = grains.prefix(count).enumerated().map { i, grain in
      ink[min(ink.count - 1, Int((Double(i) + grain.a) / Double(count) * Double(ink.count)))]
    }
    last = (key, points)
    return points
  }
}
