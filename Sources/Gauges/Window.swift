import AppKit
import SwiftUI

enum Pane {
  static let symbols = [
    "Power": "bolt", "Agents": "terminal", "CPU": "cpu", "Memory": "memorychip", "Network": "network",
    "Disk Space": "internaldrive",
  ]
  static func gauge(_ id: String) -> String { "gauge:" + id }
}

/// Opens the wish sheet. It looks like the field that it opens.
private struct WishButton: View {
  let skin: InstrumentTheme
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Image(systemName: "wand.and.sparkles").foregroundStyle(skin.trace)
        Text("Make a Wish…")
        Spacer(minLength: 4)
        Text("⌘N").font(.ui(.caption)).foregroundStyle(.secondary)
      }
      .font(.ui(size: 13)).padding(.horizontal, 9).padding(.vertical, 6).contentShape(Rectangle())
      .background(skin.well, in: RoundedRectangle(cornerRadius: 8))
      .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(skin.trace.opacity(0.7)))
    }.buttonStyle(.plain).help("Say what you want to see, and get a gauge for it")
  }
}

/// The main window: a sidebar of signals, a track area on one time axis, and a sortable table.
struct MainWindow: View {
  @ObservedObject var model: Model
  let detach: (Instrument, NSPoint?) -> Void
  let settings: (String?) -> Void
  @Environment(\.colorScheme) private var scheme
  @State private var query = ""
  @State private var wishing = false
  @State private var showingMinute = false
  private var skin: InstrumentTheme { InstrumentTheme(model.palette, dark: scheme == .dark) }

  var body: some View {
    NavigationSplitView {
      sidebar.navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
    } detail: {
      detail
    }
    .navigationTitle("GaugeMage")
    .navigationSubtitle(model.stale ? summary : model.finding.0)
    .searchable(text: $query, placement: .toolbar, prompt: "Filter")
    .toolbar { toolbar }
    .sheet(isPresented: $wishing) {
      VStack(alignment: .leading, spacing: 12) {
        Text("Make a Wish").font(.ui(.headline))
        WishView(
          model: model, skin: skin,
          show: {
            wishing = false
            model.view = $0
          },
          float: { detach(.gauge($0), nil) })
        HStack {
          Spacer()
          Button("Done") { wishing = false }.keyboardShortcut(.cancelAction)
        }
      }.padding(20).frame(width: 480).onDisappear { model.wish.finish() }
    }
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
            Text(sidebarValue(key)).font(.ui(.caption)).monospacedDigit()
              .foregroundStyle(.secondary)
          }.tag(key)
        }
      }
      Section("Spellbook") {
        ForEach(model.recipes) { gauge in
          HStack {
            Label(gauge.recipe.title, systemImage: Symbol.known(gauge.recipe.symbol))
            Spacer()
            Text(model.needsCast(gauge) ? "Not cast" : gauge.recipe.display(model.latest.flatMap(gauge.recipe.value)))
              .font(.ui(.caption)).monospacedDigit().foregroundStyle(.secondary)
          }.tag(Pane.gauge(gauge.id))
            .contextMenu {
              Button("Copy Recipe") { model.copy(gauge) }
              Button("Remove Gauge", role: .destructive) { try? model.remove(gauge.id) }
            }
        }
        if model.recipes.isEmpty {
          Text("Your wishes appear here.").font(.ui(.caption)).foregroundStyle(.secondary)
        }
      }
    }
    .listStyle(.sidebar)
    .safeAreaInset(edge: .top) {
      WishButton(skin: skin) { wishing = true }.padding(.horizontal, 10).padding(.bottom, 4)
    }
    .safeAreaInset(edge: .bottom) {
      HStack {
        Spacer()
        Text(model.stale ? "Recorder overdue" : "Recording every 2 s")
          .font(.ui(.caption)).foregroundStyle(model.stale ? InstrumentTheme.warning : .secondary)
      }.padding(.horizontal, 12).padding(.vertical, 7)
    }
  }

  private var summary: String {
    guard let r = model.selected else { return "" }
    switch model.view {
    case "Agents":
      let runs = r.runs ?? []
      return "\(runs.count) agents · \(runs.filter { $0.state == "active" }.count) active"
    case "Power": return watts(r.power.map { $0.mac ?? $0.measured }) + " whole Mac"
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

  private func sidebarValue(_ key: String) -> String {
    guard let r = model.latest else { return "" }
    switch key {
    case "Agents":
      let runs = r.runs ?? []
      let active = runs.filter { $0.state == "active" }.count
      return active > 0 ? "\(active) active" : "\(runs.count)"
    case "Power": return watts(r.power.map { $0.mac ?? $0.measured })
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

  /// An overdue recorder gets a bar above the tracks, like an info bar in Mail.
  @ViewBuilder private var banner: some View {
    if model.stale {
      let finding = model.finding
      HStack(spacing: 8) {
        Image(systemName: "clock.badge.exclamationmark").foregroundStyle(InstrumentTheme.warning)
        Text(finding.0).fontWeight(.semibold)
        Text(finding.1).foregroundStyle(.secondary).lineLimit(1)
        Spacer()
      }.font(.ui(.callout)).padding(.horizontal, 14).padding(.vertical, 7)
        .background(InstrumentTheme.warning.opacity(0.12))
      Divider()
    }
  }

  // MARK: Tracks

  /// "4 efficiency · 12 performance": the cores per kind, with numbered clusters added up.
  private func coreSplit(_ cores: Int) -> String {
    var order = [String](), counts = [String: Int]()
    for bank in ChipHardware.current.groups(for: cores) {
      let kind = bank.title.split(separator: " ").first.map(String.init) ?? bank.title
      if counts[kind] == nil { order.append(kind) }
      counts[kind, default: 0] += bank.ids.count
    }
    return order.map { "\(counts[$0]!) " + $0.lowercased() }.joined(separator: " · ")
  }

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
    let range = recipe.range(model.history)
    if recipe.sensor == .spell, recipe.chart != "bars" {
      return Track(
        id: "gauge-" + recipe.title, title: recipe.title, value: recipe.display(recipe.value(r)),
        kind: .line(model.history.map(recipe.value), range: range, color: skin.trace), height: height)
    }
    return series(
      "gauge-" + recipe.title, recipe.title, r, recipe.value,
      ceiling: range.upperBound, format: recipe.display, height: height)
  }

  private func tracks(_ r: Reading) -> [Track] {
    let frames = model.history
    var list = [Track]()
    switch model.view {
    case "Power":
      if frames.contains(where: { $0.power?.mac != nil }) {
        list.append(
          series(
            "mac-watts", "Whole Mac", r, { $0.power?.mac }, color: skin.secondary, format: watts,
            detail: "from the power controller"))
      }
      list.append(
        Track(
          id: "chip-watts", title: "CPU and GPU", value: watts(r.power?.measured),
          detail: "every process", keys: Layers.powerKeys(skin),
          kind: .stacked(Layers.power(frames, skin), ceiling: Layers.powerCeiling(frames)), height: 60))
      list.append(
        series(
          "agent-watts", "Agents alone", r,
          { f in
            f.power.map { power in
              let runs = Set((f.runs ?? []).map(\.pid))
              return power.owners.reduce(0) { $0 + (runs.contains($1.pid) ? $1.watts : 0) }
            }
          }, format: watts, detail: "every agent's process tree"))
    case "Agents":
      list.append(
        series(
          "runs", "All agents", r, { f in f.runs.map { $0.reduce(0) { $0 + $1.cpu } } },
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
            kind: .series(samples.map { $0?.cpu }, ceiling: ceiling, color: skin.trace),
            height: 38))
      }
    case "CPU":
      let cores = r.cores.count
      list.append(
        Track(
          id: "cores", title: "CPU cores", value: "\(cores) cores",
          detail: coreSplit(cores), keys: LegendItem.heat(skin.trace),
          kind: .heat(
            (0..<cores).map { c in frames.map { $0.cores.indices.contains(c) ? $0.cores[c] : nil }
            }, color: skin.trace, groups: HeatGroup.banks(cores)),
          height: max(40, HeatLayout.height(cores))))
      // The glance panel's Clusters graph, one track per cluster.
      let clusters = CoreBank.clusters(ChipHardware.current.groups(for: cores))
      let busiest = clusters.max { ($0.load(r) ?? 0) < ($1.load(r) ?? 0) }?.title
      for bank in clusters {
        let clock = bank.clock(r)
        list.append(
          series(
            "cluster-" + bank.title, bank.title, r, { bank.load($0) }, ceiling: 100,
            format: { $0.map { String(format: "%.0f%%", $0) } ?? "—" },
            detail: "\(bank.ids.count) cores" + (clock == "—" ? "" : " · " + clock)
              + (bank.title == busiest && clusters.count > 1 ? " · busiest" : "")))
      }
      // The glance panel's User & System graph: system stacked under user.
      list.append(
        Track(
          id: "cpu", title: "Total CPU", value: pct(r.cpu),
          keys: [
            LegendItem("User " + pct(r.user), skin.trace),
            LegendItem("System " + pct(r.system), skin.trace.opacity(0.5)),
          ],
          kind: .stacked(Layers.cpu(frames, skin), ceiling: 100)))
      list.append(
        series("gpu", "GPU", r, { $0.gpu }, ceiling: 100, color: skin.secondary, format: pct))
      list.append(
        series(
          "delay", "Recorder delay", r, { $0.recorderDelay },
          format: { v in v.map { String(format: "%.0f ms", $0 * 1000) } ?? "—" }))
      list.append(
        Track(
          id: "thermal", title: "Thermal state",
          value: thermalName(r.thermal),
          kind: .band(frames.map { $0.thermal >= 3 ? 2 : $0.thermal == 2 ? 1 : 0 }), height: 22))
    case "Memory":
      let physical = Double(ProcessInfo.processInfo.physicalMemory)
      // Used memory as its layers. The top edge is the glance panel's Used graph.
      list.append(
        Track(
          id: "memory", title: "Memory used", value: bytes(r.memory),
          detail: "of " + bytes(physical), keys: Layers.memoryKeys(skin),
          kind: .stacked(Layers.memory(frames, skin), ceiling: physical), height: 60))
      list.append(
        Track(
          id: "pressure", title: "Memory pressure",
          value: r.pressurePercent.map { String(format: "%.0f%%", $0) } ?? "—",
          detail: pressureName(r.pressure),
          kind: .levels(
            frames.map(\.pressurePercent),
            levels: frames.map { $0.pressure >= 4 ? 2 : $0.pressure == 2 ? 1 : 0 }, ceiling: 100,
            color: skin.trace)))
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
          keys: [LegendItem("Download", skin.trace), LegendItem("Upload", skin.secondary)],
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
      // The glance panel's Activity graph: reads above the line, writes below.
      list.append(
        Track(
          id: "activity", title: "Activity", value: "Read " + rate(r.diskRead),
          detail: "Write " + rate(r.diskWrite),
          keys: [LegendItem("Reads", skin.trace), LegendItem("Writes", skin.secondary)],
          kind: .mirrored(
            down: frames.map(\.diskRead), up: frames.map(\.diskWrite), downColor: skin.trace,
            upColor: skin.secondary),
          height: 60))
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
    case "Power": powerFlow(r)
    case "Agents": RunTable(rows: model.runRoster.filter(matches), accent: skin.trace)
    case "Network":
      TrafficTable(
        rows: (r.traffic?.rows ?? []).filter { matches($0.name) }, runs: r.runs ?? [],
        accent: skin.trace)
    case "Disk Space": FolderTable(usage: model.folderUsage, query: query)
    default:
      ProcessTable(
        rows: r.processes.filter { matches($0.name) }, runs: r.runs ?? [],
        byMemory: model.view == "Memory"
      ).id(model.view)
    }
  }

  @ViewBuilder private func powerFlow(_ r: Reading) -> some View {
    if r.power != nil {
      GeometryReader { geo in
        let limit = max(4, min(PowerMeter.kept + 1, Int((geo.size.height - 44) / 36)))
        let rows = FlowRow.rows(r, history: model.history, limit: limit)
        let flow = PowerFlow(
          rows: rows, reading: r, scale: FlowScale(rows, at: r.date, history: model.history), skin: skin,
          live: model.selection == nil && !model.stale, move: model.setEfficiency)
        VStack(alignment: .leading, spacing: 8) {
          flow
          FlowKey(dotValue: flow.dotValue)
        }.padding(14)
      }
    } else {
      ContentUnavailableView(
        "No power reading", systemImage: "bolt.slash",
        description: Text("This moment was recorded before GaugeMage measured power."))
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
    case "Power":
      HStack(alignment: .top, spacing: 22) {
        Stat("Whole Mac", watts(r.power?.mac))
        Stat("CPU and GPU", watts(r.power?.measured))
        Stat("Rest of the Mac", watts(r.power?.rest))
          .help("The display, memory, storage and radios, and the parts of the chip outside the CPU and GPU")
        Stat("New processes", r.power?.started.map { String(format: "%.0f/s", $0) } ?? "—")
          .help("Every process that started, with the ones that already ended")
        if model.selection == nil { MoveBar(model: model, reading: r, skin: skin).frame(minWidth: 300) }
      }
    case "Agents":
      let runs = r.runs ?? []
      HStack(alignment: .top, spacing: 22) {
        Stat("Active", "\(runs.filter { $0.state == "active" }.count)")
        Stat("Idle", "\(runs.filter { $0.state == "idle" }.count)")
        Stat("CPU across agents", pct(runs.reduce(0) { $0 + $1.cpu }))
        Stat("Memory across agents", bytes(runs.reduce(0) { $0 + $1.resident }))
        Stat("Written by agents", bytes(runs.reduce(0) { $0 + ($1.written ?? 0) }))
        AgentFoldersStat(usage: model.folderUsage) { model.view = "Disk Space" }
        Spacer()
      }
    case "CPU":
      HStack(alignment: .top, spacing: 22) {
        // User, System and GPU have their own tracks above, so the bar keeps what they don't show.
        // The glance panel's Everything else row: load the process table does not explain.
        // The table's sum against the whole Mac, so the rows visibly add up to the total.
        let listed = r.processes.reduce(0) { $0 + $1.cpu }
        Stat("Listed", pct(listed) + " of " + pct(r.cpu))
          .help("CPU of the processes in the table, of the whole Mac's CPU")
        Stat("Unlisted", pct(max(0, r.cpu - listed)))
          .help("CPU of processes not in the table, including ones that started and ended between samples")
        // The glance panel's Cores graph. It follows the cursor like the table.
        // Cluster clocks sit on the cluster tracks above, so they are not repeated here.
        CoreBars(
          reading: r, banks: CoreBank.clusters(ChipHardware.current.groups(for: r.cores.count)),
          skin: skin
        ).frame(width: 220, height: 46)
        Spacer()
        Button("What Happened Just Now?") { showingMinute = true }.controlSize(.small).fixedSize()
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
        Stat(
          "Pressure",
          pressureName(r.pressure)
            + (r.pressurePercent.map { String(format: " · %.0f%%", $0) } ?? "")
        )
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
        Stat(
          "Per-process sample",
          r.trafficFailure == nil ? r.traffic.map { timeFormat.string(from: $0.date) } ?? "—" : "Unavailable"
        ).help(r.trafficFailure ?? "")
        // The glance panel's Everything else row: traffic the table does not explain.
        Stat(
          "Unlisted ↓",
          rate(
            max(
              0,
              ((r.traffic.flatMap { t in model.history.last { $0.date <= t.date } } ?? r).rx ?? 0)
                - (r.traffic?.rows.reduce(0) { $0 + $1.down } ?? 0)))
        ).help("Download of processes not in the table and of the system")
        Spacer()
        if model.selection == nil {
          LatencyView(device: r.defaultDevice, stale: model.stale).frame(maxWidth: 260)
        }
      }
    case "Disk Space":
      HStack(alignment: .top, spacing: 22) {
        if let capacity = r.diskCapacity, let free = r.diskFree, capacity > 0 {
          VStack(alignment: .leading, spacing: 4) {
            Text(bytes(capacity - free) + " of " + bytes(capacity) + " used").font(.ui(.caption))
              .monospacedDigit()
            // The glance panel's Folders graph: the table's folders as parts of the used space.
            StackBar(
              parts: StackBar.disk(
                capacity: capacity, free: free,
                folders: model.folderUsage.displayed?.largest ?? [], color: skin.trace),
              height: 8, key: false
            ).frame(width: 200)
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
        wishing = true
      } label: {
        Label("Make a Wish", systemImage: "wand.and.sparkles")
      }
      .keyboardShortcut("n", modifiers: .command).help("Say what you want to see, and get a gauge for it (⌘N)")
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

func thermalName(_ level: Int) -> String {
  ["Nominal", "Fair", "Serious", "Critical"][min(3, max(0, level))]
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
      Text(title).font(.ui(.caption)).foregroundStyle(.secondary)
      Text(value).font(.ui(size: 12, weight: .medium)).monospacedDigit()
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
        "No agents running", systemImage: "terminal",
        description: Text("Coding agent sessions, such as Claude Code, Codex and Antigravity, appear here while they run."))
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
            .foregroundStyle(.secondary)
        }.width(min: 110, ideal: 140)
        TableColumn("% CPU", value: \.cpu) { row in
          Text(row.ended == nil ? String(format: "%.1f", row.run.cpu) : "—").monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }.width(54)
        TableColumn("Memory", value: \.resident) { row in
          Text(row.ended == nil ? bytes(row.run.resident) : "—").monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }.width(70)
        TableColumn("Written", value: \.written) { row in
          Text(row.run.written.map { bytes($0) } ?? "—").monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .trailing)
            .help(
              "Bytes the session's processes wrote to disk, including files they later deleted. Processes that ended before GaugeMage saw them are not counted."
            )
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
      TableColumn("Agent") { p in
        Text(runs.first { $0.pid == p.run }.map { $0.agent + " · " + $0.project } ?? "")
          .foregroundStyle(.secondary).lineLimit(1)
      }.width(min: 90, ideal: 170)
    }.denseTable()
  }
}

private struct TrafficTable: View {
  let rows: [TrafficRow], runs: [RunReading], accent: Color
  @State private var order = [KeyPathComparator(\TrafficRow.down, order: .reverse)]
  var body: some View {
    // Bars on one scale for both columns, as in the glance panel's Processes graph.
    let peak = max(1, rows.map { max($0.down, $0.up) }.max() ?? 1)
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
            .background(alignment: .leading) { DataBar(fraction: row.down / peak, color: accent) }
        }.width(min: 80, ideal: 96)
        TableColumn("Upload", value: \.up) { row in
          Text(rate(row.up)).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
            .background(alignment: .leading) {
              DataBar(fraction: row.up / peak, color: Color(nsColor: .systemGray))
            }
        }.width(min: 80, ideal: 96)
        TableColumn("Agent") { row in
          Text(runs.first { $0.pid == row.run }.map { $0.agent + " · " + $0.project } ?? "")
            .foregroundStyle(.secondary).lineLimit(1)
        }.width(min: 90, ideal: 160)
      }.denseTable()
    }
  }
}

/// A quiet bar behind a table value, as long as its share of the column's peak.
private struct DataBar: View {
  let fraction: Double, color: Color
  var body: some View {
    GeometryReader { geo in
      RoundedRectangle(cornerRadius: 2).fill(color.opacity(0.22))
        .frame(width: geo.size.width * CGFloat(min(1, max(0, fraction))))
    }.accessibilityHidden(true)
  }
}

private struct FolderTable: View {
  @ObservedObject var usage: FolderUsage
  let query: String
  @State private var order = [KeyPathComparator(\FolderSize.allocated, order: .reverse)]
  @State private var picked: FolderSize.ID?
  var body: some View {
    let rows = (usage.displayed?.largest ?? []).filter {
      query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
        || AgentFolders.agent($0.name)?.localizedCaseInsensitiveContains(query) == true
    }
    if rows.isEmpty {
      ContentUnavailableView(
        usage.running == nil ? "No scan yet" : "Scanning…", systemImage: "internaldrive",
        description: Text(
          (usage.scope == .agents
            ? "Scan measures the folders where coding agents keep sessions, logs and caches."
            : "Scan ranks the five largest folders by allocated bytes.")
            + " GaugeMage reads the disk only when you ask."
        ))
    } else {
      Table(rows.sorted(using: order), selection: $picked, sortOrder: $order) {
        TableColumn("Folder", value: \.name) { row in
          Label {
            Text(row.name)
              + Text(usage.scope == .agents ? AgentFolders.agent(row.name).map { "  " + $0 } ?? "" : "")
              .foregroundStyle(.secondary)
          } icon: {
            Image(systemName: "folder")
          }.lineLimit(1)
        }
        .width(min: 160, ideal: 280)
        TableColumn("Allocated", value: \.allocated) { row in
          Text(bytes(Double(row.allocated))).monospacedDigit().frame(
            maxWidth: .infinity, alignment: .trailing)
        }.width(min: 80, ideal: 100)
      }
      .denseTable()
      .contextMenu(forSelectionType: FolderSize.ID.self) { ids in
        if let name = ids.first {
          Button("Reveal in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([usage.scope.url(name)])
          }
        }
      }
    }
  }
}

/// The agent folders' total from the last scan, in the Agents footer. It scans only when asked.
private struct AgentFoldersStat: View {
  @ObservedObject var usage: FolderUsage
  let show: () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text("Agent folders").font(.ui(.caption)).foregroundStyle(.secondary)
      if usage.running == .agents {
        ProgressView().controlSize(.mini)
      } else if let report = usage.report(.agents) {
        Button(bytes(Double(report.largest.reduce(0) { $0 + $1.allocated }))) {
          usage.scope = .agents
          show()
        }
        .buttonStyle(.link).font(.ui(size: 12, weight: .medium)).monospacedDigit()
        .help("Scanned " + stamp(report.date) + ". Show each folder in Disk Space.")
      } else {
        Button("Measure") {
          usage.scope = .agents
          usage.start()
        }
        .controlSize(.mini).disabled(usage.running != nil)
        .help("Measure the folders where coding agents keep sessions, logs and caches")
      }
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
      }.controlSize(.small).fixedSize()
      if let error = usage.error {
        Text(error).font(.ui(.caption)).foregroundStyle(InstrumentTheme.warning)
      } else if let report = usage.displayed, usage.running == nil {
        Text(
          "Scanned " + stamp(report.date)
            + (report.skipped > 0
              ? " · \(report.skipped.formatted()) unreadable entries skipped" : "")
        )
        .font(.ui(.caption)).foregroundStyle(.secondary)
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
