import SwiftUI

struct Trace: View {
  let frames: [Reading], recipe: Recipe, cursor: Date?, color: Color, skin: InstrumentTheme
  var scrub: (Date) -> Void
  var body: some View {
    GeometryReader { geo in
      Canvas { ctx, size in
        let vals = frames.map(recipe.value)
        let ceiling = recipe.sensor.percent ? 100 : max(1, vals.compactMap { $0 }.max() ?? 1)
        let w = size.width - 7
        let h = size.height - 9
        let start = frames.first?.date.timeIntervalSince1970 ?? 0
        let duration = max(1, (frames.last?.date.timeIntervalSince1970 ?? start) - start)
        skin.drawGrid(ctx, size)
        var line = Path()
        var fill = Path()
        var previous: Reading?
        var endX: CGFloat?
        func completeArea() {
          if let endX {
            fill.addLine(to: CGPoint(x: endX, y: 4 + h))
            fill.closeSubpath()
          }
        }
        for (r, v) in zip(frames, vals) {
          guard let v else {
            completeArea()
            previous = nil
            endX = nil
            continue
          }
          let x = 3 + w * (r.date.timeIntervalSince1970 - start) / duration
          let y = 4 + h * (1 - min(1, max(0, v / ceiling)))
          let pt = CGPoint(x: x, y: y)
          if previous == nil || r.session != previous?.session
            || r.date.timeIntervalSince(previous!.date) > 9
          {
            completeArea()
            line.move(to: pt)
            fill.move(to: CGPoint(x: x, y: 4 + h))
            fill.addLine(to: pt)
          } else {
            line.addLine(to: pt)
            fill.addLine(to: pt)
          }
          if recipe.chart == "bars" {
            ctx.fill(Path(CGRect(x: x - 1, y: y, width: 2, height: 4 + h - y)), with: .color(color))
          }
          previous = r
          endX = x
        }
        completeArea()
        if recipe.chart == "area" { ctx.fill(fill, with: .color(color.opacity(0.16))) }
        if recipe.chart != "bars" {
          ctx.stroke(line, with: .color(color), lineWidth: skin.name == "Graphite" ? 2.8 : 1.65)
        }
        if let target = cursor ?? frames.last?.date,
          let i = frames.lastIndex(where: { $0.date <= target }), let v = vals[i]
        {
          let x = 3 + w * (frames[i].date.timeIntervalSince1970 - start) / duration
          let y = 4 + h * (1 - min(1, max(0, v / ceiling)))
          var mark = Path()
          mark.move(to: CGPoint(x: x, y: 4))
          mark.addLine(to: CGPoint(x: x, y: 4 + h))
          ctx.stroke(
            mark, with: .color(skin.muted), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
          ctx.fill(
            Path(ellipseIn: CGRect(x: x - 2.6, y: y - 2.6, width: 5.2, height: 5.2)),
            with: .color(color))
        }
      }.contentShape(Rectangle()).gesture(
        DragGesture(minimumDistance: 0).onChanged { event in
          guard let first = frames.first, let last = frames.last else { return }
          let f = min(1, max(0, (event.location.x - 3) / max(1, geo.size.width - 7)))
          let t = first.date.addingTimeInterval(last.date.timeIntervalSince(first.date) * f)
          if let frame = frames.min(by: {
            abs($0.date.timeIntervalSince(t)) < abs($1.date.timeIntervalSince(t))
          }) {
            scrub(frame.date)
          }
        })
    }.accessibilityLabel(recipe.title + " history")
  }
}

struct Inspector: View {
  @Environment(\.colorScheme) private var scheme
  private var skin: InstrumentTheme { InstrumentTheme(model.palette, dark: scheme == .dark) }
  @ObservedObject var model: Model
  var initialWidget: String? = nil
  let settings: () -> Void, quit: () -> Void
  let detach: (Instrument, NSPoint?) -> Void
  @State private var showingMinute = false
  @State private var draft: Recipe?
  @State private var editID: String?
  @State private var editing = false
  @State private var source = ""
  @State private var problem = ""
  @State private var wish = ""
  @State private var suggesting = false
  @State private var highlighted = 0
  @State private var wishFocus = 0
  @State private var candidates = [Suggestion]()
  @State private var generating = false
  @State private var previewedWish: Recipe?
  private var pendingProvider: String? {
    if case .asking(let client) = model.customWish { return client }
    return nil
  }
  private func clearPreviewedWish() {
    if case .ready(let recipe, _) = model.customWish, previewedWish == recipe {
      model.customWish = .idle
    }
    previewedWish = nil
  }
  @State private var filePreview: [String: Double] = [:]
  @State private var scrollTarget: String?
  private var choices: [Suggestion] {
    Array(candidates.lazy.filter { $0.matches(wish) }.prefix(5))
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text("GaugeMage").font(skin.heading)
        Spacer()
        Text(
          "\(ProcessInfo.processInfo.processorCount) cores · "
            + String(
              format: "%.0f GiB", Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824)
        ).font(.caption).monospacedDigit()
        Button(action: settings) { Image(systemName: "gearshape") }.help("Settings")
          .accessibilityLabel("Settings")
        Menu {
          Button("Settings…", action: settings).keyboardShortcut(",")
          Button("Quit GaugeMage", action: quit)
        } label: {
          Image(systemName: "ellipsis.circle")
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("GaugeMage menu")
      }
      .buttonStyle(.plain)
      .foregroundStyle(skin.mastheadInk)
      .padding(.horizontal, 12).padding(.vertical, 7)
      .background(skin.mastheadPaper).padding(.horizontal, -12).padding(.top, -12)
      let finding = model.finding
      HStack {
        VStack(alignment: .leading, spacing: 3) {
          Text(finding.0).font(skin.heading).foregroundStyle(skin.ink)
          Text(finding.1).font(.caption).foregroundStyle(skin.muted)
        }
        Spacer()
        if let r = model.selected, !model.stale {
          if r.pressure >= 2, r.pressure >= 4 || r.thermal < 2, model.view != "Memory" {
            Button("Memory ›") { navigate("Memory") }.buttonStyle(.bordered)
          } else if r.thermal >= 2, r.pressure < 4, model.view != "Overview" {
            Button("Overview ›") { navigate("Overview") }.buttonStyle(.bordered)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Picker("Signal", selection: Binding(get: { model.view }, set: navigate)) {
        ForEach(["Overview"] + Model.builtInSignals, id: \.self) { Text($0).tag($0) }
      }.labelsHidden().pickerStyle(.segmented)
      ScrollViewReader { scroll in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 8) {
            if let draft {
              widgetEditor(draft).id("draft")
              Divider()
            }
            if let r = model.selected {
              if model.view == "Overview" {
                systemRows(r)
                Divider()
              }
              switch model.view {
              case "Network": network(r)
              case "Memory": memory(r)
              case "Disk Space": diskSpace(r)
              default: cpu(r)
              }
            } else {
              ProgressView("Waiting for the recorder…").frame(maxWidth: .infinity).padding()
            }
            ForEach(model.recipes.filter { $0.recipe.owningPane == model.view }) { widget in
              VStack(alignment: .leading, spacing: 4) {
                Divider()
                if let r = model.selected { chart(widget.recipe, r) }
                else { Text(widget.recipe.title).bold() }
                HStack {
                  Button("Edit recipe") {
                    editID = widget.id
                    draft = widget.recipe
                    source = widget.recipe.json
                    filePreview = [:]
                    editing = true
                    scrollTarget = "draft"
                  }.disabled(draft != nil || generating)
                  Spacer()
                  Button("Remove widget", role: .destructive) {
                    do {
                      try model.remove(widget.id)
                      if editID == widget.id { discardDraft() }
                    } catch { problem = error.localizedDescription }
                  }.accessibilityLabel("Remove " + widget.recipe.title + " widget")
                }
              }.id(widget.id)
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.scrollIndicators(.never, axes: .vertical)
          .onAppear {
            if let initialWidget,
              model.recipes.contains(where: { $0.id == initialWidget && $0.recipe.owningPane == model.view })
            { scroll.scrollTo(initialWidget, anchor: .top) }
          }
          .onChange(of: scrollTarget) { _, target in
            guard let target else { return }
            scroll.scrollTo(target, anchor: .top)
            scrollTarget = nil
          }
          .id(model.view)
      }
      if !problem.isEmpty || model.issue != nil {
        Text(problem.isEmpty ? model.issue ?? "" : problem).font(.caption).foregroundStyle(.orange)
          .textSelection(.enabled)
      }
      if case .ready(let recipe, let pane) = model.customWish, pane == model.view,
        draft == nil || previewedWish != recipe {
        HStack {
          Button("Preview " + recipe.title) { preview(recipe, custom: true) }
          Spacer()
          Button("Dismiss") { model.customWish = .idle }
        }
      } else if case .failed(let message) = model.customWish {
        HStack {
          Text(message).font(.caption)
          Spacer()
          Button("Dismiss") { model.customWish = .idle }
        }
      }
      Divider()
      if suggesting && !choices.isEmpty {
        VStack(alignment: .leading, spacing: 1) {
          HStack {
            Text("Widget ideas")
            Spacer()
            Text("↑↓ choose   ⇥ complete   ↩ add")
          }.font(.caption).foregroundStyle(skin.muted)
          ForEach(Array(choices.enumerated()), id: \.element.id) { i, item in
            Button {
              addIdea(item.recipe)
            } label: {
              HStack {
                Image(systemName: "waveform.path.ecg").foregroundStyle(skin.muted)
                Text(item.text).foregroundStyle(skin.ink)
                Spacer()
                if i == highlighted { Image(systemName: "return").foregroundStyle(skin.muted) }
              }.padding(.horizontal, 6).padding(.vertical, 3).contentShape(Rectangle())
            }
            .buttonStyle(.plain).background(
              i == highlighted ? skin.trace.opacity(0.16) : .clear,
              in: RoundedRectangle(cornerRadius: 4))
          }
          if !wish.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !choices.contains(where: { $0.text.caseInsensitiveCompare(wish) == .orderedSame })
          {
            Button("Ask " + model.provider + " for this wish") { submit(exact: true) }
              .font(.caption)
          }
        }.font(.system(size: 12))
      } else if suggesting && !wish.isEmpty && !generating {
        Text("No local match. Press Return to ask " + model.provider + ".")
          .font(.caption).foregroundStyle(skin.muted)
      }
      HStack {
        Button {
          refreshSuggestions()
          wishFocus += 1
        } label: {
          Label("Ideas", systemImage: "wand.and.stars")
        }.buttonStyle(.bordered)
          .help("Browse widget ideas").accessibilityLabel("Browse widget ideas")
        WishField(
          text: $wish, monospaced: skin.design == .monospaced, focusRequest: wishFocus,
          completion: {
            guard suggesting, !wish.isEmpty, choices.indices.contains(highlighted),
              choices[highlighted].text != wish
            else { return nil }
            return choices[highlighted].text
          }, activate: refreshSuggestions,
          move: { step in
            guard suggesting, !choices.isEmpty else { return false }
            highlighted = max(0, min(choices.count - 1, highlighted + step))
            return true
          }, submit: { submit() },
          dismiss: {
            guard suggesting else { return false }
            suggesting = false
            return true
          }
        ).frame(height: 20)
        if generating || pendingProvider != nil {
          Text(pendingProvider.map { "Asking " + $0 + "…" } ?? "Reading file…").font(.caption)
          ProgressView().controlSize(.small)
        } else {
          Button {
            submit()
          } label: {
            Image(systemName: "arrow.turn.down.left")
          }.help("Submit wish").accessibilityLabel("Submit wish")
        }
      }.controlSize(.small)
        .padding(5)
        .background(skin.well, in: RoundedRectangle(cornerRadius: skin.radius))
      HStack {
        Text(model.stale ? "Recorder overdue" : "Local recorder")
        Spacer()
        Text("2 s sampling · 15 min view · 24 h journal")
      }.font(.caption2).foregroundStyle(skin.muted)
    }.font(skin.bodyFont).controlSize(.small)
      .padding(12).frame(width: 545, height: 610).background(skin.paper)
      .onChange(of: model.customWish) { _, result in
        if case .ready(let recipe, let pane) = result, pane == model.view, draft == nil, recipe.sensor != .fileValue {
          preview(recipe, custom: true)
        }
      }
      .onExitCommand {
        if suggesting {
          suggesting = false
        }
      }
      .onChange(of: model.view) { _, _ in
        suggesting = false
        draft = nil
        editing = false
        problem = ""
      }
  }
  private func discardDraft() {
    clearPreviewedWish()
    draft = nil
    editID = nil
    editing = false
    problem = ""
  }
  private func addIdea(_ recipe: Recipe) {
    if recipe.sensor == .fileValue { preview(recipe); return }
    do {
      scrollTarget = try model.save(recipe, in: model.view)
      suggesting = false
      wish = ""
      problem = ""
    } catch { problem = error.localizedDescription }
  }
  @ViewBuilder private func widgetEditor(_ recipe: Recipe) -> some View {
    if let reading = model.selected { chart(recipe, reading) }
    else { Text(recipe.title).bold() }
    if recipe.sensor == .fileValue {
      info("File", recipe.file.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Choose a file")
      if !editing, !filePreview.isEmpty {
        Picker("Numeric field", selection: Binding(get: { draft?.field ?? "" }, set: { draft?.field = $0 })) {
          ForEach(filePreview.keys.sorted(), id: \.self) { Text($0) }
        }
        info("File preview", recipe.display(filePreview[recipe.field ?? ""]))
      }
    }
    if recipe.sensor == .processCPU { info("Processes", recipe.processes.joined(separator: ", ")) }
    if editing {
      TextEditor(text: $source).font(.system(size: 11, design: .monospaced)).frame(height: 110)
    }
    HStack {
      if !editing {
        Button("Edit recipe") { source = recipe.json; editing = true }
      }
      Button("Discard", action: discardDraft)
      Spacer()
      Button(editID == nil ? "Add to " + model.view : "Save changes") {
        do {
          let result = editing ? try JSONDecoder().decode(Recipe.self, from: Data(source.utf8)) : recipe
          scrollTarget = try model.save(result, in: model.view, id: editID)
          discardDraft()
        } catch { problem = error.localizedDescription }
      }.buttonStyle(.borderedProminent)
    }
  }
  private func navigate(_ key: String) {
    model.view = key
    draft = nil
    editID = nil
    editing = false
    problem = ""
    suggesting = false
  }
  private func refreshSuggestions() {
    candidates = Wishes.suggestions(
      view: model.view, process: model.selected?.processes.first?.name, query: "",
      names: Array(Set((model.selected?.processes ?? []).map(\.name))).sorted())
    highlighted = 0
    suggesting = true
  }
  private func preview(_ requested: Recipe, custom: Bool = false) {
    guard draft == nil, !generating else {
      problem = "Save or discard the current preview before opening another."
      return
    }
    let pane = model.view
    var recipe = requested
    if recipe.sensor == .fileValue {
      let panel = NSOpenPanel()
      panel.title = "Choose a local JSON measurement"
      panel.canChooseDirectories = false
      panel.allowsMultipleSelection = false
      NotificationCenter.default.post(name: .gaugeFilePicker, object: true)
      defer { NotificationCenter.default.post(name: .gaugeFilePicker, object: false) }
      guard panel.runModal() == .OK, let path = panel.url?.path else { return }
      suggesting = false
      generating = true
      Task {
        defer { generating = false }
        do {
          let numbers = try await Task.detached(priority: .utility) {
            try JSONReading.fields(JSONReading.lastObject(path))
          }.value
          guard pane == model.view else { return }
          guard let first = numbers.keys.sorted().first else {
            throw Failure("This file has no numeric fields.")
          }
          recipe.file = path
          recipe.field = recipe.field.flatMap { numbers[$0] != nil ? $0 : nil } ?? first
          filePreview = numbers
          previewedWish = custom ? requested : nil
          draft = recipe
          scrollTarget = "draft"
          editID = nil
          wish = ""
          editing = false
          problem = ""
        } catch { problem = error.localizedDescription }
      }
      return
    }
    previewedWish = custom ? requested : nil
    filePreview = [:]
    draft = recipe
    scrollTarget = "draft"
    editID = nil
    wish = ""
    suggesting = false
    editing = false
    problem = ""
  }
  private func submit(exact: Bool = false) {
    guard !generating else { return }
    if !exact && suggesting && choices.indices.contains(highlighted) {
      addIdea(choices[highlighted].recipe)
      return
    }
    let request = wish.trimmingCharacters(in: .whitespacesAndNewlines)
    if request.isEmpty {
      refreshSuggestions()
      return
    }
    if let local = candidates.first(where: {
      $0.text.caseInsensitiveCompare(request) == .orderedSame
    }) {
      addIdea(local.recipe)
      return
    }
    suggesting = false
    problem = ""
    model.requestWidget(request)
  }
  private func info(_ name: String, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(name).foregroundStyle(skin.muted)
      Spacer()
      Text(value).monospacedDigit().lineLimit(2).foregroundStyle(skin.ink)
    }
  }
  private func handle(_ instrument: Instrument) -> some View {
    TearOffHandle(instrument: instrument, detach: detach).frame(
      width: instrument == .chip ? 126 : 24, height: 28)
  }
  @ViewBuilder private func chart(_ recipe: Recipe, _ r: Reading, chip: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(recipe.title).bold()
        Spacer()
        handle(.gauge(recipe))
        if model.selection != nil {
          Text("Viewing " + timeFormat.string(from: r.date)).font(.caption).monospacedDigit()
          Button("Return to live") { model.selection = nil }.buttonStyle(.bordered)
        } else {
          Text((model.stale ? "Last sample " : "Live ") + timeFormat.string(from: r.date))
            .font(.caption).monospacedDigit().foregroundStyle(skin.muted)
        }
        if chip { handle(.chip) }
      }
      HStack {
        if recipe.sensor.percent, let amount = recipe.value(r) {
          if skin.name == "Ember" {
            EmberMeter(value: amount)
          }
        }
        Text(recipe.display(recipe.value(r))).font(
          .system(
            size: skin.name == "Graphite" ? 36 : 25,
            weight: skin.name == "Graphite" ? .black : .medium, design: skin.design)
        )
        .monospacedDigit().fixedSize()
        .padding(.horizontal, skin.name == "Graphite" ? 6 : 0)
        .foregroundStyle(skin.name == "Graphite" ? skin.paper : skin.ink)
        .background(skin.name == "Graphite" ? skin.ink : .clear)
        VStack(spacing: 2) {
          HStack(spacing: 2) {
            Trace(
              frames: model.history, recipe: recipe, cursor: model.selection, color: skin.trace,
              skin: skin
            ) {
              model.selection = $0
            }.frame(height: 54)
            if recipe.sensor.percent {
              VStack(alignment: .trailing) {
                Text("100%")
                Spacer()
                Text("0%")
              }.font(.caption2).monospacedDigit().foregroundStyle(skin.muted).frame(height: 54)
            }
          }
          HStack {
            Text(model.history.first.map { timeFormat.string(from: $0.date) } ?? "")
            Spacer()
            Text(model.history.last.map { timeFormat.string(from: $0.date) } ?? "")
          }.padding(.leading, 3).padding(.trailing, recipe.sensor.percent ? 31 : 4)
            .foregroundStyle(skin.muted).font(.caption2).monospacedDigit()
        }
      }
    }.padding(8).foregroundStyle(skin.ink).background(skin.well, in: RoundedRectangle(cornerRadius: skin.radius))
  }
  @ViewBuilder private func cpu(_ r: Reading) -> some View {
    if model.view == "CPU" {
      DisclosureGroup("What happened just now?", isExpanded: $showingMinute) {
        if showingMinute {
          RecentMinute(frames: model.history, end: model.selection ?? model.chipEnd ?? r.date)
        }
      }
    }
    chart(
      Recipe(title: "CPU load", sensor: .cpu, chart: skin.name == "Phosphor" ? "bars" : "area"), r,
      chip: true)
    info(
      "User / system / idle",
      pct(r.user) + "  /  " + pct(r.system) + "  /  " + pct(max(0, 100 - r.cpu)))
    HStack {
      Text(ChipHardware.current.name).font(skin.heading).foregroundStyle(skin.ink)
      Spacer()
      Text("Per-core history in chip meter").font(.caption).foregroundStyle(skin.muted)
    }
    VStack(spacing: 2) {
      ForEach(ChipHardware.current.groups(for: r.cores.count), id: \.title) { bank in
        let average =
          bank.ids.isEmpty ? nil : bank.ids.reduce(0) { $0 + r.cores[$1] } / Double(bank.ids.count)
        clusterRow(
          bank.title, count: "\(bank.ids.count) cores", value: average, clock: bank.clock(r))
      }
      HStack(spacing: 0) {
        clusterRow(
          "GPU", count: ChipHardware.current.gpuCores.map { "\($0)-core" } ?? "", value: r.gpu,
          clock: ""
        )
        .overlay(alignment: .trailing) {
          handle(.gauge(Recipe(title: "GPU utilization", sensor: .gpu)))
        }
      }
    }
    if let peak = model.history.max(by: { $0.cpu < $1.cpu }) {
      Button("Peak " + pct(peak.cpu) + " at " + timeFormat.string(from: peak.date) + "  ›") {
        model.selection = peak.date
      }
    }
    processTable(
      r.processes.sorted { $0.cpu > $1.cpu },
      title: "Measured contributors · " + timeFormat.string(from: r.date))
  }
  private func clusterRow(_ name: String, count: String, value: Double?, clock: String) -> some View
  {
    HStack(spacing: 7) {
      HStack(spacing: 4) {
        Text(name).bold()
        Text(count).foregroundStyle(skin.muted)
      }.frame(width: 172, alignment: .leading)
      LoadScale(value: value, skin: skin, gpu: name == "GPU").background(skin.paper)
      Text(pct(value)).bold().frame(width: 48, alignment: .trailing)
      Text(clock).foregroundStyle(skin.muted).frame(width: 65, alignment: .trailing)
        .help(clock == "—" ? "Clock unavailable" : CoreBank.clockHelp)
    }.font(.system(size: 11)).monospacedDigit().frame(height: 19)
  }
  private func processTable(_ rows: [ProcRow], title: String = "Process") -> some View {
    VStack(spacing: 0) {
      HStack {
        Text(title)
        Spacer()
        Text("PID").frame(width: 45, alignment: .trailing)
        Text("CPU · Mac").frame(width: 80, alignment: .trailing)
        Text("Resident").frame(width: 82, alignment: .trailing)
      }.modifier(TableHeading(skin: skin))
      ForEach(Array(rows.prefix(8))) { p in
        Divider()
        Button {
          preview(Recipe(title: p.name + " CPU", sensor: .processCPU, processes: [p.name]))
        } label: {
          HStack {
            Text(p.name).lineLimit(1)
            Spacer()
            Text(String(p.pid)).frame(width: 45, alignment: .trailing)
            Text(pct(p.cpu)).frame(width: 80, alignment: .trailing)
            Text(bytes(p.resident)).frame(width: 82, alignment: .trailing)
          }.monospacedDigit().foregroundStyle(skin.ink).padding(.vertical, 3).contentShape(Rectangle())
        }.buttonStyle(.plain).help("Preview CPU gauge for " + p.name)
      }
    }
  }
  @ViewBuilder private func memory(_ r: Reading) -> some View {
    chart(Recipe(title: "Used memory", sensor: .memory), r)
    info("Wired / compressed", bytes(r.wired) + " / " + bytes(r.compressed))
    info("Swap used", bytes(r.swap))
    processTable(r.processes.sorted { $0.resident > $1.resident })
  }
  @ViewBuilder private func diskSpace(_ r: Reading) -> some View {
    if let capacity = r.diskCapacity, capacity > 0, let free = r.diskFree,
      (0...capacity).contains(free)
    {
      let used = capacity - free
      info("Used / total", bytes(used) + " / " + bytes(capacity))
      ProgressView(value: used / capacity).progressViewStyle(.linear)
        .accessibilityLabel("Startup storage used").accessibilityValue(pct(100 * used / capacity))
    }
    chart(Recipe(title: "Free disk space", sensor: .diskFree, chart: "line"), r)
    info("Disk reads", rate(r.diskRead))
    info("Disk writes", rate(r.diskWrite))
    if model.selection == nil { FolderUsageView(usage: model.folderUsage) }
  }
  @ViewBuilder private func network(_ r: Reading) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text("Network throughput").bold()
        Spacer()
        handle(.network)
        Button(model.selection == nil ? "Live" : "Return to live") { model.selection = nil }
      }
      HStack {
        Text("↓ " + rate(r.rx)).foregroundStyle(skin.trace)
        Text("↑ " + rate(r.tx)).foregroundStyle(skin.secondary)
        Spacer()
        Text(r.links == nil ? r.interface : "All active links").font(.caption)
      }
      .font(.system(size: 21, weight: .semibold, design: skin.design)).monospacedDigit()
      NetworkTrace(frames: model.history, selected: r.date, skin: skin) { model.selection = $0 }
      HStack {
        Text(model.history.first.map { timeFormat.string(from: $0.date) } ?? "")
        Spacer()
        Text(model.history.last.map { timeFormat.string(from: $0.date) } ?? "")
      }.font(.caption2).foregroundStyle(skin.muted)
    }.padding(8).foregroundStyle(skin.ink).background(skin.well, in: RoundedRectangle(cornerRadius: skin.radius))
    if model.selection == nil { LatencyView(device: r.defaultDevice, stale: model.stale) }
    if let route = r.routeLabel { info("Default route", route) }
    if let links = r.links {
      if links.isEmpty { Text("No active network links").foregroundStyle(skin.muted) }
      ForEach(links) { link in
        NetworkRateRow(
          name: link.transport + " (" + link.device + ")", down: link.down,
          up: link.up, labelColor: skin.muted)
      }
    } else {
      info("Recorded interface", r.networkLabel)
    }
    info("Received / sent on recorded links", bytes(r.received) + " / " + bytes(r.sent))
    NetworkProcesses(sample: r.traffic, time: r.date, skin: skin)
  }
  @ViewBuilder private func systemRows(_ r: Reading) -> some View {
    Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
      GridRow {
        info("Memory", bytes(r.memory))
        info("GPU", pct(r.gpu))
      }
      GridRow {
        info("Disk free", bytes(r.diskFree))
        info("Disk R/W", rate(r.diskRead) + " · " + rate(r.diskWrite))
      }
      GridRow {
        info("Network ↓↑", rate(r.rx) + " · " + rate(r.tx))
        info("Battery", pct(r.battery))
      }
      GridRow {
        info("Thermal", ["Nominal", "Fair", "Serious", "Critical"][min(3, max(0, r.thermal))])
        info("Swap", bytes(r.swap))
      }
    }.font(.caption)
  }
}
