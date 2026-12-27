import AppKit
import SwiftUI

/// The lower half of a gauge pane: its numbers over the window, where it shows, and its recipe.
struct GaugeDetail: View {
  @ObservedObject var model: Model
  let gauge: SavedGauge
  let detach: (Instrument, NSPoint?) -> Void
  @Environment(\.colorScheme) private var scheme
  private var skin: InstrumentTheme { InstrumentTheme(model.palette, dark: scheme == .dark) }
  @State private var editing = false
  @State private var source = ""
  @State private var problem = ""
  @State private var removing = false

  static func source(_ r: Recipe) -> String {
    switch r.sensor {
    case .processCPU: return "CPU of " + r.processes.joined(separator: ", ")
    case .fileValue:
      return (r.field ?? "field") + " in "
        + (r.file.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "a JSON file")
    case .cpu: return "Total CPU"
    case .download: return "Download rate, all links"
    case .upload: return "Upload rate, all links"
    case .memory: return "Used memory"
    case .swap: return "Swap used"
    case .diskFree: return "Free space on the startup disk"
    case .diskRead: return "Disk reads"
    case .diskWrite: return "Disk writes"
    case .gpu: return "GPU utilization"
    case .battery: return "Battery charge"
    case .macPower: return "Power of the whole Mac"
    case .processPower: return "Power of " + r.processes.joined(separator: ", ")
    case .agentPower: return "Power of all agents, with all that they started"
    case .agentInstructions: return "Billions of instructions per second (GIPS) of all agents"
    case .agentEnergyPerInstruction: return "CPU energy per instruction of all agents, in nanojoules"
    case .agentPerformanceShare: return "Part of the agents' instructions that ran on the performance cores"
    case .agentMemory: return "Memory of all agents, with all that they started"
    case .agentWrites: return "What the agents that run now wrote to the SSD since they started"
    case .memoryBandwidth: return "Traffic of the unified memory. The chip counts it in steps, so it is an estimate"
    case .memoryStall: return "Part of their time awake that the performance cores wait for memory"
    case .performanceClock: return "Clock of the fastest performance cluster while it is active"
    case .gpuPower: return "Power of the GPU"
    case .gpuMemory: return "Unified memory that the GPU holds, for example for a local model"
    case .newProcesses: return "Processes that start on the whole Mac"
    case .spell: return r.spell?.note.isEmpty == false ? r.spell!.note : "A spell"
    }
  }

  private struct SourceRow: Identifiable {
    let id: String, now: Double?, average: Double?, peak: Double?
  }

  var body: some View {
    let recipe = gauge.recipe
    let samples = model.history.compactMap { r in recipe.value(r).map { (r.date, $0) } }
    let peak = samples.max { $0.1 < $1.1 }
    VStack(spacing: 0) {
      if recipe.sensor == .processCPU {
        Table(sources(recipe)) {
          TableColumn("Process") { row in Text(row.id).lineLimit(1) }.width(min: 160, ideal: 260)
          TableColumn("% CPU now") { row in
            Text(pct(row.now)).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
          }.width(min: 70, ideal: 84)
          TableColumn("Average") { row in
            Text(pct(row.average)).monospacedDigit().frame(
              maxWidth: .infinity, alignment: .trailing)
          }.width(min: 70, ideal: 84)
          TableColumn("Peak") { row in
            Text(pct(row.peak)).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
          }.width(min: 70, ideal: 84)
        }.denseTable()
      } else if let spell = recipe.spell {
        ScrollView {
          VStack(alignment: .leading, spacing: 10) {
            SpellState(model: model, wish: model.wish, gauge: gauge)
            SpellText(spell: spell, skin: skin, height: 260, columns: 90)
          }.padding(14)
        }
      } else {
        ContentUnavailableView(
          recipe.title, systemImage: Symbol.known(recipe.symbol), description: Text(Self.source(recipe)))
      }
      Divider()
      HStack(alignment: .top, spacing: 22) {
        Stat("Now", recipe.display(model.selected.flatMap(recipe.value)))
        Stat(
          "Average, 15 min",
          samples.isEmpty
            ? "—" : recipe.display(samples.reduce(0) { $0 + $1.1 } / Double(samples.count)))
        VStack(alignment: .leading, spacing: 2) {
          Text("Peak").font(.ui(.caption)).foregroundStyle(.secondary)
          if let peak {
            Button(recipe.display(peak.1) + " at " + timeFormat.string(from: peak.0)) {
              model.selection = peak.0
            }
            .buttonStyle(.link).font(.ui(size: 12, weight: .medium)).monospacedDigit()
            .help("Show this moment on the tracks")
          } else {
            Text("—").font(.ui(size: 12, weight: .medium))
          }
        }
        Stat("Low", recipe.display(samples.min { $0.1 < $1.1 }?.1))
        Spacer()
        // Finder's action menu: one control for everything that manages the gauge.
        Menu {
          Picker("Show In", selection: Binding(get: { recipe.owningPane }, set: move)) {
            ForEach(Model.builtInSignals, id: \.self) { Text($0).tag($0) }
            if recipe.owningPane == "Overview" { Text("Gauges Only").tag("Overview") }
          }
          Toggle(
            "Show in Menu Bar",
            isOn: Binding(get: { model.pins.contains(gauge.id) }, set: { model.pin(gauge.id, $0) }))
          Divider()
          Button("Float") { detach(.gauge(recipe), nil) }
          Button("Copy Recipe") { model.copy(gauge) }
          Button("Edit Recipe…") {
            source = recipe.json
            problem = ""
            editing = true
          }
          Divider()
          Button("Remove Gauge…", role: .destructive) { removing = true }
        } label: {
          Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Gauge actions")
      }
      .padding(.horizontal, 14).padding(.vertical, 9)
      .frame(maxWidth: .infinity, alignment: .leading).background(.bar)
    }
    .confirmationDialog("Remove " + recipe.title + "?", isPresented: $removing) {
      Button("Remove Gauge", role: .destructive) {
        try? model.remove(gauge.id)
        model.view = recipe.owningPane == "Overview" ? "CPU" : recipe.owningPane
      }
    } message: {
      Text("GaugeMage deletes the recipe file. Recorded history is not affected.")
    }
    .sheet(isPresented: $editing) {
      VStack(alignment: .leading, spacing: 10) {
        Text("Edit Recipe").font(.ui(.headline))
        TextEditor(text: $source).font(.system(size: 12, design: .monospaced))
          .frame(minHeight: 220).border(Color(nsColor: .separatorColor))
        HStack {
          if !problem.isEmpty {
            Text(problem).foregroundStyle(InstrumentTheme.warning).lineLimit(2)
          }
          Spacer()
          Button("Cancel") { editing = false }.keyboardShortcut(.cancelAction)
          Button("Save") {
            do {
              let edited = try JSONDecoder().decode(Recipe.self, from: Data(source.utf8))
              _ = try model.save(edited, in: edited.pane ?? recipe.owningPane, id: gauge.id)
              editing = false
            } catch { problem = error.localizedDescription }
          }.keyboardShortcut(.defaultAction)
        }
      }.padding(20).frame(width: 480, height: 340)
    }
  }

  /// One row per named process, from the per-name CPU rollup that the gauge itself reads.
  private func sources(_ recipe: Recipe) -> [SourceRow] {
    Array(Set(recipe.processes)).sorted().map { name in
      let values = model.history.compactMap { $0.processCPU[name] }
      return SourceRow(
        id: name, now: model.selected.map { $0.processCPU[name] ?? 0 },
        average: values.isEmpty ? nil : values.reduce(0, +) / Double(model.history.count),
        peak: values.max())
    }
  }

  private func move(_ pane: String) {
    do { _ = try model.save(gauge.recipe, in: pane, id: gauge.id) } catch {
      model.issue = error.localizedDescription
    }
  }
}

/// Whether a saved spell runs: a Cast button when the user did not approve it yet, or why its last run failed.
private struct SpellState: View {
  @ObservedObject var model: Model
  @ObservedObject var wish: WishSession
  let gauge: SavedGauge
  private var problem: String? {
    if case .failed(let problem, gauge.recipe) = wish.step { return problem }
    return model.problem(gauge)
  }
  var body: some View {
    if model.needsCast(gauge) {
      HStack {
        Text("This spell does not run yet. Read it, then cast it.")
        Spacer()
        Button("Cast") { wish.cast(gauge.recipe, id: gauge.id) }.disabled(wish.step == .casting(gauge.recipe))
      }.font(.ui(.callout))
    }
    if let problem {
      Label("The spell fizzled. " + problem, systemImage: "exclamationmark.triangle.fill")
        .foregroundStyle(InstrumentTheme.warning).font(.ui(.callout)).textSelection(.enabled)
    }
  }
}
