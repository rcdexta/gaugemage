import AppKit
import SwiftUI

/// One native palette. System colors follow light, dark and Increase Contrast.
/// The user chooses only the accent that draws data series.
struct InstrumentTheme {
  /// Orange, red, pink and purple stay out of the list. They carry pressure and waiting.
  static let accents = ["System", "Blue", "Teal", "Green", "Graphite"]
  /// Waiting on you. No other state or series uses this color.
  static let waiting = Color(nsColor: .systemPurple)
  static let warning = Color(nsColor: .systemOrange)
  static let critical = Color(nsColor: .systemRed)

  /// Retired themes map to the accent closest to their old data color.
  static func accent(from stored: String?) -> String {
    switch stored {
    case "Phosphor": "Green"
    case "Cobalt": "Teal"
    case "Graphite": "Graphite"
    case let name? where accents.contains(name): name
    default: "System"
    }
  }

  static func color(_ accent: String) -> Color {
    switch accent {
    case "Blue": Color(nsColor: .systemBlue)
    case "Green": Color(nsColor: .systemGreen)
    case "Teal": Color(nsColor: .systemTeal)
    case "Graphite": Color(nsColor: .systemGray)
    default: Color(nsColor: systemAccent)
    }
  }

  /// The macOS accent, unless it lands on a reserved hue (red, orange, pink or purple).
  /// Then data draws in blue, as it does with the multicolor accent.
  private static var systemAccent: NSColor {
    NSColor(name: nil) { appearance in
      var accent = NSColor.systemBlue
      appearance.performAsCurrentDrawingAppearance {
        accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
      }
      let reserved =
        accent.saturationComponent > 0.2 && !(0.11...0.7).contains(accent.hueComponent)
      return reserved ? .systemBlue : accent
    }
  }

  let name: String
  let paper = Color(nsColor: .windowBackgroundColor)
  let well = Color(nsColor: .controlBackgroundColor)
  let ink = Color(nsColor: .labelColor)
  let muted = Color(nsColor: .secondaryLabelColor)
  let rule = Color(nsColor: .separatorColor)
  let trace: Color
  /// The second series, such as upload or GPU. It is neutral, so it never reads as pressure.
  let secondary: Color
  let design = Font.Design.default
  let radius: CGFloat = 4

  init(_ name: String, dark: Bool = false) {
    self.name = InstrumentTheme.accent(from: name)
    trace = InstrumentTheme.color(self.name)
    secondary = Color(nsColor: self.name == "Graphite" ? .systemBlue : .systemGray)
  }

  var heading: Font { .headline }
  var bodyFont: Font { .system(size: 12) }

  func drawGrid(_ ctx: GraphicsContext, _ size: CGSize) {
    var p = Path()
    for i in 0...2 {
      let y = (4 + (size.height - 9) * CGFloat(i) / 2).rounded() + 0.5
      p.move(to: CGPoint(x: 3, y: y))
      p.addLine(to: CGPoint(x: size.width - 4, y: y))
    }
    ctx.stroke(p, with: .color(rule.opacity(0.6)), lineWidth: 0.5)
  }
}

/// The accent picker, drawn like the accent swatches in System Settings.
struct AccentPicker: View {
  @Binding var accent: String
  var body: some View {
    HStack(spacing: 10) {
      ForEach(InstrumentTheme.accents, id: \.self) { name in
        Button {
          accent = name
        } label: {
          Circle()
            .fill(
              name == "System"
                ? AnyShapeStyle(
                  AngularGradient(
                    colors: [.red, .orange, .yellow, .green, .blue, .purple, .red],
                    center: .center))
                : AnyShapeStyle(InstrumentTheme.color(name))
            )
            .frame(width: 16, height: 16)
            .overlay {
              if accent == name {
                Circle().fill(.white).frame(width: 6, height: 6)
              }
            }
            .overlay(Circle().strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
            // A ring marks the choice, so it reads on the rainbow swatch too.
            .padding(3)
            .overlay {
              if accent == name { Circle().strokeBorder(Color.primary.opacity(0.55), lineWidth: 1.5) }
            }
        }
        .buttonStyle(.plain).help(name == "System" ? "Use the macOS accent color" : name)
        .accessibilityLabel(name + " accent").accessibilityAddTraits(accent == name ? .isSelected : [])
      }
      Text(accent == "System" ? "System accent" : accent).foregroundStyle(.secondary)
        .frame(minWidth: 96, alignment: .leading)
    }
  }
}
