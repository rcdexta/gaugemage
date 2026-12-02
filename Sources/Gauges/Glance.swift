import AppKit
import SwiftUI

private final class GlancePanel: NSPanel {
  var dismiss: (() -> Void)?
  override var canBecomeKey: Bool { true }
  override func cancelOperation(_ sender: Any?) { dismiss?() }
}

/// The menu bar glance: a compact panel in menu material, opened from a status item.
final class Glance: NSObject, NSWindowDelegate {
  private let model: Model
  private let open: (String) -> Void, settings: (String?) -> Void
  private var panel: GlancePanel?
  private var monitor: Any?
  private weak var button: NSStatusBarButton?
  private(set) var key: String?
  private var height: CGFloat = 200

  init(model: Model, open: @escaping (String) -> Void, settings: @escaping (String?) -> Void) {
    self.model = model
    self.open = open
    self.settings = settings
  }

  var isShown: Bool { panel?.isVisible == true }

  func toggle(_ key: String, from button: NSStatusBarButton) {
    if isShown && self.key == key { close() } else { show(key, from: button) }
  }

  func show(_ key: String, from button: NSStatusBarButton) {
    close()
    self.key = key
    self.button = button
    button.highlight(true)
    let panel = GlancePanel(
      contentRect: NSRect(x: 0, y: 0, width: GlanceView.width, height: height),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .popUpMenu
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.delegate = self
    panel.dismiss = { [weak self] in self?.close() }
    let effect = NSVisualEffectView()
    effect.material = .menu
    effect.state = .active
    effect.blendingMode = .behindWindow
    effect.maskImage = Self.mask(radius: 10)
    let host = NSHostingView(
      rootView: GlanceView(
        model: model, key: key,
        open: { [weak self] pane in
          self?.close()
          self?.open(pane)
        },
        settings: { [weak self] pane in
          self?.close()
          self?.settings(pane)
        },
        resized: { [weak self] h in self?.resize(h) }))
    host.translatesAutoresizingMaskIntoConstraints = false
    effect.addSubview(host)
    NSLayoutConstraint.activate([
      host.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
      host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
      host.topAnchor.constraint(equalTo: effect.topAnchor),
      host.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
    ])
    panel.contentView = effect
    self.panel = panel
    place()
    panel.makeKeyAndOrderFront(nil)
    monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
      [weak self] _ in self?.close()
    }
  }

  func close() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    button?.highlight(false)
    panel?.orderOut(nil)
    panel = nil
    key = nil
  }

  func windowDidResignKey(_ notification: Notification) {
    // A click on another status item resigns key first. Let its toggle run before closing.
    DispatchQueue.main.async { [weak self] in
      if self?.panel?.isKeyWindow == false { self?.close() }
    }
  }

  private func resize(_ h: CGFloat) {
    guard abs(h - height) > 0.5 else { return }
    height = h
    place()
  }

  /// Hang the panel from the status item, inside the screen, like a status item menu.
  private func place() {
    guard let panel, let button, let window = button.window else { return }
    let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
    let screen = window.screen ?? NSScreen.main
    let visible = screen?.visibleFrame ?? anchor
    var x = anchor.minX
    x = min(max(visible.minX + 6, x), visible.maxX - GlanceView.width - 6)
    let top = anchor.minY - 1
    panel.setFrame(
      NSRect(x: x, y: top - height, width: GlanceView.width, height: height), display: true)
  }

  private static func mask(radius r: CGFloat) -> NSImage {
    let edge = r * 2 + 1
    let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
      NSColor.black.setFill()
      NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
      return true
    }
    image.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
    image.resizingMode = .stretch
    return image
  }
}

private struct HeightKey: PreferenceKey {
  static let defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
    value = max(value, nextValue())
  }
}

struct GlanceView: View {
  static let width: CGFloat = 310
  @ObservedObject var model: Model
  let key: String
  let open: (String) -> Void, settings: (String?) -> Void, resized: (CGFloat) -> Void
  @Environment(\.colorScheme) private var scheme
  private var skin: InstrumentTheme { InstrumentTheme(model.palette, dark: scheme == .dark) }
  private var gauge: SavedGauge? { model.recipes.first { $0.id == key } }
  private var pane: String {
    gauge.map { Pane.gauge($0.id) } ?? (key == "Overview" ? model.view : key)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let r = model.latest {
        if model.stale {
          Label(
            "Recorder overdue · last sample " + timeFormat.string(from: r.date),
            systemImage: "clock.badge.exclamationmark"
          )
          .font(.caption).foregroundStyle(InstrumentTheme.warning).padding(.horizontal, 14).padding(
            .top, 10)
        }
        content(r).padding(.horizontal, 14).padding(.vertical, 10)
        if key != "Runs", let runs = r.runs, !runs.isEmpty {
          Separator()
          runSummary(runs)
        }
      } else {
        Text("Waiting for the recorder…").foregroundStyle(.secondary).padding(14)
      }
      Separator()
      VStack(spacing: 0) {
        MenuRow(title: "Open GaugeMage") { open(pane) }
        MenuRow(title: "Settings…") { settings(nil) }
        MenuRow(title: "Quit GaugeMage") { NSApp.terminate(nil) }
      }.padding(5)
    }
    .font(.system(size: 13))
    .frame(width: Self.width, alignment: .leading)
    .fixedSize(horizontal: false, vertical: true)
    .background(
      GeometryReader { Color.clear.preference(key: HeightKey.self, value: $0.size.height) }
    )
    .onPreferenceChange(HeightKey.self) { resized($0) }
  }

  // MARK: Content per status item

  @ViewBuilder private func content(_ r: Reading) -> some View {
    let timeline = Timeline(frames: model.history, end: model.chipEnd)
    switch key {
    case "CPU":
      VStack(alignment: .leading, spacing: 8) {
        header("CPU", pct(r.cpu), detail: ChipHardware.current.name)
        TrackCanvas(
          kind: .heat(
            (0..<r.cores.count).map { c in
              model.history.map { $0.cores.indices.contains(c) ? $0.cores[c] : nil }
            }, color: skin.trace),
          timeline: timeline
        ).frame(height: CGFloat(max(30, r.cores.count * 3))).background(
          skin.well, in: RoundedRectangle(cornerRadius: 4))
        HStack(spacing: 16) {
          Stat("User", pct(r.user))
          Stat("System", pct(r.system))
          Stat("Idle", pct(max(0, 100 - r.cpu)))
          Stat("GPU", pct(r.gpu))
        }
        processes(
          r.processes.sorted { $0.cpu > $1.cpu }, title: "Processes",
          value: { String(format: "%.1f%%", $0.cpu) }, runs: r.runs ?? [])
      }
    case "Memory":
      let physical = Double(ProcessInfo.processInfo.physicalMemory)
      VStack(alignment: .leading, spacing: 8) {
        header("Memory", bytes(r.memory), detail: "of " + bytes(physical))
        ProgressView(value: min(1, r.memory / max(1, physical))).tint(
          r.pressure >= 4
            ? InstrumentTheme.critical : r.pressure == 2 ? InstrumentTheme.warning : skin.trace)
        HStack(spacing: 16) {
          Stat("Pressure", pressureName(r.pressure))
          Stat("Wired", bytes(r.wired))
          Stat("Compressed", bytes(r.compressed))
          Stat("Swap", bytes(r.swap))
        }
        processes(
          r.processes.sorted { $0.resident > $1.resident }, title: "Processes",
          value: { bytes($0.resident) }, runs: r.runs ?? [])
      }
    case "Network":
      VStack(alignment: .leading, spacing: 8) {
        header(
          "Network", "↓ " + rate(r.rx),
          detail: "↑ " + rate(r.tx) + " · " + (r.routeLabel ?? r.networkLabel))
        TrackCanvas(
          kind: .mirrored(
            down: model.history.map(\.rx), up: model.history.map(\.tx), downColor: skin.trace,
            upColor: skin.secondary),
          timeline: timeline
        ).frame(height: 44).background(skin.well, in: RoundedRectangle(cornerRadius: 4))
        ForEach(r.links ?? []) { link in
          HStack {
            Text(link.transport + " (" + link.device + ")")
            Spacer()
            Text("↓ " + rate(link.down) + "  ↑ " + rate(link.up)).monospacedDigit().foregroundStyle(
              .secondary)
          }.font(.callout)
        }
        if let rows = r.traffic?.rows, !rows.isEmpty {
          SectionTitle("Processes")
          ForEach(rows.prefix(5)) { row in
            HStack {
              Text(processLabel(trafficName(row.name).name, run: row.run, runs: r.runs ?? []))
                .lineLimit(1)
              Spacer()
              Text("↓ " + rate(row.down) + "  ↑ " + rate(row.up)).monospacedDigit()
                .foregroundStyle(.secondary)
            }.font(.callout)
          }
        }
      }
    case "Disk Space":
      VStack(alignment: .leading, spacing: 8) {
        header(
          "Disk Space", bytes(r.diskFree),
          detail: "free" + (r.diskCapacity.map { " of " + bytes($0) } ?? ""))
        if let capacity = r.diskCapacity, let free = r.diskFree, capacity > 0 {
          ProgressView(value: min(1, max(0, (capacity - free) / capacity))).tint(
            free < 5e9 ? InstrumentTheme.critical : skin.trace)
        }
        HStack(spacing: 16) {
          Stat("Reads", rate(r.diskRead))
          Stat("Writes", rate(r.diskWrite))
        }
      }
    case "Runs":
      runList(r.runs ?? [])
    default:
      if let gauge {
        VStack(alignment: .leading, spacing: 8) {
          header(
            gauge.recipe.title, gauge.recipe.display(gauge.recipe.value(r)),
            detail: GaugeDetail.source(gauge.recipe))
          Trace(
            frames: model.history, recipe: gauge.recipe, cursor: nil, color: skin.trace, skin: skin,
            scrub: { _ in }
          )
          .frame(height: 48).allowsHitTesting(false)
        }
      } else {
        overview(r)
      }
    }
  }

  private func header(_ title: String, _ value: String, detail: String) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      HStack(alignment: .firstTextBaseline) {
        Text(title).font(.system(size: 13, weight: .semibold))
        Spacer()
        Text(value).font(.system(size: 17, weight: .semibold)).monospacedDigit()
      }
      Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
    }
  }

  private func processes(
    _ rows: [ProcRow], title: String, value: @escaping (ProcRow) -> String, runs: [RunReading]
  ) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      SectionTitle(title)
      ForEach(rows.prefix(5)) { p in
        HStack(spacing: 6) {
          Text(processLabel(p, runs: runs)).lineLimit(1)
          if let run = runs.first(where: { $0.pid == p.run }) {
            Text(run.project).font(.caption).foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer()
          Text(value(p)).monospacedDigit().foregroundStyle(.secondary)
        }.font(.callout)
      }
    }
  }

  private func runList(_ runs: [RunReading]) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      let active = runs.filter { $0.state == "active" }.count
      let waiting = runs.filter { $0.state == "waiting" || $0.state == "input" }.count
      header(
        "Agent Runs", "\(runs.count)",
        detail: "\(active) active" + (waiting > 0 ? " · \(waiting) waiting" : "") + " · "
          + pct(runs.reduce(0) { $0 + $1.cpu }) + " CPU")
      if runs.isEmpty {
        Text("No Claude Code or Codex sessions are running.").font(.callout).foregroundStyle(
          .secondary)
      }
      ForEach(runs.prefix(8)) { run in
        Button {
          open("Runs")
        } label: {
          HStack(spacing: 7) {
            RunGlyph(state: run.state, accent: skin.trace)
            VStack(alignment: .leading, spacing: 0) {
              Text(run.project).lineLimit(1)
              Text(run.agent + " · " + RunRow(run: run, ended: nil).status).font(.caption)
                .lineLimit(1)
                .foregroundStyle(
                  run.state == "waiting" || run.state == "input"
                    ? InstrumentTheme.waiting : .secondary)
            }
            Spacer()
            Text(String(format: "%.1f%%", run.cpu)).monospacedDigit().foregroundStyle(.secondary)
          }.font(.callout).contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
      if runs.count > 8 {
        Text("\(runs.count - 8) more in the window").font(.caption).foregroundStyle(.secondary)
      }
      if !runs.contains(where: { $0.hooked == true }) {
        Button("Turn on approval tracking…") { settings("Runs") }.buttonStyle(.link).font(.caption)
      }
    }
  }

  private func runSummary(_ runs: [RunReading]) -> some View {
    let waiting = runs.filter { $0.state == "waiting" || $0.state == "input" }
    let active = runs.filter { $0.state == "active" }.count
    return Button {
      open("Runs")
    } label: {
      HStack(spacing: 7) {
        if let first = waiting.first {
          RunGlyph(state: first.state, accent: skin.trace)
          Text(
            waiting.count == 1
              ? first.agent + " in " + first.project + " is waiting"
              : "\(waiting.count) runs are waiting for you"
          ).foregroundStyle(InstrumentTheme.waiting).lineLimit(1)
        } else {
          Image(systemName: "terminal").foregroundStyle(.secondary)
          Text("\(runs.count) agent runs · \(active) active").foregroundStyle(.secondary)
        }
        Spacer()
        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
      }.font(.callout).padding(.horizontal, 14).padding(.vertical, 8).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }

  private func overview(_ r: Reading) -> some View {
    VStack(spacing: 0) {
      ForEach(
        [
          ("CPU", pct(r.cpu)), ("Memory", bytes(r.memory)),
          ("Network", "↓ " + rate(r.rx) + "  ↑ " + rate(r.tx)),
          ("Disk Space", bytes(r.diskFree) + " free"),
        ], id: \.0
      ) { item in
        Button {
          open(item.0)
        } label: {
          HStack {
            Label(item.0, systemImage: Pane.symbols[item.0] ?? "gauge").foregroundStyle(.primary)
            Spacer()
            Text(item.1).monospacedDigit().foregroundStyle(.secondary)
          }.padding(.vertical, 4).contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
    }
  }
}

private struct SectionTitle: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View {
    Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(
      .top, 4)
  }
}

private struct Separator: View {
  var body: some View { Divider().padding(.horizontal, 10) }
}

struct RunGlyph: View {
  let state: String
  /// The chosen data accent, not the macOS accent.
  let accent: Color
  var body: some View {
    // One width for every state so the names beside it line up.
    Group {
      switch state {
      case "waiting": Image(systemName: "hand.raised.fill").foregroundStyle(InstrumentTheme.waiting)
      case "input": Image(systemName: "text.bubble.fill").foregroundStyle(InstrumentTheme.waiting)
      case "active":
        Image(systemName: "circle.fill").imageScale(.small).foregroundStyle(accent)
      default: Image(systemName: "circle").imageScale(.small).foregroundStyle(.secondary)
      }
    }.frame(width: 18)
  }
}

/// A row that highlights on hover like a menu item.
private struct MenuRow: View {
  let title: String
  let action: () -> Void
  @State private var hover = false
  var body: some View {
    Button(action: action) {
      Text(title).frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9).padding(.vertical, 3)
        .foregroundStyle(hover ? Color.white : .primary)
        .background(hover ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).onHover { hover = $0 }
  }
}
