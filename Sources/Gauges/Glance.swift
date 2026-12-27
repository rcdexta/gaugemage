import AppKit
import SwiftUI

private final class GlancePanel: NSPanel {
  var dismiss: (() -> Void)?
  override var canBecomeKey: Bool { true }
  override func cancelOperation(_ sender: Any?) { dismiss?() }
}

/// The highlight behind the open readout. Clicks pass through it to the button.
private final class ReadoutMarker: NSView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func draw(_ dirtyRect: NSRect) {
    NSColor.labelColor.withAlphaComponent(0.15).setFill()
    let radius = bounds.height / 2
    NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
  }
}

/// The menu bar glance: a compact panel in menu material, opened from a status item.
final class Glance: NSObject, NSWindowDelegate {
  private let model: Model
  private let open: (String?) -> Void, settings: (String?) -> Void, float: (Recipe) -> Void
  private var panel: GlancePanel?
  private var monitor: Any?
  /// The bottom left corner of the clicked readout on its display. The panel hangs from it.
  private var anchor = NSPoint.zero
  private let marker = ReadoutMarker()
  /// A press on the menu bar takes the focus, which closes the panel just before the click arrives.
  private var closed: (key: String, date: Date)?
  private(set) var key: String?
  private var height: CGFloat = 200

  init(
    model: Model, open: @escaping (String?) -> Void, settings: @escaping (String?) -> Void,
    float: @escaping (Recipe) -> Void
  ) {
    self.model = model
    self.open = open
    self.settings = settings
    self.float = float
  }

  var isShown: Bool { panel?.isVisible == true }

  /// The first click on a readout opens its panel, and the second click closes it.
  func toggle(_ key: String, from button: NSStatusBarButton, readout: NSRect, under point: NSPoint) {
    let open = isShown ? self.key : closed.flatMap { Date().timeIntervalSince($0.date) < 0.4 ? $0.key : nil }
    close()
    closed = nil
    guard open != key else { return }
    anchor = point
    mark(readout, in: button)
    show(key)
  }

  /// Opens the wish tab, or closes it again.
  func wish(under point: NSPoint) {
    let open = isShown && key == GlanceView.wish
    close()
    guard !open else { return }
    anchor = point
    show(GlanceView.wish)
  }

  /// Marks the open readout in the menu bar. The system highlight would cover all of them.
  func mark(_ readout: NSRect, in button: NSStatusBarButton) {
    marker.frame = readout.insetBy(dx: -5, dy: 0)
    if marker.superview !== button { button.addSubview(marker) }
  }
  func unmark() { marker.removeFromSuperview() }

  private func show(_ key: String) {
    self.key = key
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
        float: { [weak self] recipe in
          self?.close()
          self?.float(recipe)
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
    unmark()
    if let key {
      closed = (key, Date())
      model.wish.finish()
    }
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

  /// Hang the panel from the clicked readout, inside the screen, like a status item menu.
  private func place() {
    guard let panel else { return }
    let screen = NSScreen.screens.first { NSPointInRect(anchor, $0.frame) } ?? NSScreen.main
    let visible = screen?.visibleFrame ?? NSRect(origin: anchor, size: .zero)
    let x = min(max(visible.minX + 6, anchor.x), visible.maxX - GlanceView.width - 6)
    panel.setFrame(
      NSRect(x: x, y: anchor.y - height, width: GlanceView.width, height: height), display: true)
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
  static let width: CGFloat = 400
  /// The key of the wish tab. It sits beside the signals.
  static let wish = "Wish"
  @ObservedObject var model: Model
  @ObservedObject private var updater = Updater.shared
  let key: String
  let open: (String?) -> Void, settings: (String?) -> Void, float: (Recipe) -> Void, resized: (CGFloat) -> Void
  @Environment(\.colorScheme) private var scheme
  /// The tab picked in this panel. Until then the panel shows the clicked item's own category.
  @State private var picked: String?
  private var skin: InstrumentTheme { InstrumentTheme(model.palette, dark: scheme == .dark) }
  private var current: String {
    picked
      ?? (key == "Overview"
        ? (Model.builtInSignals.contains(model.view) ? model.view : "CPU") : key)
  }
  private var gauge: SavedGauge? { model.recipes.first { $0.id == current } }
  private var pane: String? { current == Self.wish ? nil : gauge.map { Pane.gauge($0.id) } ?? current }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let r = model.latest {
        tabs(r).padding(.horizontal, 6).padding(.top, 6).padding(.bottom, 5)
        Separator()
        if model.stale {
          Label(
            "Recorder overdue · last sample " + timeFormat.string(from: r.date),
            systemImage: "clock.badge.exclamationmark"
          )
          .font(.ui(.caption)).foregroundStyle(InstrumentTheme.warning).padding(.horizontal, 14).padding(
            .top, 10)
        }
        content(r).padding(.horizontal, 14).padding(.vertical, 10)
      } else {
        Text("Waiting for the recorder…").foregroundStyle(.secondary).padding(14)
      }
      Separator()
      VStack(spacing: 0) {
        if let ready = updater.ready {
          MenuRow(title: "Install GaugeMage \(ready) and Restart") { updater.install(relaunch: true) }
        }
        if current != Self.wish, !model.pins.contains(current) {
          MenuRow(title: "Show " + model.title(current) + " in Menu Bar") { model.pin(current, true) }
        }
        MenuRow(title: "Open GaugeMage") { open(pane) }
        MenuRow(title: "Settings…") { settings(nil) }
        MenuRow(title: "Quit GaugeMage") { NSApp.terminate(nil) }
      }.padding(5)
    }
    .font(.ui(size: 13))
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
    switch current {
    case "Power":
      if let power = r.power {
        let rows = FlowRow.rows(r, history: model.history, limit: 6)
        let flow = PowerFlow(
          rows: rows, reading: r, scale: FlowScale(rows, at: r.date, history: model.history), skin: skin,
          compact: true, live: !model.stale, move: model.setEfficiency)
        VStack(alignment: .leading, spacing: 8) {
          header(
            "Power", watts(power.mac ?? power.measured),
            detail: power.mac == nil
              ? "CPU and GPU"
              : "whole Mac · " + watts(power.measured) + " of it in the CPU and GPU")
          flow.frame(height: CGFloat(rows.count) * 34)
          FlowKey(dotValue: flow.dotValue)
          Divider()
          MoveBar(model: model, reading: r, skin: skin)
          Divider()
          well(.stacked(Layers.power(model.history, skin), ceiling: Layers.powerCeiling(model.history)), timeline, height: 40)
            .accessibilityLabel("Power by kind of core, last 15 minutes")
          span(timeline, keys: Layers.powerKeys(skin))
        }
      } else {
        Text("Measuring power…").font(.ui(.callout)).foregroundStyle(.secondary)
      }
    case "CPU":
      VStack(alignment: .leading, spacing: 8) {
        // The split folds into the header line. Thermal state shows only when it is raised.
        header(
          "CPU", pct(r.cpu),
          detail: "User " + pct(r.user) + " · System " + pct(r.system)
            + (r.thermal >= 2 ? " · Thermal " + thermalName(r.thermal) : ""),
          tint: r.thermal >= 3
            ? InstrumentTheme.critical : r.thermal == 2 ? InstrumentTheme.warning : nil)
        let banks = ChipHardware.current.groups(for: r.cores.count)
        stylePicker("CPU")
        cpuGraph(r, timeline, CoreBank.clusters(banks))
        // Where the load is: one row of cluster loads, with the busiest core under it.
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 16) {
            ForEach(banks.filter { $0.channel != nil }, id: \.title) { bank in
              Stat(
                bank.title, (bank.load(r).map { String(format: "%.0f%%", $0) } ?? "—") + " · " + bank.clock(r)
              )
              // At full load three of these fill the row, so they shrink a little rather than wrap.
              .lineLimit(1).minimumScaleFactor(0.8)
              .help("Average load, and " + CoreBank.clockHelp.prefix(1).lowercased() + CoreBank.clockHelp.dropFirst())
            }
          }
          // The busiest core, then the GPU, its own chip, set apart by a rule.
          HStack(spacing: 16) {
            if let hot = r.cores.indices.max(by: { r.cores[$0] < r.cores[$1] }),
              let bank = banks.first(where: { $0.ids.contains(hot) })
            {
              Stat(
                "Busiest core",
                bank.title + " · " + String(format: "%02d", hot) + " · "
                  + String(format: "%.0f%%", r.cores[hot]))
            }
            Divider().frame(height: 26)
            Stat("GPU", pct(r.gpu))
          }
        }
        let groups = ProcessGroup.groups(r).sorted { $0.cpu > $1.cpu }
        groupList(
          groups, title: "Apps and agents, share of the whole Mac",
          value: { String(format: "%.1f%%", $0.cpu) },
          other: (
            "Others, system and short-lived",
            pct(max(0, r.cpu - groups.prefix(5).reduce(0) { $0 + $1.cpu })),
            "CPU no listed app or agent accounts for: smaller apps, kernel work, and processes that started and ended between samples"
          ))
      }
    case "Memory":
      let physical = Double(ProcessInfo.processInfo.physicalMemory)
      VStack(alignment: .leading, spacing: 8) {
        let tint =
          r.pressure >= 4
          ? InstrumentTheme.critical : r.pressure == 2 ? InstrumentTheme.warning : nil
        header("Memory", bytes(r.memory), detail: "used of " + bytes(physical))
        stylePicker("Memory")
        memoryGraph(r, timeline, physical: physical, tint: tint)
        HStack(spacing: 16) {
          Stat(
            "Pressure",
            pressureName(r.pressure) + (r.pressurePercent.map { " · " + whole($0) } ?? "")
          ).foregroundStyle(tint ?? .primary)
          Stat("Active", bytes(r.memory - r.wired - r.compressed))
          Stat("Wired", bytes(r.wired))
          Stat("Compressed", bytes(r.compressed))
        }
        HStack(spacing: 16) {
          Stat("Available", bytes(max(0, physical - r.memory)))
          Stat("Swap used", bytes(r.swap))
          Stat(
            "Swap-outs", r.swapOutPagesPerSecond.map { String(format: "%.0f pages/s", $0) } ?? "—")
        }
        let groups = ProcessGroup.groups(r).sorted { $0.resident > $1.resident }
        groupList(
          groups, title: "Apps and agents", value: { bytes($0.resident) },
          other: (
            "Other apps",
            bytes(max(0, r.memory - r.wired - r.compressed - groups.prefix(5).reduce(0) { $0 + $1.resident })),
            "Active memory of apps and agents not listed. Wired and compressed memory are in the stats above."
          ))
      }
    case "Network":
      let style = model.panelStyle("Network")
      VStack(alignment: .leading, spacing: 8) {
        header(
          "Network", "↓ " + rate(r.rx),
          detail: "↑ " + rate(r.tx) + " · all links · default route " + (r.routeLabel ?? r.networkLabel))
        stylePicker("Network")
        networkGraph(r, timeline)
        let recent = model.history.filter { $0.date >= timeline.start }
        HStack(spacing: 16) {
          Stat("Received", bytes(r.received))
          Stat("Sent", bytes(r.sent))
          Stat("Peak ↓", rate(recent.compactMap(\.rx).max())).help("Highest in the last 15 minutes")
          Stat("Peak ↑", rate(recent.compactMap(\.tx).max())).help("Highest in the last 15 minutes")
        }
        trafficLists(r, style)
        ListeningPorts(runs: r.runs ?? [])
      }
    case "Disk Space":
      VStack(alignment: .leading, spacing: 8) {
        // "free" sits on the number, so it never reads like the used memory beside it.
        header(
          "Disk Space", bytes(r.diskFree) + " free",
          detail: (r.diskCapacity.map { "of " + bytes($0) } ?? "")
            + (Self.startupVolume.map { " on " + $0 } ?? ""))
        // The capacity bar sits under its number, with what it shows. Folders draws a fuller one.
        if model.panelStyle("Disk Space") != "Folders", let capacity = r.diskCapacity,
          let free = r.diskFree, capacity > 0
        {
          VStack(alignment: .leading, spacing: 3) {
            ProgressView(value: min(1, max(0, (capacity - free) / capacity))).tint(
              free < 5e9 ? InstrumentTheme.critical : skin.trace)
            HStack {
              Text(bytes(capacity - free) + " used")
              Spacer()
              Text(whole((capacity - free) / capacity * 100) + " full")
            }.font(.ui(.caption)).monospacedDigit().foregroundStyle(.secondary)
          }
        }
        stylePicker("Disk Space")
        if let free = r.diskFree, free < 5e9 {
          Label(
            "Less than 5 GB left on the startup disk", systemImage: "exclamationmark.triangle.fill"
          )
          .font(.ui(.callout)).foregroundStyle(InstrumentTheme.critical)
        }
        diskGraph(r, timeline)
        HStack(spacing: 16) {
          Stat("Reads", rate(r.diskRead))
          Stat("Writes", rate(r.diskWrite))
        }
      }
    case "Agents":
      runList(r.runs ?? [], timeline)
    case Self.wish:
      WishView(model: model, skin: skin, show: open, float: float)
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
      }
    }
  }

  // MARK: Graph styles

  /// A segmented control that picks this tab's graph style. Each tab keeps its own choice.
  private func stylePicker(_ signal: String) -> some View {
    Picker(
      "Graph style",
      selection: Binding(
        get: { model.panelStyle(signal) }, set: { model.panelStyles[signal] = $0 })
    ) {
      ForEach(GraphStyle.options[signal] ?? [], id: \.tag) { Text($0.title).tag($0.tag) }
    }.pickerStyle(.segmented).labelsHidden().controlSize(.small)
  }

  /// The chart height every style of a tab shares, so switching never moves the rows below.
  /// A style without a time caption adds the caption's 14 pt to its own height.
  private static let graphHeight: CGFloat = 56

  private func whole(_ v: Double?) -> String { v.map { String(format: "%.0f%%", $0) } ?? "—" }

  private func span(_ timeline: Timeline, keys: [LegendItem] = [], leading: CGFloat = 0)
    -> some View
  {
    SpanCaption(from: timeline.start, to: timeline.end, skin: skin)
      .overlay {
        HStack(spacing: 8) { ForEach(keys.indices, id: \.self) { LegendKey(item: keys[$0]) } }
          .font(.ui(size: 9)).foregroundStyle(skin.muted)
      }
      .padding(.leading, leading).padding(.top, -5)
  }

  /// The Network tab's link rows and process rows, under Down and Up headings.
  @ViewBuilder private func trafficLists(_ r: Reading, _ style: String) -> some View {
    // The Links and Processes graphs already list these rows.
    let links: [LinkReading] = style == "Links" ? [] : r.links ?? []
    if !links.isEmpty { rateHeading("Links") }
    ForEach(links) { link in
      HStack {
        Text(link.transport + " (" + link.device + ")")
        Spacer()
        rates(link.down, link.up)
      }.font(.ui(.callout))
    }
    if style != "Processes", let failure = r.trafficFailure {
      Text("Processes").font(.ui(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 4)
      Text("Per-process traffic unavailable: " + failure).font(.ui(.callout)).foregroundStyle(.secondary)
    } else if style != "Processes", let sample = r.traffic, !sample.rows.isEmpty {
      let shown = Array(sample.rows.prefix(5))
      rateHeading("Processes at " + timeFormat.string(from: sample.date))
      ForEach(shown) { row in
        HStack(spacing: 6) {
          let label = processLabel(trafficName(row.name).name, run: row.run, runs: r.runs ?? [])
          // Names give way before rates, so a rate never wraps.
          Text(label).lineLimit(1).truncationMode(.middle).layoutPriority(1)
          // Agent processes carry their project, so sessions of one agent stay apart.
          if let run = (r.runs ?? []).first(where: { $0.pid == row.run }), run.project != label {
            Text(run.project).font(.ui(.caption)).foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer()
          rates(row.down, row.up)
        }.font(.ui(.callout))
      }
      // Against the total recorded when the processes were measured, so both sides match.
      let then = model.history.last { $0.date <= sample.date } ?? r
      HStack {
        Text("Everything else").foregroundStyle(.secondary)
        Spacer()
        rates(
          max(0, (then.rx ?? 0) - shown.reduce(0) { $0 + $1.down }),
          max(0, (then.tx ?? 0) - shown.reduce(0) { $0 + $1.up }))
      }.font(.ui(.callout))
        .help("Traffic of unlisted processes and the system when the processes were measured")
      // That moment's own total, so the list adds up on screen.
      HStack {
        Text("Total")
        Spacer()
        rates(then.rx ?? 0, then.tx ?? 0)
      }.font(.ui(.callout, weight: .medium))
    }
  }

  /// Download and upload in two right-aligned columns, so rows compare at a glance.
  private func rates(_ down: Double?, _ up: Double?) -> some View {
    HStack(spacing: 8) {
      Text(rate(down)).frame(width: 82, alignment: .trailing)
      Text(rate(up)).frame(width: 74, alignment: .trailing)
    }.monospacedDigit().foregroundStyle(.secondary).lineLimit(1).fixedSize()
  }

  /// A list heading with Down and Up over the rate columns, so the rows need no arrows.
  private func rateHeading(_ title: String) -> some View {
    HStack(spacing: 8) {
      Text(title)
      Spacer()
      Text("Down").frame(width: 82, alignment: .trailing)
      Text("Up").frame(width: 74, alignment: .trailing)
    }.font(.ui(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 4)
  }

  /// The scale of each half of a mirrored chart, at the oldest edge so the newest samples stay clear.
  private func scale(_ top: String, _ bottom: String) -> some View {
    VStack(alignment: .leading) {
      Text(top)
      Spacer()
      Text(bottom)
    }.font(.ui(size: 9)).monospacedDigit().foregroundStyle(skin.muted)
      .padding(.horizontal, 4).padding(.vertical, 2)
      .frame(maxWidth: .infinity, alignment: .leading).allowsHitTesting(false)
  }

  /// Rows that pair a label and value with a small history, like the window's tracks.
  @ViewBuilder private func rowsGraph(
    _ rows: [GraphRow], _ timeline: Timeline, height: CGFloat, keys: [LegendItem] = []
  ) -> some View {
    let gap: CGFloat = 6
    let count = CGFloat(max(1, rows.count))
    let rowHeight = (height - gap * (count - 1)) / count
    VStack(alignment: .leading, spacing: gap) {
      ForEach(rows.indices, id: \.self) { i in
        let row = rows[i]
        HStack(spacing: 8) {
          // One line, so three rows still fit the shared height.
          HStack(spacing: 4) {
            Text(row.title).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 2)
            Text(row.value).fontWeight(.medium).monospacedDigit()
              .foregroundStyle(row.tint ?? .primary)
          }.font(.ui(.caption)).frame(width: 112)
          well(row.kind, timeline, height: rowHeight)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.title + ", " + row.value + " now, last 15 minutes")
      }
    }
    span(timeline, keys: keys, leading: 120)
  }

  @ViewBuilder private func cpuGraph(_ r: Reading, _ timeline: Timeline, _ banks: [CoreBank])
    -> some View
  {
    let heat = max(30, HeatLayout.height(r.cores.count))
    let height = heat + 38
    switch model.panelStyle("CPU") {
    case "Cores":
      CoreTiles(frames: model.history, reading: r, banks: banks, skin: skin).frame(height: height + 14)
    case "Clusters":
      rowsGraph(
        banks.map { bank in
          GraphRow(
            title: bank.title, value: whole(bank.load(r)),
            kind: .series(model.history.map { bank.load($0) }, ceiling: 100, color: skin.trace))
        }, timeline, height: height)
    case "Split":
      well(.stacked(Layers.cpu(model.history, skin), ceiling: 100), timeline, height: height)
        .accessibilityLabel("User and system load, last 15 minutes")
      span(timeline, keys: [LegendItem("User", skin.trace), LegendItem("System", skin.trace.opacity(0.5))])
    default:
      TrackCanvas(
        kind: .heat(
          (0..<r.cores.count).map { c in
            model.history.map { $0.cores.indices.contains(c) ? $0.cores[c] : nil }
          }, color: skin.trace, groups: HeatGroup.banks(r.cores.count)),
        timeline: timeline
      ).frame(height: heat).background(skin.well, in: RoundedRectangle(cornerRadius: 4))
      well(.series(model.history.map(\.cpu), ceiling: 100, color: skin.trace), timeline)
      span(timeline, keys: LegendItem.heat(skin.trace))
    }
  }

  @ViewBuilder private func memoryGraph(
    _ r: Reading, _ timeline: Timeline, physical: Double, tint: Color?
  ) -> some View {
    let frames = model.history
    let height = Self.graphHeight
    switch model.panelStyle("Memory") {
    case "Pressure":
      // Activity Monitor's pressure graph: each sample's pressure, colored by its level.
      well(
        .levels(
          frames.map(\.pressurePercent),
          levels: frames.map { $0.pressure >= 4 ? 2 : $0.pressure == 2 ? 1 : 0 }, ceiling: 100,
          color: skin.trace), timeline, height: height
      ).accessibilityLabel("Memory pressure, last 15 minutes")
      span(
        timeline,
        keys: [
          LegendItem("Normal", skin.trace), LegendItem("Warning", InstrumentTheme.warning),
          LegendItem("Critical", InstrumentTheme.critical),
        ])
    case "Composition":
      well(.stacked(Layers.memory(frames, skin), ceiling: physical), timeline, height: height)
        .accessibilityLabel("Active, wired and compressed memory, last 15 minutes")
      span(timeline, keys: Layers.memoryKeys(skin))
    case "Swap":
      let swap = frames.map(\.swap)
      let outs = frames.map(\.swapOutPagesPerSecond)
      rowsGraph(
        [
          GraphRow(
            title: "Swap used", value: bytes(r.swap),
            kind: .series(swap, ceiling: max(1, swap.max() ?? 1), color: skin.trace)),
          GraphRow(
            title: "Swap-outs",
            value: r.swapOutPagesPerSecond.map { String(format: "%.0f/s", $0) } ?? "—",
            kind: .series(
              outs, ceiling: max(1, outs.compactMap { $0 }.max() ?? 1), color: skin.secondary)),
        ], timeline, height: height)
    default:
      // The trace shares the bar's scale, so its last point is the fill a bar would show.
      well(.series(frames.map(\.memory), ceiling: physical, color: tint ?? skin.trace), timeline,
        height: height)
      span(timeline)
    }
  }

  @ViewBuilder private func networkGraph(_ r: Reading, _ timeline: Timeline) -> some View {
    let frames = model.history
    let height = Self.graphHeight
    let keys = [LegendItem("Download", skin.trace), LegendItem("Upload", skin.secondary)]
    switch model.panelStyle("Network") {
    case "Links":
      let links = Array((r.links ?? []).prefix(3))
      if links.isEmpty {
        Text("No active links").font(.ui(.callout)).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, minHeight: height + 14)
      } else {
        // Two links of one kind add their device names, so the rows stay apart.
        let shared = Set(
          Dictionary(grouping: links, by: \.transport).filter { $0.value.count > 1 }.keys)
        rowsGraph(
          links.map { link in
            let samples = frames.map { f in f.links?.first { $0.device == link.device } }
            return GraphRow(
              title: shared.contains(link.transport)
                ? link.transport + " " + link.device : link.transport,
              value: "↓ " + rate(link.down),
              kind: .mirrored(
                down: samples.map { $0?.down }, up: samples.map { $0?.up },
                downColor: skin.trace, upColor: skin.secondary))
          }, timeline, height: height, keys: keys)
      }
    case "Processes":
      if let failure = r.trafficFailure {
        Text("Per-process traffic unavailable: " + failure).font(.ui(.callout)).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, minHeight: height + 14, maxHeight: height + 14)
      } else {
        TrafficBars(
          rows: (r.traffic?.rows ?? []).sorted { $0.down + $0.up > $1.down + $1.up },
          runs: r.runs ?? [], skin: skin
        ).frame(height: height + 14, alignment: .top)
      }
    default:
      well(
        .mirrored(
          down: frames.map(\.rx), up: frames.map(\.tx), downColor: skin.trace,
          upColor: skin.secondary, independent: true), timeline, height: height
      ).overlay {
        scale("↓ " + rate(peak(frames.map(\.rx))), "↑ " + rate(peak(frames.map(\.tx))))
      }
      span(timeline, keys: keys)
    }
  }

  @ViewBuilder private func diskGraph(_ r: Reading, _ timeline: Timeline) -> some View {
    let frames = model.history
    let height = Self.graphHeight
    switch model.panelStyle("Disk Space") {
    case "Split":
      let reads = frames.map(\.diskRead)
      let writes = frames.map(\.diskWrite)
      rowsGraph(
        [
          GraphRow(
            title: "Reads", value: rate(r.diskRead),
            kind: .series(
              reads, ceiling: max(1, reads.compactMap { $0 }.max() ?? 1), color: skin.trace)),
          GraphRow(
            title: "Writes", value: rate(r.diskWrite),
            kind: .series(
              writes, ceiling: max(1, writes.compactMap { $0 }.max() ?? 1), color: skin.secondary)),
        ], timeline, height: height)
    case "Folders":
      VStack(alignment: .leading, spacing: 6) {
        if let capacity = r.diskCapacity, let free = r.diskFree, capacity > 0 {
          let report = model.folderUsage.displayed
          StackBar(
            parts: StackBar.disk(
              capacity: capacity, free: free, folders: report?.largest ?? [], color: skin.trace))
          if report == nil {
            Button("Scan folders in the window to split the used space") { open("Disk Space") }
              .buttonStyle(.link).font(.ui(.caption))
          }
        } else {
          Text("Disk capacity unavailable").font(.ui(.callout)).foregroundStyle(.secondary)
        }
      }.frame(height: height + 40, alignment: .top)
    default:
      well(
        .mirrored(
          down: frames.map(\.diskRead), up: frames.map(\.diskWrite), downColor: skin.trace,
          upColor: skin.secondary, independent: true), timeline, height: height
      ).overlay {
        scale("Reads " + rate(peak(frames.map(\.diskRead))), "Writes " + rate(peak(frames.map(\.diskWrite))))
      }
      span(timeline, keys: [LegendItem("Reads", skin.trace), LegendItem("Writes", skin.secondary)])
    }
  }

  /// One lane per run: its CPU.
  @ViewBuilder private func runTimeline(_ runs: [RunReading], _ timeline: Timeline) -> some View {
    let shown = Array(runs.prefix(6))
    let lanes = shown.map { run in (run, model.history.map { f in f.runs?.first { $0.id == run.id } }) }
    let ceiling = max(1, lanes.flatMap { $0.1.compactMap { $0?.cpu } }.max() ?? 1)
    rowsGraph(
      lanes.map { run, samples in
        GraphRow(
          title: run.project, value: pct(run.cpu),
          kind: .series(samples.map { $0?.cpu }, ceiling: ceiling, color: skin.trace))
      }, timeline, height: CGFloat(shown.count) * 22 + CGFloat(max(0, shown.count - 1)) * 6)
  }

  /// The startup volume, which is the disk the free space figures describe.
  private static let startupVolume = try? URL(fileURLWithPath: "/").resourceValues(
    forKeys: [.volumeNameKey]
  ).volumeName

  // MARK: Category tabs

  /// Every category stays in view with its live value, so the panel switches without the window.
  private func tabs(_ r: Reading) -> some View {
    TabRow(spacing: 2) {
      ForEach(Model.builtInSignals, id: \.self) { signal in
        let value = tabValue(signal, r)
        GlanceTab(
          title: signal == "Disk Space" ? "Disk" : signal, value: value.text,
          widest: Self.widestTabValue[signal] ?? "", symbol: value.symbol, tint: value.tint,
          selected: current == signal
        ) { picked = signal }
      }
      GlanceTab(
        title: Self.wish, value: "", widest: "", symbol: "wand.and.sparkles", tint: skin.trace,
        selected: current == Self.wish
      ) { picked = Self.wish }
    }
    // A track behind the row makes the tabs read as one control, like Activity Monitor's.
    .padding(2)
    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
  }

  /// The widest value each tab can show, so its width holds still as the numbers change.
  private static let widestTabValue = [
    "Power": "99 W", "Agents": "99", "CPU": "100%", "Memory": "99.9 GB", "Network": "↓ 99.9 MB/s",
    "Disk Space": "99.9 GB free",
  ]

  private func tabValue(_ signal: String, _ r: Reading) -> (
    text: String, symbol: String?, tint: Color?
  ) {
    switch signal {
    case "Agents":
      let runs = r.runs ?? []
      return ("\(runs.count)", nil, nil)
    case "Power":
      return (watts(r.power.map { $0.mac ?? $0.measured }), nil, nil)
    case "CPU":
      return (String(format: "%.0f%%", r.cpu), nil, nil)
    case "Memory":
      return (
        bytes(r.memory), nil,
        r.pressure >= 4 ? InstrumentTheme.critical : r.pressure == 2 ? InstrumentTheme.warning : nil
      )
    case "Network":
      return ("↓ " + rate(r.rx), nil, nil)
    default:
      return (
        bytes(r.diskFree) + " free", nil, (r.diskFree ?? .infinity) < 5e9 ? InstrumentTheme.critical : nil
      )
    }
  }

  private func header(_ title: String, _ value: String, detail: String, tint: Color? = nil)
    -> some View
  {
    VStack(alignment: .leading, spacing: 1) {
      HStack(alignment: .firstTextBaseline) {
        Text(title).font(.ui(size: 13, weight: .semibold))
        Spacer()
        Text(value).font(.ui(size: 17, weight: .semibold)).monospacedDigit()
      }
      HStack {
        Text(detail).foregroundStyle(tint ?? .secondary).lineLimit(1)
        Spacer()
        if !model.stale { LiveMark(skin: skin).foregroundStyle(.secondary) }
      }.font(.ui(.caption))
    }
  }

  /// A 15 minute trace in a well, on the same time span as the other glance traces.
  private func well(_ kind: Track.Kind, _ timeline: Timeline, height: CGFloat = 30) -> some View {
    TrackCanvas(kind: kind, timeline: timeline).frame(height: height).background(
      skin.well, in: RoundedRectangle(cornerRadius: 4))
  }

  /// The top five apps and agent runs, then a row for what they leave unexplained.
  private func groupList(
    _ groups: [ProcessGroup], title: String, value: @escaping (ProcessGroup) -> String,
    other: (label: String, value: String, help: String)?
  ) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      SectionTitle(title)
      ForEach(groups.prefix(5)) { g in
        HStack(spacing: 6) {
          Text(g.name).lineLimit(1).layoutPriority(1)
          if let detail = g.detail {
            Text(detail).font(.ui(.caption)).foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer()
          Text(value(g)).monospacedDigit().foregroundStyle(.secondary)
        }.font(.ui(.callout))
      }
      if let other {
        HStack {
          Text(other.label).foregroundStyle(.secondary)
          Spacer()
          Text(other.value).monospacedDigit().foregroundStyle(.secondary)
        }.font(.ui(.callout)).help(other.help)
      }
    }
  }

  private func peak(_ values: [Double?]) -> Double { max(1, values.compactMap { $0 }.max() ?? 1) }

  private func runList(_ runs: [RunReading], _ timeline: Timeline) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      let active = runs.filter { $0.state == "active" }.count
      header(
        "Agents", "\(runs.count)",
        detail: "\(active) active · \(runs.count - active) idle · "
          + pct(runs.reduce(0) { $0 + $1.cpu }) + " CPU · "
          + bytes(runs.reduce(0) { $0 + $1.resident }))
      if runs.isEmpty {
        Text("No coding agent sessions are running.").font(.ui(.callout)).foregroundStyle(
          .secondary)
      } else {
        stylePicker("Agents")
      }
      let timelineShown = !runs.isEmpty && model.panelStyle("Agents") == "Timeline"
      if timelineShown { runTimeline(runs, timeline) }
      ForEach(timelineShown ? [] : Array(runs.prefix(8))) { run in
        Button {
          open("Agents")
        } label: {
          HStack(spacing: 7) {
            RunGlyph(state: run.state, accent: skin.trace)
            VStack(alignment: .leading, spacing: 0) {
              Text(run.project).lineLimit(1)
              Text(
                run.agent + " · " + RunRow(run: run, ended: nil).status + " · "
                  + (run.processes == 1 ? "1 process" : "\(run.processes) processes")
              ).font(.ui(.caption))
                .lineLimit(1)
                .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
              Text(String(format: "%.1f%%", run.cpu))
              Text(bytes(run.resident)).font(.ui(.caption))
            }.monospacedDigit().foregroundStyle(.secondary)
          }.font(.ui(.callout)).contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
      if runs.count > (timelineShown ? 6 : 8) {
        Text("\(runs.count - (timelineShown ? 6 : 8)) more in the window").font(.ui(.caption)).foregroundStyle(.secondary)
      }
    }
  }
}

private struct SectionTitle: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View {
    Text(text).font(.ui(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(
      .top, 4)
  }
}

/// One labeled row of a rows graph.
private struct GraphRow {
  let title: String, value: String, kind: Track.Kind
  var tint: Color? = nil
}

/// Download and upload per process as bars on one scale, busiest first.
private struct TrafficBars: View {
  let rows: [TrafficRow], runs: [RunReading], skin: InstrumentTheme
  var body: some View {
    if rows.isEmpty {
      Text("Per-process traffic is measured every 8 seconds.").font(.ui(.callout))
        .foregroundStyle(.secondary)
    } else {
      let shown = Array(rows.prefix(4))
      let peak = max(1, shown.map { $0.down + $0.up }.max() ?? 1)
      VStack(alignment: .leading, spacing: 3) {
        ForEach(shown) { row in
          HStack(spacing: 6) {
            Text(processLabel(trafficName(row.name).name, run: row.run, runs: runs)).lineLimit(1)
              .frame(width: 104, alignment: .leading)
            GeometryReader { geo in
              HStack(spacing: 0) {
                Rectangle().fill(skin.trace).frame(width: geo.size.width * row.down / peak)
                Rectangle().fill(skin.secondary).frame(width: geo.size.width * row.up / peak)
              }
            }.frame(height: 7)
            // The larger direction, so the number matches the longer part of the bar.
            Text(row.up > row.down ? "↑ " + rate(row.up) : "↓ " + rate(row.down)).monospacedDigit()
              .foregroundStyle(.secondary).frame(width: 74, alignment: .trailing)
          }.font(.ui(.caption)).frame(height: 12).help("↓ " + rate(row.down) + "  ↑ " + rate(row.up))
        }
        HStack(spacing: 8) {
          LegendKey(item: LegendItem("Download", skin.trace))
          LegendKey(item: LegendItem("Upload", skin.secondary))
        }.font(.ui(size: 9)).foregroundStyle(skin.muted).padding(.leading, 110)
      }
    }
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
      case "active":
        Image(systemName: "circle.fill").imageScale(.small).foregroundStyle(accent)
      default: Image(systemName: "circle").imageScale(.small).foregroundStyle(.secondary)
      }
    }.frame(width: 18)
  }
}

/// Tabs that each take their own width plus an equal share of the room left, so a long value
/// such as "18.3 GB free" never shrinks to fit a slot the size of "28".
private struct TabRow: Layout {
  var spacing: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    let natural = sizes.reduce(0) { $0 + $1.width } + spacing * CGFloat(max(0, sizes.count - 1))
    return CGSize(width: proposal.width ?? natural, height: sizes.map(\.height).max() ?? 0)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let ideal = subviews.map { $0.sizeThatFits(.unspecified).width }
    let room = bounds.width - spacing * CGFloat(max(0, ideal.count - 1))
    let extra = room - ideal.reduce(0, +)
    // Short of room, every tab gets an equal width, and its value shrinks to fit.
    let widths = ideal.map { extra >= 0 ? $0 + extra / CGFloat(ideal.count) : room / CGFloat(ideal.count) }
    var x = bounds.minX
    for (subview, width) in zip(subviews, widths) {
      subview.place(
        at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
      x += width + spacing
    }
  }
}

/// A category tab: its name over its live value. The picked tab is a raised segment on the row's track.
private struct GlanceTab: View {
  /// White in light mode and a lifted gray in dark mode, as on a macOS segmented control.
  private static let segment = Color(
    nsColor: NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor.white.withAlphaComponent(0.16) : .white
    })
  let title: String, value: String
  /// The widest value this tab can show. It sets the tab's width, so the tab holds still.
  let widest: String
  let symbol: String?, tint: Color?
  let selected: Bool
  let action: () -> Void
  @State private var hover = false
  var body: some View {
    Button(action: action) {
      VStack(spacing: 1) {
        Text(title).font(.ui(size: 11, weight: selected ? .semibold : .regular))
          .foregroundStyle(selected ? .primary : .secondary)
        ZStack {
          Text(widest).monospacedDigit().hidden()
          HStack(spacing: 2) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(value).monospacedDigit()
          }
        }
        .font(.ui(size: 12, weight: .medium)).foregroundStyle(tint ?? .primary)
        .lineLimit(1).minimumScaleFactor(0.75)
      }
      .padding(.horizontal, 4).frame(maxWidth: .infinity).padding(.vertical, 4)
      .background {
        if selected {
          RoundedRectangle(cornerRadius: 6).fill(Self.segment)
            .shadow(color: .black.opacity(0.15), radius: 1, y: 0.5)
        } else if hover {
          RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05))
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain).onHover { hover = $0 }
    .accessibilityLabel(title + ", " + value)
    .accessibilityAddTraits(selected ? .isSelected : [])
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
