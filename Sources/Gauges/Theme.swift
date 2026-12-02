import SwiftUI

struct InstrumentTheme {
  static let names = ["Graphite", "Phosphor", "Cobalt", "Ember"]
  let name: String
  let paper, well, ink, muted, trace, secondary, rule: Color
  let design: Font.Design
  let radius: CGFloat
  init(_ name: String, dark: Bool) {
    self.name = name
    let hex: [Int]
    switch name {
    case "Cobalt":
      hex =
        dark
        ? [0x162d4b, 0x0c1f37, 0xe5effa, 0xadc4df, 0x66dcff, 0xf2b4d3, 0x3c5978]
        : [0xe1ecf7, 0xf4f8fc, 0x15335a, 0x405f80, 0x07599b, 0x83305c, 0x9bb3c8]
      design = .default
      radius = 1
    case "Ember":
      hex =
        dark
        ? [0x291e19, 0x1d1512, 0xffe8bf, 0xd8b89c, 0xff935c, 0xffcd78, 0x63493b]
        : [0xfcf6e9, 0xf2e5cd, 0x2a1d14, 0x6b5544, 0xae431a, 0x6e3a1c, 0xc9b38e]
      design = .serif
      radius = 9
    case "Graphite":
      hex =
        dark
        ? [0x121212, 0x000000, 0xf2f2ef, 0xa2a29d, 0xededEa, 0xededEa, 0x34342f]
        : [0xf6f5f1, 0xffffff, 0x101010, 0x4b4a49, 0x111111, 0x535353, 0x999995]
      design = .default
      radius = 0
    default:
      hex =
        dark
        ? [0x0c1710, 0x060d08, 0xc8ecd0, 0x94b79d, 0x7aef90, 0xffbe66, 0x324c39]
        : [0xe0eadc, 0xf0f5eb, 0x16391f, 0x405e45, 0x205e32, 0x775115, 0x9eaf9b]
      design = .monospaced
      radius = 2
    }
    let colors = hex.map { v in
      Color(
        .sRGB, red: Double(v >> 16) / 255, green: Double((v >> 8) & 255) / 255,
        blue: Double(v & 255) / 255)
    }
    paper = colors[0]
    well = colors[1]
    ink = colors[2]
    muted = colors[3]
    trace = colors[4]
    secondary = colors[5]
    rule = colors[6]
  }
  var heading: Font {
    .system(
      size: name == "Ember" ? 17 : 15, weight: name == "Graphite" ? .black : .semibold,
      design: design).width(name == "Cobalt" ? .condensed : .standard)
  }
  var bodyFont: Font {
    .system(size: 12, design: name == "Phosphor" ? .monospaced : .default)
  }
  var mastheadPaper: Color {
    switch name {
    case "Graphite": ink
    case "Cobalt": Color(red: 0.08, green: 0.20, blue: 0.36)
    default: well
    }
  }
  var mastheadInk: Color {
    switch name {
    case "Graphite": paper
    case "Cobalt": .white
    default: ink
    }
  }
  func drawGrid(_ ctx: GraphicsContext, _ size: CGSize) {
    var p = Path()
    let rows = name == "Phosphor" ? 6 : name == "Cobalt" ? 4 : 2
    for i in 0...rows {
      let y = 4 + (size.height - 9) * CGFloat(i) / CGFloat(rows)
      p.move(to: CGPoint(x: 3, y: y))
      p.addLine(to: CGPoint(x: size.width - 4, y: y))
    }
    if name == "Cobalt" {
      for i in 0...12 {
        let x = 3 + (size.width - 7) * CGFloat(i) / 12
        p.move(to: CGPoint(x: x, y: 4))
        p.addLine(to: CGPoint(x: x, y: size.height - 5))
      }
    }
    ctx.stroke(
      p, with: .color(rule.opacity(name == "Phosphor" ? 0.55 : 0.7)),
      style: StrokeStyle(
        lineWidth: name == "Graphite" ? 0.85 : 0.6, dash: name == "Ember" ? [1, 3] : []))
  }
}

struct TableHeading: ViewModifier {
  let skin: InstrumentTheme
  func body(content: Content) -> some View {
    content.font(.system(size: 11, weight: .semibold, design: skin.design))
      .foregroundStyle(skin.ink).frame(maxWidth: .infinity, alignment: .leading)
      .padding(.vertical, 3).background(skin.well)
      .overlay(alignment: .bottom) {
        Rectangle().fill(skin.rule).frame(height: skin.name == "Graphite" ? 1.5 : 0.5)
      }
  }
}

/// Each meter uses the same linear scale as the numeric reading beside it.
struct LoadScale: View {
  let value: Double?, skin: InstrumentTheme
  var gpu = false
  var body: some View {
    Canvas { ctx, size in
      guard let value else { return }
      let color = gpu ? skin.secondary : skin.trace
      let x = size.width * min(100, max(0, value)) / 100
      let ruler = skin.name == "Ember" || skin.name == "Cobalt"
      let height: CGFloat = ruler ? 1 : 6
      let y = (size.height - height) / 2
      ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: height)), with: .color(skin.rule))
      if skin.name != "Ember" {
        ctx.fill(Path(CGRect(x: 0, y: y, width: x, height: height)), with: .color(color))
      }
      let divisions = skin.name == "Phosphor" ? 20 : skin.name == "Ember" ? 10 : 4
      for i in 1..<divisions {
        let pos = (size.width * CGFloat(i) / CGFloat(divisions)).rounded()
        let tick: CGFloat = ruler ? (i * 2 == divisions ? 7 : 3) : height
        ctx.fill(
          Path(CGRect(x: pos, y: (size.height - tick) / 2, width: 1, height: tick)),
          with: .color(ruler ? skin.muted : skin.paper))
      }
      if ruler {
        let marker = CGRect(
          x: max(0, min(size.width - 2, x - 1)), y: 0, width: 2, height: size.height)
        ctx.fill(Path(marker), with: .color(color))
      }
    }.frame(height: 9).accessibilityHidden(true)
  }
}

struct ThemeTile: View {
  let skin: InstrumentTheme, selected: Bool, model: Model
  var body: some View {
    Group {
      if let r = model.latest {
        ChipView(
          frames: model.history, reading: r, skin: skin, end: model.chipEnd,
          stale: model.stale, mini: true, selected: selected)
      } else {
        VStack(alignment: .leading) {
          Text(skin.name).font(skin.heading)
          Text("Waiting for recorder…").font(.caption)
        }
      }
    }.frame(maxWidth: .infinity, minHeight: 60).padding(5)
      .foregroundStyle(skin.ink).background(skin.paper)
      .overlay(
        RoundedRectangle(cornerRadius: 3).strokeBorder(
          selected ? skin.ink : skin.rule, lineWidth: selected ? 2 : 1)
      )
      .accessibilityElement(children: .ignore).accessibilityLabel(skin.name)
      .accessibilityValue(selected ? "Selected" : "")
  }
}

// Printed scale, range and needle share the same linear mapping as the digital readout.
struct EmberMeter: View {
  let value: Double
  var body: some View {
    Canvas { ctx, s in
      let w = s.width
      let h = s.height
      let origin = CGPoint(x: w / 2, y: h * 1.24)
      let radius = h * 1.03
      func tip(_ n: Double, _ r: Double) -> CGPoint {
        let a = (-138 + 96 * n / 100) * Double.pi / 180
        return CGPoint(x: origin.x + cos(a) * r, y: origin.y + sin(a) * r)
      }
      let dark = Color(red: 0.22, green: 0.12, blue: 0.07)
      let red = Color(red: 0.64, green: 0.16, blue: 0.08)
      for i in 0...20 {
        let n = Double(i) * 5
        var tick = Path()
        tick.move(to: tip(n, radius))
        tick.addLine(to: tip(n, radius - (i % 5 == 0 ? 5 : 2)))
        ctx.stroke(tick, with: .color(i >= 17 ? red : dark), lineWidth: i % 5 == 0 ? 1.3 : 0.8)
      }
      for v in [0, 50, 100] {
        ctx.draw(
          Text(String(v)).font(.system(size: 7, weight: .bold, design: .serif)).foregroundStyle(
            dark), at: tip(Double(v), radius + 6))
      }
      var needle = Path()
      needle.move(to: origin)
      needle.addLine(to: tip(min(100, max(0, value)), radius - 1))
      ctx.stroke(needle, with: .color(red), lineWidth: 1.8)
    }.frame(width: 87, height: 44).background(
      Color(red: 0.96, green: 0.84, blue: 0.62), in: RoundedRectangle(cornerRadius: 4)
    )
    .accessibilityHidden(true)
  }
}
