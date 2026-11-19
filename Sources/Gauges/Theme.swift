import SwiftUI

struct InstrumentTheme {
  static let names = ["Phosphor", "Cobalt", "Ember", "Graphite"]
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
        ? [0x1135a0, 0x0b2472, 0xf1f6ff, 0xc3d8ff, 0x72f6ff, 0xffb6e6, 0x4f70bc]
        : [0xd8e9ff, 0xefF6ff, 0x102b72, 0x365994, 0x004fa6, 0x862460, 0x93b6e6]
      design = .default
      radius = 1
    case "Ember":
      hex =
        dark
        ? [0x40232a, 0x2d191e, 0xffe8c6, 0xdfbeaa, 0xff9855, 0xffdb8f, 0x825348]
        : [0xf0d6ad, 0xffedcb, 0x42271e, 0x704737, 0x9b3615, 0x804c14, 0xc49671]
      design = .serif
      radius = 9
    case "Graphite":
      hex =
        dark
        ? [0x191919, 0x070707, 0xfafafa, 0xc4c4c4, 0xffffff, 0xbfbfbf, 0x696969]
        : [0xf6f5f1, 0xffffff, 0x101010, 0x4b4a49, 0x111111, 0x535353, 0x999995]
      design = .default
      radius = 0
    default:
      hex =
        dark
        ? [0x07160e, 0x020d06, 0xc6f8be, 0x96caa1, 0x76ff84, 0xf4d36f, 0x245e38]
        : [0xd7edcc, 0xecf9e4, 0x13351b, 0x3b6441, 0x155b27, 0x755718, 0x94b695]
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
      design: design)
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

struct ThemeTile: View {
  let skin: InstrumentTheme, selected: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(skin.name).font(skin.heading)
        Spacer()
        if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(skin.trace) }
      }
      HStack(spacing: 8) {
        if skin.name == "Ember" {
          EmberMeter(value: 48).scaleEffect(0.68).frame(width: 58, height: 30)
        }
        Text("48%").font(
          .system(
            size: skin.name == "Graphite" ? 25 : 20,
            weight: skin.name == "Graphite" ? .black : .medium, design: skin.design)
        ).monospacedDigit()
        Canvas { ctx, s in
          skin.drawGrid(ctx, s)
          let vals: [CGFloat] = [
            0.1, 0.13, 0.18, 0.12, 0.21, 0.67, 0.77, 0.55, 0.88, 0.42, 0.48, 0.48,
          ]
          var p = Path()
          for (i, v) in vals.enumerated() {
            let x = 3 + (s.width - 7) * CGFloat(i) / CGFloat(vals.count - 1)
            let y = 4 + (s.height - 9) * (1 - v)
            if skin.name == "Phosphor" {
              ctx.fill(
                Path(CGRect(x: x - 1.8, y: y, width: 3.6, height: s.height - 5 - y)),
                with: .color(skin.trace))
            } else if i == 0 {
              p.move(to: CGPoint(x: x, y: y))
            } else {
              p.addLine(to: CGPoint(x: x, y: y))
            }
          }
          ctx.stroke(p, with: .color(skin.trace), lineWidth: skin.name == "Graphite" ? 2.6 : 1.6)
        }
      }.frame(height: 34)
    }.padding(8).foregroundStyle(skin.ink).background(
      skin.paper, in: RoundedRectangle(cornerRadius: skin.radius)
    )
    .overlay(
      RoundedRectangle(cornerRadius: skin.radius).stroke(
        selected ? skin.trace : skin.rule, lineWidth: selected ? 2 : 1)
    )
    .contentShape(Rectangle()).accessibilityElement(children: .ignore).accessibilityLabel(skin.name)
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
