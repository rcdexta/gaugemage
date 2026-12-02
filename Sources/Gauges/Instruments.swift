import AppKit
import SwiftUI

enum Instrument: Equatable {
  case chip, network
  case gauge(Recipe)
  var title: String {
    switch self {
    case .chip: return ChipHardware.current.name
    case .network: return "Network throughput"
    case .gauge(let r): return r.title
    }
  }
}

struct TearOffHandle: NSViewRepresentable {
  let instrument: Instrument
  let detach: (Instrument, NSPoint?) -> Void
  final class Handle: NSButton {
    var show: ((NSPoint?) -> Void)?
    @objc func clicked() { show?(nil) }
    private var start: NSPoint?
    private var dragged = false
    override func mouseDown(with event: NSEvent) {
      start = window?.convertPoint(toScreen: event.locationInWindow)
      dragged = false
    }
    override func mouseDragged(with event: NSEvent) {
      guard let start, let point = window?.convertPoint(toScreen: event.locationInWindow) else {
        return
      }
      if hypot(point.x - start.x, point.y - start.y) >= 4 { dragged = true }
    }
    override func mouseUp(with event: NSEvent) {
      guard start != nil else { return }
      let point = window?.convertPoint(toScreen: event.locationInWindow)
      start = nil
      show?(dragged ? point : nil)
    }
  }
  func makeNSView(context: Context) -> Handle {
    let b = Handle()
    b.isBordered = false
    b.image =
      NSImage(systemSymbolName: "macwindow.badge.plus", accessibilityDescription: nil)
      ?? NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: nil)
    b.imagePosition = .imageOnly
    b.target = b
    b.action = #selector(Handle.clicked)
    return b
  }
  func updateNSView(_ b: Handle, context: Context) {
    if instrument == .chip {
      b.title = " Float CPU & GPU"
      b.imagePosition = .imageLeading
      b.bezelStyle = .rounded
      b.isBordered = true
      b.controlSize = .small
    }
    b.font = .systemFont(ofSize: 11, weight: .medium)
    b.toolTip = instrument == .chip
      ? "Click to open a floating CPU and GPU monitor, or drag to place it."
      : "Click or drag to float " + instrument.title
    b.setAccessibilityLabel(instrument == .chip ? "Float CPU and GPU" : "Float " + instrument.title)
    b.show = { point in detach(instrument, point) }
  }
}

struct FloatingInstrument: View {
  @ObservedObject var model: Model
  let instrument: Instrument
  var inspect: () -> Void = {}
  var close: (() -> Void)? = nil
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    let skin = InstrumentTheme(model.palette, dark: scheme == .dark)
    VStack(alignment: .leading, spacing: 6) {
      if let r = model.latest {
        if model.stale {
          HStack {
            Text(
              "Last sample \(max(0, Int((model.chipEnd ?? Date()).timeIntervalSince(r.date)))) s ago"
            ).bold()
            Spacer()
            Text("Values from " + timeFormat.string(from: r.date))
          }.font(.caption).monospacedDigit().padding(4).foregroundStyle(skin.paper).background(
            skin.ink)
        }
        switch instrument {
        case .chip:
          ChipView(
            frames: model.history, reading: r, skin: skin, end: model.chipEnd, stale: model.stale,
            close: close
          )
          .contextMenu { if let close { Button("Close chip meter", action: close) } }
          if !model.stale, let finding = model.chipFinding {
            HStack {
              VStack(alignment: .leading) {
                Text((skin.name == "Phosphor" ? "WARN · " : "") + finding.title).bold()
                if !finding.detail.isEmpty { Text("Top CPU · " + finding.detail).lineLimit(1) }
              }
              Spacer()
              Button("Inspect ›", action: inspect)
            }.font(.caption).padding(4).foregroundStyle(skin.paper).background(skin.ink)
          }
        case .network:
          Text("↓ " + rate(r.rx) + "    ↑ " + rate(r.tx)).monospacedDigit()
          NetworkTrace(frames: model.history, selected: r.date, skin: skin, scrub: { _ in })
            .allowsHitTesting(false)
        case .gauge(let recipe):
          Text(recipe.display(recipe.value(r))).font(skin.heading).monospacedDigit()
          Trace(
            frames: model.history, recipe: recipe, cursor: nil, color: skin.trace, skin: skin,
            scrub: { _ in }
          )
          .frame(height: 52).allowsHitTesting(false)
        }
      } else {
        Text("Waiting for recorder…")
      }
    }.padding(.horizontal, instrument == .chip ? 8 : 9).padding(
      .vertical, instrument == .chip ? 7 : 9
    ).frame(width: instrument == .chip ? 360 : 290, alignment: .leading)
      .font(.system(size: 12, design: skin.design)).foregroundStyle(skin.ink).background(skin.paper)
  }
}

private final class MeterPanel: NSPanel {
  override var canBecomeKey: Bool { true }
}

final class InstrumentWindows: NSObject, NSWindowDelegate {
  private let model: Model
  private var meters: [(Instrument, NSPanel)] = []
  private let inspect: () -> Void
  init(model: Model, inspect: @escaping () -> Void = {}) {
    self.model = model
    self.inspect = inspect
  }

  func show(_ instrument: Instrument, at point: NSPoint?) {
    let panel: NSPanel
    if let existing = meters.first(where: { $0.0 == instrument }) {
      panel = existing.1
    } else {
      panel = MeterPanel(
        contentRect: .zero, styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
        backing: .buffered, defer: false)
      if instrument == .chip {
        panel.styleMask = [.borderless, .closable, .nonactivatingPanel]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
      }
      panel.title = instrument.title
      let host = NSHostingController(
        rootView: FloatingInstrument(
          model: model, instrument: instrument, inspect: inspect,
          close: { [weak panel] in panel?.close() }
        )
        .clipShape(RoundedRectangle(cornerRadius: instrument == .chip ? 8 : 0)))
      host.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
      panel.contentViewController = host
      panel.setContentSize(host.view.fittingSize)
      panel.level = .floating
      panel.hidesOnDeactivate = false
      panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
      panel.isReleasedWhenClosed = false
      panel.delegate = self
      panel.isMovableByWindowBackground = true
      panel.center()
      if let last = meters.last?.1 {
        panel.cascadeTopLeft(from: NSPoint(x: last.frame.minX, y: last.frame.maxY))
      }
      meters.append((instrument, panel))
    }
    if let point {
      panel.setFrameTopLeftPoint(NSPoint(x: point.x - 25, y: point.y + 10))
    }
    if let screen = NSScreen.screens.first(where: {
      $0.frame.contains(point ?? NSEvent.mouseLocation)
    }) {
      panel.setFrame(panel.constrainFrameRect(panel.frame, to: screen), display: false)
    }
    panel.orderFrontRegardless()
    snap(panel)
  }

  func windowWillClose(_ notification: Notification) {
    guard let panel = notification.object as? NSPanel else { return }
    NSObject.cancelPreviousPerformRequests(
      withTarget: self, selector: #selector(snap), object: panel)
    meters.removeAll { $0.1 === panel }
  }

  func windowDidMove(_ notification: Notification) {
    guard let panel = notification.object as? NSPanel else { return }
    NSObject.cancelPreviousPerformRequests(
      withTarget: self, selector: #selector(snap), object: panel)
    perform(#selector(snap), with: panel, afterDelay: 0.15)
  }

  @objc private func snap(_ panel: NSPanel) {
    guard panel.isVisible else { return }
    if NSEvent.pressedMouseButtons != 0 {
      perform(#selector(snap), with: panel, afterDelay: 0.15)
      return
    }
    let f = panel.frame
    var nearest: (distance: CGFloat, point: NSPoint)?
    func candidate(_ dx: CGFloat, _ dy: CGFloat) {
      let d = hypot(dx, dy)
      if d <= 12 && d < (nearest?.distance ?? .infinity) {
        nearest = (d, NSPoint(x: f.minX + dx, y: f.minY + dy))
      }
    }
    for (_, peer) in meters where peer !== panel && peer.isVisible {
      let p = peer.frame
      if f.maxY > p.minY && f.minY < p.maxY {
        let dy = abs(p.maxY - f.maxY) < 6 ? p.maxY - f.maxY : 0
        candidate(p.maxX - f.minX, dy)
        candidate(p.minX - f.maxX, dy)
      }
      if f.maxX > p.minX && f.minX < p.maxX {
        let dx = abs(p.minX - f.minX) < 6 ? p.minX - f.minX : 0
        candidate(dx, p.maxY - f.minY)
        candidate(dx, p.minY - f.maxY)
      }
    }
    if let nearest, nearest.distance > 0 { panel.setFrameOrigin(nearest.point) }
  }
}
