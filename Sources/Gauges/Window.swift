import AppKit
import SwiftUI

enum Pane {
  static let symbols = [
    "Runs": "terminal", "CPU": "cpu", "Memory": "memorychip", "Network": "network",
    "Disk Space": "internaldrive",
  ]
  static func gauge(_ id: String) -> String { "gauge:" + id }
}

/// The main window: a sidebar of signals, a track area on one time axis, and a sortable table.
struct MainWindow: View {
  @ObservedObject var model: Model
  let detach: (Instrument, NSPoint?) -> Void
  let settings: (String?) -> Void
  @Environment(\.colorScheme) private var scheme
  @State private var query = ""
  @State private var composing = false
  @State private var showingMinute = false
  private var skin: InstrumentTheme { InstrumentTheme(model.palette, dark: scheme == .dark) }

  var body: some View {
    NavigationSplitView {
      sidebar.navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
    } detail: {
      detail
    }
    .navigationTitle("GaugeMage")
    .navigationSubtitle(bannerShown ? summary : model.finding.0)
    .searchable(text: $query, placement: .toolbar, prompt: "Filter")
    .toolbar { toolbar }
    .sheet(isPresented: $composing) { Composer(model: model, close: { composing = false }) }
    .frame(minWidth: 820, minHeight: 540)
    .onChange(of: model.view) { _, _ in query = "" }
  }

  // MARK: Sidebar

  private var sidebar: some View {
    List(selection: Binding(get: { model.view }, set: { if let v = $0 { model.view = v } })) {
      Section("Signals") {
        ForEach(Model.builtInSignals, id: \.self) { key in
          HStack {
            Label(key, systemImage: Pane.symbols[key] ?? "gauge")
            Spacer()
            Text(sidebarValue(key)).font(.caption).monospacedDigit()
              .foregroundStyle(
                key == "Runs" && waitingCount > 0 ? InstrumentTheme.waiting : .secondary)
          }.tag(key)
        }
      }
      Section("Gauges") {
        ForEach(model.recipes) { gauge in
          HStack {
            Label(gauge.recipe.title, systemImage: "waveform.path.ecg")
            Spacer()
            Text(model.latest.map { gauge.recipe.display(gauge.recipe.value($0)) } ?? "—")
              .font(.caption).monospacedDigit().foregroundStyle(.secondary)
          }.tag(Pane.gauge(gauge.id))
            .contextMenu {
              Button("Remove Gauge", role: .destructive) { try? model.remove(gauge.id) }
            }
        }
        if model.recipes.isEmpty {
          Text("Add a gauge with +").font(.caption).foregroundStyle(.secondary)
        }
      }
    }
    .listStyle(.sidebar)
    .safeAreaInset(edge: .bottom) {
      HStack {
        Button {
          composing = true
        } label: {
          Image(systemName: "plus")
        }
        .buttonStyle(.borderless).help("New gauge")
        Spacer()
        Text(model.stale ? "Recorder overdue" : "Recording every 2 s")
          .font(.caption).foregroundStyle(model.stale ? InstrumentTheme.warning : .secondary)
      }.padding(.horizontal, 12).padding(.vertical, 7)
    }
  }

  /// The info bar shows urgent findings. The subtitle then summarizes the pane instead of repeating it.
  private var bannerShown: Bool {
    model.stale || model.latest?.runs?.contains { $0.state == "waiting" } == true
  }

  private var summary: String {
    guard let r = model.selected else { return "" }
    switch model.view {
    case "Runs":
      let runs = r.runs ?? []
      return "\(runs.count) runs · \(runs.filter { $0.state == "active" }.count) active"
    case "CPU": return pct(r.cpu) + " CPU · " + pct(r.gpu) + " GPU"
    case "Memory": return bytes(r.memory) + " used · " + pressureName(r.pressure) + " pressure"
    case "Network": return "↓ " + rate(r.rx) + " · ↑ " + rate(r.tx)
    case "Disk Space": return bytes(r.diskFree) + " free"
    default:
      return model.recipes.first { Pane.gauge($0.id) == model.view }.map {
        $0.recipe.title + " " + $0.recipe.display($0.recipe.value(r))
      } ?? ""
    }
  }

  private var waitingCount: Int {
    model.latest?.runs?.filter { $0.state == "waiting" || $0.state == "input" }.count ?? 0
  }

  private func sidebarValue(_ key: String) -> String {
    guard let r = model.latest else { return "" }
    switch key {
    case "Runs":
      let runs = r.runs ?? []
      if waitingCount > 0 { return "\(waitingCount) waiting" }
      let active = runs.filter { $0.state == "active" }.count
      return active > 0 ? "\(active) active" : "\(runs.count)"
    case "CPU": return String(format: "%.0f%%", r.cpu)
    case "Memory": return bytes(r.memory)
    case "Network": return "↓ " + rate(r.rx)
    default: return r.diskFree.map { bytes($0) + " free" } ?? ""
    }
  }

  // MARK: Detail

  @ViewBuilder private var detail: some View {
    if let r = model.selected {
      let gauge = model.recipes.first { Pane.gauge($0.id) == model.view }
      let list = gauge.map { [gaugeTrack($0.recipe, r, height: 120)] } ?? tracks(r)
      let content = 23 + list.reduce(0) { $0 + $1.height + 1 }
      VStack(spacing: 0) {
        banner
        VSplitView {
          TrackArea(
            tracks: list,
            timeline: Timeline(frames: model.history, end: model.chipEnd),
            cursor: model.selection
          ) { date in
            model.selection =
              model.history.min {
                abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
              }?.date
          }
          .frame(minHeight: min(content, 120), idealHeight: min(content, 360), maxHeight: content)
          VStack(spacing: 0) {
            if let gauge {
              GaugeDetail(model: model, gauge: gauge, detach: detach)
            } else {
              table(r)
              Divider()
              footer(r).padding(.horizontal, 14).padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading).background(.bar)
            }
          }.frame(minHeight: 180, maxHeight: .infinity)
        }
        // Each pane starts from its own track height instead of the last pane's divider.
        .id(model.view)
      }.frame(maxHeight: .infinity, alignment: .top)
    } else {
      ContentUnavailableView(
        "Waiting for the recorder", systemImage: "waveform.path.ecg",
        description: Text("GaugeMage needs two readings to calculate rates."))
    }
  }

  /// Conditions that need the user now get a bar above the tracks, like an info bar in Mail.
  @ViewBuilder private var banner: some View {
    let finding = model.finding
    let waiting = model.latest?.runs?.contains { $0.state == "waiting" } == true
    if model.stale || waiting {
      HStack(spacing: 8) {
        Image(systemName: model.stale ? "clock.badge.exclamationmark" : "hand.raised.fill")
          .foregroundStyle(model.stale ? InstrumentTheme.warning : InstrumentTheme.waiting)
        Text(finding.0).fontWeight(.semibold)
        Text(finding.1).foregroundStyle(.secondary).lineLimit(1)
        Spacer()
        if waiting && model.view != "Runs" {
          Button("Show Runs") { model.view = "Runs" }.controlSize(.small)
        }
      }.font(.callout).padding(.horizontal, 14).padding(.vertical, 7)
        .background((model.stale ? InstrumentTheme.warning : InstrumentTheme.waiting).opacity(0.12))
      Divider()
    }
  }

  // MARK: Tracks

  private func series(
    _ id: String, _ title: String, _ r: Reading, _ key: (Reading) -> Double?,
    ceiling: Double? = nil,
    color: Color? = nil, format: (Double?) -> String, detail: String? = nil, height: CGFloat = 34
  ) -> Track {
    let values = model.history.map(key)
    return Track(
      id: id, title: title, value: format(key(r)), detail: detail,
      kind: .series(
        values, ceiling: ceiling ?? max(1, values.compactMap { $0 }.max() ?? 1),
        color: color ?? skin.trace),
      height: height)
  }

  private func gaugeTrack(_ recipe: Recipe, _ r: Reading, height: CGFloat = 34) -> Track {
    series(
      "gauge-" + recipe.title, recipe.title, r, recipe.value,
      ceiling: recipe.sensor.percent ? 100 : nil, format: recipe.display, height: height)
  }

  private func tracks(_ r: Reading) -> [Track] {
    let frames = model.history
    var list = [Track]()
    switch model.view {
    case "Runs":
      list.append(
        series(
          "runs", "All runs", r, { f in f.runs.map { $0.reduce(0) { $0 + $1.cpu } } },
          format: pct, detail: "CPU of every agent tree"))
      list.append(
        series("mac", "Mac CPU", r, { $0.cpu }, ceiling: 100, color: skin.secondary, format: pct))
      let live = (r.runs ?? []).filter { run in
        run.state != "idle"
          || frames.contains { f in f.runs?.contains { $0.id == run.id && $0.cpu > 0.05 } == true }
      }
      let lanes = live.prefix(8).map { run in
        (run, frames.map { f in f.runs?.first { $0.id == run.id } })
      }
      let ceiling = max(1, lanes.flatMap { $0.1.compactMap { $0?.cpu } }.max() ?? 1)
      let shared = Dictionary(grouping: lanes.map(\.0), by: \.project).filter { $0.value.count > 1 }
      for (run, samples) in lanes {
        // Two sessions in one folder get their start time, so the lanes stay apart.
        let title =
          shared[run.project] == nil
          ? run.project
          : run.project + " · " + shortStamp(run.started)
        list.append(
          Track(
            id: run.id, title: title, value: pct(run.cpu),
            detail: run.agent + " · " + RunRow(run: run, ended: nil).status,
            kind: .run(
              samples.map { $0?.cpu },
              waiting: samples.map { ["waiting", "input"].contains($0?.state ?? "") },
              ceiling: ceiling, color: skin.trace),
            height: 38))
      }
    case "CPU":
      let cores = r.cores.count
      list.append(
        Track(
          id: "cores", title: "CPU cores", value: "\(cores) cores",
          detail: ChipHardware.current.groups(for: cores).map { "\($0.title) \($0.ids.count)" }
            .joined(separator: " · "),
          kind: .heat(
            (0..<cores).map { c in frames.map { $0.cores.indices.contains(c) ? $0.cores[c] : nil }
            }, color: skin.trace),
          height: CGFloat(max(40, cores * 4 + 6))))
      list.append(
        series(
          "cpu", "Total CPU", r, { $0.cpu }, ceiling: 100, format: pct,
          detail: "User " + pct(r.user) + " · System " + pct(r.system)))
      list.append(
        series("gpu", "GPU", r, { $0.gpu }, ceiling: 100, color: skin.secondary, format: pct))
      list.append(
        series(
          "delay", "Recorder delay", r, { $0.recorderDelay },
          format: { v in v.map { String(format: "%.0f ms", $0 * 1000) } ?? "—" }))
      list.append(
        Track(
          id: "thermal", title: "Thermal state",
          value: ["Nominal", "Fair", "Serious", "Critical"][min(3, max(0, r.thermal))],
          kind: .band(frames.map { $0.thermal >= 3 ? 2 : $0.thermal == 2 ? 1 : 0 }), height: 22))
    case "Memory":
      let physical = Double(ProcessInfo.processInfo.physicalMemory)
      list.append(
        series(
          "memory", "Memory used", r, { $0.memory }, ceiling: physical, format: bytes,
          detail: "of " + bytes(physical), height: 44))
      list.append(
        Track(
          id: "pressure", title: "Memory pressure", value: pressureName(r.pressure),
          kind: .band(frames.map { $0.pressure >= 4 ? 2 : $0.pressure == 2 ? 1 : 0 }), height: 22))
      list.append(series("swap", "Swap used", r, { $0.swap }, format: bytes))
      list.append(
        series(
          "swapouts", "Swap-outs", r, { $0.swapOutPagesPerSecond }, color: skin.secondary,
          format: { v in v.map { String(format: "%.0f pages/s", $0) } ?? "—" }))
      list.append(series("compressed", "Compressed", r, { $0.compressed }, format: bytes))
    case "Network":
      list.append(
        Track(
          id: "throughput", title: "Throughput", value: "↓ " + rate(r.rx),
          detail: "↑ " + rate(r.tx),
          kind: .mirrored(
            down: frames.map(\.rx), up: frames.map(\.tx), downColor: skin.trace,
            upColor: skin.secondary),
          height: 60))
      for link in r.links ?? [] {
        let samples = frames.map { f in f.links?.first { $0.device == link.device } }
        list.append(
          Track(
            id: "link-" + link.device, title: link.transport + " (" + link.device + ")",
            value: "↓ " + rate(link.down), detail: "↑ " + rate(link.up),
            kind: .mirrored(
              down: samples.map { $0?.down }, up: samples.map { $0?.up }, downColor: skin.trace,
              upColor: skin.secondary),
            height: 40))
      }
    default:
      list.append(
        series(
          "free", "Free space", r, { $0.diskFree }, ceiling: r.diskCapacity, format: bytes,
          height: 40))
      list.append(series("reads", "Disk reads", r, { $0.diskRead }, format: rate))
      list.append(
        series("writes", "Disk writes", r, { $0.diskWrite }, color: skin.secondary, format: rate))
    }
    return list
      + model.recipes.filter { $0.recipe.owningPane == model.view }.map { gaugeTrack($0.recipe, r) }
  }

  // MARK: Tables

  @ViewBuilder private func table(_ r: Reading) -> some View {
    switch model.view {
    case "Runs": RunTable(rows: model.runRoster.filter(matches), accent: skin.trace)
    case "Network":
      TrafficTable(rows: (r.traffic?.rows ?? []).filter { matches($0.name) }, runs: r.runs ?? [])
    case "Disk Space": FolderTable(usage: model.folderUsage, query: query)
    default:
      ProcessTable(
        rows: r.processes.filter { matches($0.name) }, runs: r.runs ?? [],
        byMemory: model.view == "Memory"
      ).id(model.view)
    }
  }

  private func matches(_ text: String) -> Bool {
    query.isEmpty || text.localizedCaseInsensitiveContains(query)
  }
  private func matches(_ row: RunRow) -> Bool {
    matches(row.project) || matches(row.agent) || matches(row.run.directory)
  }

  // MARK: Footer

  @ViewBuilder private func footer(_ r: Reading) -> some View {
    switch model.view {
    case "Runs":
      let runs = r.runs ?? []
      HStack(alignment: .top, spacing: 22) {
        Stat("Active", "\(runs.filter { $0.state == "active" }.count)")
        Stat("Waiting", "\(runs.filter { $0.state == "waiting" || $0.state == "input" }.count)")
        Stat("Idle", "\(runs.filter { $0.state == "idle" }.count)")
        Stat("CPU across runs", pct(runs.reduce(0) { $0 + $1.cpu }))
        Stat("Memory across runs", bytes(runs.reduce(0) { $0 + $1.resident }))
        Spacer()
        if !runs.contains(where: { $0.hooked == true }) {
          VStack(alignment: .trailing, spacing: 3) {
            Text("Approval state needs agent hooks.").font(.caption).foregroundStyle(.secondary)
            Button("Install Hooks…") { settings("Runs") }.controlSize(.small)
          }
        }
      }
    case "CPU":
      HStack(alignment: .top, spacing: 22) {
        Stat("User", pct(r.user))
        Stat("System", pct(r.system))
        Stat("Idle", pct(max(0, 100 - r.cpu)))
        Stat("GPU", pct(r.gpu))
        ForEach(
          ChipHardware.current.groups(for: r.cores.count).filter { $0.channel != nil }, id: \.title
        ) { bank in
          Stat(bank.title, bank.clock(r)).help(CoreBank.clockHelp)
        }
        Spacer()
        Button("What Happened Just Now?") { showingMinute = true }.controlSize(.small)
          .popover(isPresented: $showingMinute, arrowEdge: .top) {
            RecentMinute(
              frames: model.history, end: model.selection ?? model.chipEnd ?? r.date,
              accent: skin.trace
            )
            .padding(12).frame(width: 520)
          }
      }
    case "Memory":
      HStack(alignment: .top, spacing: 22) {
        Stat("Physical", bytes(Double(ProcessInfo.processInfo.physicalMemory)))
        Stat("Used", bytes(r.memory))
        Stat("Wired", bytes(r.wired))
        Stat("Compressed", bytes(r.compressed))
        Stat("Swap", bytes(r.swap))
        Stat("Pressure", pressureName(r.pressure))
          .foregroundStyle(
            r.pressure >= 4
              ? InstrumentTheme.critical : r.pressure == 2 ? InstrumentTheme.warning : .primary)
        Spacer()
      }
    case "Network":
      HStack(alignment: .top, spacing: 22) {
        Stat("Default route", r.routeLabel ?? r.networkLabel)
        Stat("Received", bytes(r.received))
        Stat("Sent", bytes(r.sent))
        Stat("Per-process sample", r.traffic.map { timeFormat.string(from: $0.date) } ?? "—")
        Spacer()
        if model.selection == nil {
          LatencyView(device: r.defaultDevice, stale: model.stale).frame(maxWidth: 260)
        }
      }
    case "Disk Space":
      HStack(alignment: .top, spacing: 22) {
        if let capacity = r.diskCapacity, let free = r.diskFree, capacity > 0 {
          VStack(alignment: .leading, spacing: 4) {
            Text(bytes(capacity - free) + " of " + bytes(capacity) + " used").font(.caption)
              .monospacedDigit()
            ProgressView(value: min(1, max(0, (capacity - free) / capacity))).frame(width: 160)
          }
        }
        Stat("Reads", rate(r.diskRead))
        Stat("Writes", rate(r.diskWrite))
        Spacer()
        FolderControls(usage: model.folderUsage)
      }
    default:
      EmptyView()
    }
  }

  // MARK: Toolbar

  @ToolbarContentBuilder private var toolbar: some ToolbarContent {
    ToolbarItemGroup {
      ControlGroup {
        Button {
          step(-1)
        } label: {
          Label("Earlier", systemImage: "chevron.left")
        }
        .keyboardShortcut("[", modifiers: .command).help("Previous sample (⌘[)")
        // The time position: Live, or the scrubbed sample. Clicking returns to live.
        Button {
          model.selection = nil
        } label: {
          Text(model.selection.map { stamp($0) } ?? "Live").monospacedDigit()
            .frame(minWidth: 64)
        }
        .keyboardShortcut(.rightArrow, modifiers: [.command, .shift])
        .help(model.selection == nil ? "Showing live readings" : "Return to live readings (⇧⌘→)")
        Button {
          step(1)
        } label: {
          Label("Later", systemImage: "chevron.right")
        }
        .keyboardShortcut("]", modifiers: .command).help("Next sample (⌘])")
        .disabled(model.selection == nil)
      }
      Menu {
        Button("Float CPU & GPU") { detach(.chip, nil) }
        Button("Float Network") { detach(.network, nil) }
        if let gauge = model.recipes.first(where: { Pane.gauge($0.id) == model.view }) {
          Button("Float " + gauge.recipe.title) { detach(.gauge(gauge.recipe), nil) }
        }
      } label: {
        Label("Float", systemImage: "macwindow.badge.plus")
      }.help("Open a floating instrument")
      Button {
        composing = true
      } label: {
        Label("New Gauge", systemImage: "plus")
      }
      .help("Describe a gauge to add")
    }
  }

  private func step(_ direction: Int) {
    let frames = model.history
    guard !frames.isEmpty else { return }
    let current =
      model.selection.flatMap { s in frames.lastIndex { $0.date <= s } } ?? frames.count - 1
    let next = current + direction
    model.selection = next >= frames.count - 1 ? nil : frames[max(0, next)].date
  }
}

func pressureName(_ level: Int) -> String {
  level >= 4 ? "Critical" : level == 2 ? "Warning" : "Normal"
}

/// A label over a value, as in Activity Monitor's summary bar.
struct Stat: View {
  let title: String, value: String
  init(_ title: String, _ value: String) {
    self.title = title
    self.value = value
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      Text(value).font(.system(size: 12, weight: .medium)).monospacedDigit()
    }.accessibilityElement(children: .combine)
  }
}

// MARK: - Tables

private struct RunTable: View {
  let rows: [RunRow]
  let accent: Color
  @State private var order = [
    KeyPathComparator(\RunRow.rank), KeyPathComparator(\RunRow.cpu, order: .reverse),
  ]
  @State private var picked: RunRow.ID?

  var body: some View {
    if rows.isEmpty {
      ContentUnavailableView(
        "No agent runs", systemImage: "terminal",
        description: Text("Claude Code and Codex sessions appear here while they run."))
    } else {
      Table(rows.sorted(using: order), selection: $picked, sortOrder: $order) {
        TableColumn("Project", value: \.project) { row in
          HStack(spacing: 6) {
            RunState(row: row, accent: accent).frame(width: 16)
            Text(row.project).fontWeight(row.ended == nil ? .medium : .regular)
              .foregroundStyle(row.ended == nil ? .primary : .secondary)
          }.help(row.run.directory)
        }.width(min: 110, ideal: 150)
        TableColumn("Agent", value: \.agent) { row in
          Text(row.agent).foregroundStyle(row.ended == nil ? .primary : .secondary)
        }.width(min: 76, ideal: 84)
        TableColumn("Status", value: \.rank) { row in
          Text(row.status).lineLimit(1)
            .foregroundStyle(
              ["waiting", "input"].contains(row.run.state) && row.ended == nil
                ? InstrumentTheme.waiting : .secondary)
        }.width(min: 110, ideal: 140)
        TableColumn("% CPU", value: \.cpu) { row in
          Text(row.ended == nil ? String(format: "%.1f", row.run.cpu) : "—").monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }.width(54)
        TableColumn("Memory", value: \.resident) { row in
          Text(row.ended == nil ? bytes(row.run.resident) : "—").monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }.width(70)
        TableColumn("Processes", value: \.processes) { row in
          Text(row.ended == nil ? String(row.run.processes) : "—").monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }.width(64)
        TableColumn("Started", value: \.started) { row in
          Text(shortStamp(row.started)).monospacedDigit().foregroundStyle(.secondary)
            .help(row.started.formatted(date: .abbreviated, time: .standard))
        }.width(min: 62, ideal: 70)
      }
      .denseTable()
      .contextMenu(forSelectionType: RunRow.ID.self) { ids in
        if let row = rows.first(where: { ids.contains($0.id) }) {
          Button("Reveal in Finder") {
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: row.run.directory)
          }
          Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(row.run.directory, forType: .string)
          }
        }
      }
    }
  }
}

private struct RunState: View {
  let row: RunRow
  let accent: Color
  var body: some View {
    Group {
      if row.ended != nil {
        Image(systemName: "stop.circle").foregroundStyle(.tertiary)
      } else {
        RunGlyph(state: row.run.state, accent: accent)
      }
    }.accessibilityLabel(row.status)
  }
}

private struct ProcessTable: View {
  let rows: [ProcRow], runs: [RunReading], byMemory: Bool
  @State private var order: [KeyPathComparator<ProcRow>]
  init(rows: [ProcRow], runs: [RunReading], byMemory: Bool) {
    self.rows = rows
    self.runs = runs
    self.byMemory = byMemory
    _order = State(initialValue: [
      KeyPathComparator(byMemory ? \ProcRow.resident : \ProcRow.cpu, order: .reverse)
    ])
  }
  var body: some View {
    Table(rows.sorted(using: order), sortOrder: $order) {
      TableColumn("Process", value: \.name) { p in Text(processLabel(p, runs: runs)).lineLimit(1) }
        .width(min: 140, ideal: 220)
      TableColumn("% CPU", value: \.cpu) { p in
        Text(String(format: "%.1f", p.cpu)).monospacedDigit().frame(
          maxWidth: .infinity, alignment: .trailing)
      }.width(min: 50, ideal: 60)
      TableColumn("Memory", value: \.resident) { p in
        Text(bytes(p.resident)).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
      }.width(min: 64, ideal: 76)
      TableColumn("PID", value: \.pid) { p in
        Text(String(p.pid)).monospacedDigit().foregroundStyle(.secondary).frame(
          maxWidth: .infinity, alignment: .trailing)
      }.width(min: 44, ideal: 54)
      TableColumn("Run") { p in
        Text(runs.first { $0.pid == p.run }.map { $0.agent + " · " + $0.project } ?? "")
          .foregroundStyle(.secondary).lineLimit(1)
      }.width(min: 90, ideal: 170)
    }.denseTable()
  }
}

private struct TrafficTable: View {
  let rows: [TrafficRow], runs: [RunReading]
  @State private var order = [KeyPathComparator(\TrafficRow.down, order: .reverse)]
  var body: some View {
    if rows.isEmpty {
      ContentUnavailableView(
        "No measured traffic", systemImage: "network",
        description: Text("Per-process traffic is measured every 8 seconds."))
    } else {
      Table(rows.sorted(using: order), sortOrder: $order) {
        TableColumn("Process", value: \.name) { row in
          Text(processLabel(trafficName(row.name).name, run: row.run, runs: runs)).lineLimit(1)
        }
        .width(min: 160, ideal: 220)
        TableColumn("PID") { row in
          Text(trafficName(row.name).pid).monospacedDigit().foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }.width(min: 44, ideal: 54)
        TableColumn("Download", value: \.down) { row in
          Text(rate(row.down)).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
        }.width(min: 80, ideal: 96)
        TableColumn("Upload", value: \.up) { row in
          Text(rate(row.up)).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
        }.width(min: 80, ideal: 96)
        TableColumn("Run") { row in
          Text(runs.first { $0.pid == row.run }.map { $0.agent + " · " + $0.project } ?? "")
            .foregroundStyle(.secondary).lineLimit(1)
        }.width(min: 90, ideal: 160)
      }.denseTable()
    }
  }
}

private struct FolderTable: View {
  @ObservedObject var usage: FolderUsage
  let query: String
  @State private var order = [KeyPathComparator(\FolderSize.allocated, order: .reverse)]
  var body: some View {
    let rows = (usage.displayed?.largest ?? []).filter {
      query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
    }
    if rows.isEmpty {
      ContentUnavailableView(
        usage.running == nil ? "No scan yet" : "Scanning…", systemImage: "internaldrive",
        description: Text(
          "Scan ranks the five largest folders by allocated bytes. GaugeMage reads the disk only when you ask."
        ))
    } else {
      Table(rows.sorted(using: order), sortOrder: $order) {
        TableColumn("Folder", value: \.name) { row in
          Label(row.name, systemImage: "folder").lineLimit(1)
        }
        .width(min: 160, ideal: 280)
        TableColumn("Allocated", value: \.allocated) { row in
          Text(bytes(Double(row.allocated))).monospacedDigit().frame(
            maxWidth: .infinity, alignment: .trailing)
        }.width(min: 80, ideal: 100)
      }.denseTable()
    }
  }
}

/// Scope, scan and cancel for the folder table, in the summary bar.
private struct FolderControls: View {
  @ObservedObject var usage: FolderUsage
  var body: some View {
    VStack(alignment: .trailing, spacing: 4) {
      HStack(spacing: 6) {
        Picker("Folder scope", selection: $usage.scope) {
          ForEach(FolderScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.labelsHidden().fixedSize().disabled(usage.running != nil)
        if usage.running != nil {
          ProgressView().controlSize(.small)
          Button("Cancel") { usage.cancel() }
        } else {
          Button(usage.displayed == nil ? "Scan" : "Rescan") { usage.start() }
        }
      }.controlSize(.small)
      if let error = usage.error {
        Text(error).font(.caption).foregroundStyle(InstrumentTheme.warning)
      } else if let report = usage.displayed, usage.running == nil {
        Text(
          "Scanned " + report.date.formatted(date: .abbreviated, time: .shortened)
            + (report.skipped > 0
              ? " · \(report.skipped.formatted()) unreadable entries skipped" : "")
        )
        .font(.caption).foregroundStyle(.secondary)
      }
    }.help(
      "Allocated space in readable folders. Shared APFS blocks can appear in more than one cloned file."
    )
  }
}

extension View {
  /// Activity Monitor density: full-width alternating rows at the small control size.
  func denseTable() -> some View {
    tableStyle(.bordered(alternatesRowBackgrounds: true)).controlSize(.small)
  }
}
