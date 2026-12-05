import AppKit
import SwiftUI

/// The New Gauge sheet: describe a gauge, pick a local idea or ask the provider, preview, add.
struct Composer: View {
  @ObservedObject var model: Model
  let close: () -> Void
  @Environment(\.colorScheme) private var scheme
  @State private var wish = ""
  @State private var pane: String
  @State private var candidates = [Suggestion]()
  @State private var highlighted = 0
  @State private var draft: Recipe?
  @State private var picked: String?
  @State private var fields = [String: Double]()
  @State private var problem = ""
  @State private var reading = false
  private var skin: InstrumentTheme { InstrumentTheme(model.palette, dark: scheme == .dark) }

  init(model: Model, close: @escaping () -> Void) {
    self.model = model
    self.close = close
    _pane = State(initialValue: Model.builtInSignals.contains(model.view) ? model.view : "CPU")
  }

  private var choices: [Suggestion] {
    Array(candidates.lazy.filter { $0.matches(wish) }.prefix(6))
  }
  private var asking: String? {
    if case .asking(let client) = model.customWish { return client }
    return nil
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("New Gauge").font(.ui(.headline))
      WishField(
        text: $wish, monospaced: false, focusRequest: 1,
        completion: {
          guard draft == nil, choices.indices.contains(highlighted),
            choices[highlighted].text != wish
          else { return nil }
          return choices[highlighted].text
        },
        activate: {},
        move: { step in
          guard draft == nil, !choices.isEmpty else { return false }
          highlighted = max(0, min(choices.count - 1, highlighted + step))
          return true
        },
        submit: submit,
        dismiss: { false }
      ).frame(height: 22)
      if let draft {
        preview(draft)
      } else {
        ideas
      }
      Spacer(minLength: 0)
      HStack {
        if let asking {
          ProgressView().controlSize(.small)
          Text("Asking " + asking + "…").foregroundStyle(.secondary)
        } else if reading {
          ProgressView().controlSize(.small)
          Text("Reading file…").foregroundStyle(.secondary)
        } else if !problem.isEmpty {
          Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(
            InstrumentTheme.warning)
          Text(problem).lineLimit(2).textSelection(.enabled)
        }
        Spacer()
        Button("Cancel", action: close).keyboardShortcut(.cancelAction)
        if draft == nil && choices.isEmpty && !wish.trimmingCharacters(in: .whitespaces).isEmpty {
          Button("Ask " + model.provider) { ask() }.disabled(asking != nil)
        } else {
          Button("Add Gauge", action: save).keyboardShortcut(.defaultAction).disabled(draft == nil)
        }
      }.font(.ui(.callout))
    }
    .padding(20).frame(width: 520, height: 430)
    .onAppear(perform: refresh)
    .onChange(of: wish) { _, text in
      if text != picked { draft = nil }
      highlighted = 0
    }
    .onChange(of: model.customWish) { _, result in
      switch result {
      case .ready(let recipe, _):
        model.customWish = .idle
        pick(recipe, text: wish)
      case .failed(let message):
        model.customWish = .idle
        problem = message
      default: break
      }
    }
  }

  private var ideas: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(wish.isEmpty ? "Ideas" : "Matching ideas").font(.ui(.caption)).foregroundStyle(.secondary)
      VStack(spacing: 0) {
        ForEach(Array(choices.enumerated()), id: \.element.id) { i, item in
          Button {
            pick(item.recipe, text: item.text)
          } label: {
            HStack {
              Image(systemName: "waveform.path.ecg")
              Text(item.text)
              Spacer()
              Text(item.recipe.title).foregroundStyle(
                i == highlighted ? Color.white.opacity(0.8) : .secondary)
            }
            .foregroundStyle(i == highlighted ? Color.white : .primary)
            .padding(.horizontal, 8).padding(.vertical, 5).contentShape(Rectangle())
            .background(
              i == highlighted ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 5))
          }.buttonStyle(.plain).onHover { if $0 { highlighted = i } }
        }
        if choices.isEmpty {
          Text(
            "No local idea matches. Ask " + model.provider
              + " to draft this gauge. It receives only the text you typed."
          )
          .font(.ui(.callout)).foregroundStyle(.secondary).frame(
            maxWidth: .infinity, alignment: .leading
          )
          .padding(8)
        }
      }.padding(4).background(skin.well, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(skin.rule))
    }
  }

  @ViewBuilder private func preview(_ recipe: Recipe) -> some View {
    GroupBox {
      VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .firstTextBaseline) {
          Text(recipe.title).font(.ui(.headline))
          Spacer()
          Text(model.latest.map { recipe.display(recipe.value($0)) } ?? "—")
            .font(.ui(.title3, weight: .medium)).monospacedDigit()
        }
        Trace(
          frames: model.history, recipe: recipe, cursor: nil, color: skin.trace, skin: skin,
          scrub: { _ in }
        )
        .frame(height: 70).allowsHitTesting(false)
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
          GridRow {
            Text("Source").foregroundStyle(.secondary)
            Text(GaugeDetail.source(recipe)).lineLimit(1).truncationMode(.middle)
          }
          if recipe.sensor == .fileValue, !fields.isEmpty {
            GridRow {
              Text("Field").foregroundStyle(.secondary)
              Picker(
                "Field", selection: Binding(get: { draft?.field ?? "" }, set: { draft?.field = $0 })
              ) {
                ForEach(fields.keys.sorted(), id: \.self) { Text($0) }
              }.labelsHidden().fixedSize()
            }
          }
          GridRow {
            Text("Show in").foregroundStyle(.secondary)
            Picker("Show in", selection: $pane) {
              ForEach(Model.builtInSignals, id: \.self) { Text($0) }
            }.labelsHidden().fixedSize()
          }
        }.font(.ui(.callout))
      }.padding(4)
    }
  }

  private func refresh() {
    candidates = Wishes.suggestions(
      view: pane, process: model.latest?.processes.first?.name, query: "",
      names: Array(Set((model.latest?.processes ?? []).map(\.name))).sorted())
  }

  private func pick(_ requested: Recipe, text: String) {
    problem = ""
    picked = text
    wish = text
    guard requested.sensor == .fileValue else {
      draft = requested
      return
    }
    let panel = NSOpenPanel()
    panel.title = "Choose a local JSON measurement"
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let path = panel.url?.path else { return }
    reading = true
    Task {
      defer { reading = false }
      do {
        let numbers = try await Task.detached(priority: .utility) {
          try JSONReading.fields(JSONReading.lastObject(path))
        }.value
        guard let first = numbers.keys.sorted().first else {
          throw Failure("This file has no numeric fields.")
        }
        var recipe = requested
        recipe.file = path
        recipe.field = recipe.field.flatMap { numbers[$0] != nil ? $0 : nil } ?? first
        fields = numbers
        draft = recipe
      } catch { problem = error.localizedDescription }
    }
  }

  private func submit() {
    if draft != nil { return save() }
    if choices.indices.contains(highlighted) {
      return pick(choices[highlighted].recipe, text: choices[highlighted].text)
    }
    if !wish.trimmingCharacters(in: .whitespaces).isEmpty { ask() }
  }

  private func ask() {
    guard asking == nil else { return }
    problem = ""
    model.requestWidget(wish.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  private func save() {
    guard let draft else { return }
    do {
      let id = try model.save(draft, in: pane)
      model.view = Pane.gauge(id)
      close()
    } catch { problem = error.localizedDescription }
  }
}

/// The lower half of a gauge pane: its numbers over the window, where it shows, and its recipe.
struct GaugeDetail: View {
  @ObservedObject var model: Model
  let gauge: SavedGauge
  let detach: (Instrument, NSPoint?) -> Void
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
      } else {
        ContentUnavailableView(
          recipe.title, systemImage: "waveform.path.ecg", description: Text(Self.source(recipe)))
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
            isOn: Binding(
              get: { model.pins.contains(gauge.id) },
              set: { on in
                model.pins.removeAll { $0 == gauge.id }
                if on { model.pins.append(gauge.id) }
              }))
          Divider()
          Button("Float") { detach(.gauge(recipe), nil) }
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
