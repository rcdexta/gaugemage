import AppKit
import SwiftUI

/// One native palette. System colors follow light, dark and Increase Contrast.
/// The user chooses only the accent that draws data series.
struct InstrumentTheme {
  /// Orange, red, pink and purple stay out of the list, so no accent reads as pressure.
  static let accents = ["System", "Blue", "Teal", "Green", "Graphite"]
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
  /// Work on the efficiency cores, in the power flow. Teal stands in when the accent is green.
  let efficiency: Color
  /// The second series, such as upload or GPU. It is neutral, so it never reads as pressure.
  let secondary: Color
  let design = Font.Design.default
  let radius: CGFloat = 4

  init(_ name: String, dark: Bool = false) {
    self.name = InstrumentTheme.accent(from: name)
    trace = InstrumentTheme.color(self.name)
    efficiency = Color(nsColor: self.name == "Green" ? .systemTeal : .systemGreen)
    secondary = Color(nsColor: self.name == "Graphite" ? .systemBlue : .systemGray)
  }

  var heading: Font { .ui(.headline) }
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

/// GaugeMage's typeface: STK Bureau Sans, or the system font when the Typeface default is "System".
/// The menu bar readout and monospaced text keep the system font. A change takes effect at the next launch.
enum Typeface {
  static let isBureau = UserDefaults.standard.string(forKey: "Typeface") != "System"

  /// Bureau Sans has Book, Medium and Bold, so semibold and heavier use Bold.
  static func face(_ weight: Font.Weight) -> String {
    switch weight {
    case .medium: "STKBureauSans-Medium"
    case .semibold, .bold, .heavy, .black: "STKBureauSans-Bold"
    default: "STKBureauSans-Book"
    }
  }

  /// Registers the bundled fonts for this process. A debug build without a bundle reads them from the repo.
  static func register() {
    guard isBureau else { return }
    var folder = Bundle.main.resourceURL?.appendingPathComponent("Fonts")
    #if DEBUG
      if !FileManager.default.fileExists(atPath: folder?.path ?? "") {
        folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
          .appendingPathComponent("../../Resources/Fonts").standardized
      }
    #endif
    guard let folder, let files = try? FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: nil)
    else { return }
    CTFontManagerRegisterFontURLs(files.filter { $0.pathExtension == "ttf" } as CFArray, .process, true, nil)
  }
}

extension Font {
  /// Text at a fixed size in GaugeMage's typeface.
  static func ui(size: CGFloat, weight: Weight = .regular) -> Font {
    Typeface.isBureau
      ? .custom(Typeface.face(weight), fixedSize: size) : .system(size: size, weight: weight)
  }

  /// Text in a system text style, at that style's macOS size in GaugeMage's typeface.
  static func ui(_ style: TextStyle, weight: Weight? = nil) -> Font {
    guard Typeface.isBureau else { return weight.map { .system(style).weight($0) } ?? .system(style) }
    let size: CGFloat =
      switch style {
      case .caption, .caption2, .footnote: 10
      case .subheadline: 11
      case .callout: 12
      case .title3: 15
      case .title2: 17
      case .title: 22
      case .largeTitle: 26
      default: 13
      }
    return .custom(Typeface.face(weight ?? (style == .headline ? .bold : .regular)), fixedSize: size)
  }
}
