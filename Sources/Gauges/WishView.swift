import AppKit
import SwiftUI

/// Where wishes become gauges: the field, ideas, the spellbook, and the stage where the gauge appears.
/// The menu bar panel and the window's sheet show the same view.
struct WishView: View {
  @ObservedObject var model: Model
  @ObservedObject var wish: WishSession
  let skin: InstrumentTheme
  /// Opens a gauge in the window.
  let show: (String) -> Void
  let float: (Recipe) -> Void
  @State private var highlighted: Int?
  private static let numberOrigin = CGPoint(x: 12, y: 24)
  private static let numberFont = NSFont(name: Typeface.face(.bold), size: 30) ?? .boldSystemFont(ofSize: 30)

  init(model: Model, skin: InstrumentTheme, show: @escaping (String) -> Void, float: @escaping (Recipe) -> Void) {
    self.model = model
    self.wish = model.wish
    self.skin = skin
    self.show = show
    self.float = float
  }

  private var words: String { wish.text.trimmingCharacters(in: .whitespacesAndNewlines) }
  /// Without words: readings and spells that are ready for this Mac. With words: the ones that match.
  private var ideas: [Suggestion] {
    guard words.isEmpty else { return Array(Wishes.matches(words, model.latest).prefix(5)) }
    let new = Wishes.ideas(model.latest).filter { idea in
      !model.recipes.contains { $0.recipe.title == idea.recipe.title }
    }
    let short = !model.recipes.isEmpty
    return Array(new.filter { $0.recipe.spell == nil }.prefix(short ? 3 : 4))
      + new.filter { $0.recipe.spell != nil }.prefix(short ? 2 : 3)
  }
  /// What the agent gets: the user's words, or an example.
  private var questions: [String] {
    guard words.isEmpty else { return [words] }
    return wish.provider == nil ? [] : Array(Wishes.dreams(model.latest).prefix(model.recipes.isEmpty ? 3 : 2))
  }
  private var count: Int { ideas.count + questions.count }
  private var pick: Int? { highlighted ?? (words.isEmpty ? nil : 0) }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      field
      if wish.step == .idle {
        if words.isEmpty {
          Text(
            wish.provider.map { "Say it in your own words. If GaugeMage cannot measure it yet, \($0) writes a spell that can." }
              ?? "Say it in your own words. With Claude Code or Codex on this Mac, GaugeMage can grant any wish."
          ).font(.ui(.callout)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          if !model.recipes.isEmpty { spellbook }
        }
        ideaList
      } else {
        switch wish.step {
        case .failed, .fields: EmptyView()
        default: stage
        }
        details
      }
    }
    .onChange(of: wish.text) { _, _ in highlighted = nil }
  }

  // MARK: The field and what it offers

  private var field: some View {
    HStack(spacing: 8) {
      Image(systemName: "wand.and.sparkles").font(.ui(size: 15)).foregroundStyle(skin.trace)
      WishField(
        text: wish.text, type: wish.type,
        completion: {
          guard wish.step == .idle, let pick, ideas.indices.contains(pick), ideas[pick].text != wish.text else { return nil }
          return ideas[pick].text
        },
        move: { step in
          guard wish.step == .idle, count > 0 else { return false }
          highlighted = min(count - 1, max(0, (pick ?? (step > 0 ? -1 : count)) + step))
          return true
        },
        submit: submit,
        dismiss: {
          guard wish.step != .idle || !wish.text.isEmpty else { return false }
          wish.reset(clear: true)
          return true
        }
      ).frame(height: 18)
      if !wish.text.isEmpty {
        Button {
          wish.reset(clear: true)
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }.buttonStyle(.plain).accessibilityLabel("Clear")
      }
    }
    .padding(.horizontal, 10).padding(.vertical, 8)
    .background(skin.well, in: RoundedRectangle(cornerRadius: 8))
    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(skin.trace.opacity(0.7)))
  }

  private func submit() {
    switch wish.step {
    case .idle:
      if words.hasPrefix("{") { return wish.submit() }
      guard let pick else { return }
      choose(pick)
    case .spell(let recipe, let id): wish.cast(recipe, id: id)
    case .failed(let problem, let recipe?): wish.mend(recipe, problem)
    case .failed: wish.reset()
    case .made: wish.reset(clear: true)
    default: break
    }
  }

  private func choose(_ row: Int) {
    guard ideas.indices.contains(row) else {
      guard questions.indices.contains(row - ideas.count) else { return }
      wish.type(questions[row - ideas.count])
      return wish.submit()
    }
    let idea = ideas[row]
    wish.type(idea.text)
    wish.grant(idea.recipe)
  }

  private var ideaList: some View {
    VStack(alignment: .leading, spacing: 3) {
      let ideas = ideas, firstSpell = ideas.firstIndex { $0.recipe.spell != nil }
      if words.isEmpty { heading("Live on this Mac") }
      ForEach(Array(ideas.enumerated()), id: \.element.id) { i, idea in
        if words.isEmpty, i == firstSpell { heading("Ready to cast").padding(.top, 6) }
        row(i, symbol: idea.recipe.symbol, title: idea.text) {
          if idea.recipe.sensor == .spell || idea.recipe.sensor == .fileValue {
            Text(idea.recipe.sensor == .spell ? "Spell" : "File")
          } else {
            Text(idea.recipe.display(model.latest.flatMap(idea.recipe.value))).monospacedDigit()
          }
        }
      }
      if words.isEmpty, let provider = wish.provider {
        heading("Or anything else, written by " + provider).padding(.top, 6)
      }
      ForEach(Array(questions.enumerated()), id: \.element) { i, question in
        row(
          ideas.count + i, symbol: "wand.and.sparkles",
          title: words.isEmpty ? question : "Ask \(wish.provider ?? "your agent") for “\(question)”"
        ) { Text("New spell") }
      }
    }
  }

  private func row(_ i: Int, symbol: String?, title: String, @ViewBuilder detail: () -> some View) -> some View {
    Button {
      choose(i)
    } label: {
      HStack(spacing: 7) {
        Symbol(name: symbol).frame(width: 18)
        Text(title).lineLimit(1).truncationMode(.middle)
        Spacer(minLength: 8)
        detail().foregroundStyle(i == pick ? Color.white.opacity(0.85) : .secondary).lineLimit(1).fixedSize()
      }
      .font(.ui(.callout)).foregroundStyle(i == pick ? Color.white : .primary)
      .padding(.horizontal, 6).padding(.vertical, 4).contentShape(Rectangle())
      .background(i == pick ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 4))
    }
    .buttonStyle(.plain).padding(.horizontal, -6)
    .onHover { inside in if inside { highlighted = i } else if highlighted == i { highlighted = nil } }
  }

  private func heading(_ text: String) -> some View {
    Text(text).font(.ui(size: 11, weight: .semibold)).foregroundStyle(.secondary)
  }

  private var spellbook: some View {
    VStack(alignment: .leading, spacing: 3) {
      heading("Your spellbook")
      ForEach(model.recipes.prefix(6)) { gauge in
        GaugeRow(model: model, gauge: gauge, skin: skin, show: show, float: float)
      }
      if model.recipes.count > 6 {
        Button("\(model.recipes.count - 6) more in the window") { show(Pane.gauge(model.recipes[6].id)) }
          .buttonStyle(.link).font(.ui(.caption))
      }
    }
  }

  // MARK: The stage

  private var formed: (text: String, since: Date)? {
    guard case .made(let id, let value, let date) = wish.step,
      let recipe = model.recipes.first(where: { $0.id == id })?.recipe, value != nil
    else { return nil }
    return (recipe.display(value), date)
  }

  /// The dust drifts here while the wish is open. Then the gauge forms from it in the same place.
  private var stage: some View {
    ZStack(alignment: .topLeading) {
      if case .made(let id, let value, let date) = wish.step, let gauge = model.recipes.first(where: { $0.id == id }) {
        NewGauge(
          recipe: gauge.recipe, frames: model.history, first: value, since: date, skin: skin,
          origin: Self.numberOrigin, font: Self.numberFont)
      }
      Dust(skin: skin, form: formed, origin: Self.numberOrigin, font: Self.numberFont)
      if case .writing(let agent, let since) = wish.step {
        TimelineView(.periodic(from: since, by: 1)) { clock in
          Text("\(agent) writes your spell… \(max(0, Int(clock.date.timeIntervalSince(since)))) s").monospacedDigit()
        }.stageCaption()
      }
      if case .casting = wish.step { Text("Casting…").stageCaption() }
    }
    .frame(maxWidth: .infinity).frame(height: 104)
    .background(skin.well, in: RoundedRectangle(cornerRadius: 8))
    .clipShape(RoundedRectangle(cornerRadius: 8))
  }

  @ViewBuilder private var details: some View {
    switch wish.step {
    case .idle: EmptyView()
    case .writing:
      HStack {
        Text("It gets only your words.").foregroundStyle(.secondary)
        Spacer()
        Button("Cancel") { wish.reset() }
      }.font(.ui(.callout))
    case .casting: EmptyView()
    case .spell(let recipe, let id):
      if let spell = recipe.spell {
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 6) {
            Symbol(name: recipe.symbol).foregroundStyle(skin.trace)
            Text(recipe.title).font(.ui(.headline))
          }
          SpellText(spell: spell, skin: skin, height: 150, columns: 46)
          HStack {
            Text("Read it first. It runs only if you cast it.").foregroundStyle(.secondary)
            Spacer()
            Button("Cancel") { wish.reset(clear: true) }
            Button("Cast") { wish.cast(recipe, id: id) }.keyboardShortcut(.defaultAction)
          }.font(.ui(.callout))
        }
      }
    case .fields(let recipe, let numbers):
      VStack(alignment: .leading, spacing: 3) {
        heading("Numbers in " + (recipe.file.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "the file"))
        ScrollView {
          VStack(spacing: 0) {
            ForEach(numbers.keys.sorted(), id: \.self) { key in
              Button {
                var chosen = recipe
                (chosen.field, chosen.title) = (key, key.split(separator: ".").last.map(String.init) ?? key)
                wish.make(chosen, value: numbers[key])
              } label: {
                HStack {
                  Text(key).lineLimit(1).truncationMode(.middle)
                  Spacer()
                  Text(amount(numbers[key], "")).monospacedDigit().foregroundStyle(.secondary)
                }.font(.ui(.callout)).padding(.vertical, 3).contentShape(Rectangle())
              }.buttonStyle(.plain)
            }
          }
        }.frame(height: min(180, CGFloat(numbers.count) * 21))
      }
    case .failed(let problem, let recipe):
      VStack(alignment: .leading, spacing: 8) {
        Text(recipe == nil ? "No gauge came from this wish" : "The spell fizzled").font(.ui(.headline))
        Text(problem).font(.ui(.callout)).foregroundStyle(.secondary).textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
        HStack {
          Spacer()
          if let recipe, let provider = wish.provider {
            Button("Cancel") { wish.reset(clear: true) }
            Button("Let \(provider) Fix It") { wish.mend(recipe, problem) }.keyboardShortcut(.defaultAction)
          } else {
            Button("Change the Wish") { wish.reset() }.keyboardShortcut(.defaultAction)
          }
        }.font(.ui(.callout))
      }
    case .made(let id, _, _):
      if let gauge = model.recipes.first(where: { $0.id == id }) {
        HStack(spacing: 8) {
          Toggle("Show in Menu Bar", isOn: Binding(get: { model.pins.contains(id) }, set: { model.pin(id, $0) }))
          Spacer()
          Button("Float") { float(gauge.recipe) }.help("Keep this gauge on top of your other windows")
          Button("Open") { show(Pane.gauge(id)) }.help("Show this gauge in the window")
          Button("Undo") { wish.undo(id) }.help("Remove this gauge")
        }.font(.ui(.callout)).controlSize(.small)
      }
    }
  }
}

extension View {
  /// The line under the drifting dust.
  fileprivate func stageCaption() -> some View {
    font(.ui(.callout)).foregroundStyle(.secondary).padding(.bottom, 9)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
  }
}

/// An SF Symbol by name, or the wand when this macOS does not have it.
struct Symbol: View {
  let name: String?
  var body: some View { Image(systemName: Self.known(name)) }
  static func known(_ name: String?) -> String {
    guard let name, NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil else { return "wand.and.sparkles" }
    return name
  }
}

/// The gauge as it appears: the dust forms the number, then the graph draws itself.
private struct NewGauge: View {
  let recipe: Recipe, frames: [Reading], first: Double?, since: Date, skin: InstrumentTheme
  let origin: CGPoint, font: NSFont
  @State private var number: Bool
  @State private var graph: Bool
  @Environment(\.accessibilityReduceMotion) private var still

  init(
    recipe: Recipe, frames: [Reading], first: Double?, since: Date, skin: InstrumentTheme, origin: CGPoint, font: NSFont
  ) {
    (self.recipe, self.frames, self.first, self.since, self.skin) = (recipe, frames, first, since, skin)
    (self.origin, self.font) = (origin, font)
    // A panel that opens again later shows the gauge at once.
    let formed = Date().timeIntervalSince(since) > Dust.duration
    _number = State(initialValue: formed)
    _graph = State(initialValue: formed)
  }

  var body: some View {
    ZStack(alignment: .topLeading) {
      HStack {
        Text(recipe.title).font(.ui(size: 11, weight: .semibold))
        Spacer()
        Symbol(name: recipe.symbol)
      }.foregroundStyle(.secondary).padding(.horizontal, 12).padding(.top, 8).opacity(number ? 1 : 0)
      Text(recipe.display(frames.last.flatMap(recipe.value) ?? first)).font(Font(font)).lineLimit(1)
        .fixedSize().offset(x: origin.x, y: origin.y).opacity(number ? 1 : 0)
      Spark(recipe: recipe, frames: frames, skin: skin, first: first.map { (since, $0) }).frame(height: 30).padding(.horizontal, 12).padding(.bottom, 9)
        .mask(alignment: .leading) { Rectangle().scaleEffect(x: graph ? 1 : 0, anchor: .leading) }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
    .accessibilityElement(children: .combine)
    .task(id: since) {
      let age = Date().timeIntervalSince(since)
      guard !still, age < Dust.duration else {
        number = true
        graph = true
        return
      }
      try? await Task.sleep(for: .seconds(1.1 - min(1.1, age)))
      withAnimation(.easeOut(duration: 0.35)) { number = true }
      withAnimation(.easeOut(duration: 0.7).delay(0.15)) { graph = true }
    }
  }
}

/// A small line without axes, from the first value of the gauge to now.
struct Spark: View {
  let recipe: Recipe, frames: [Reading], skin: InstrumentTheme
  /// The value of the first run, from before the recorder had one.
  var first: (date: Date, value: Double)? = nil
  var body: some View {
    Canvas { ctx, size in
      var points = frames.compactMap { r in recipe.value(r).map { (r.date.timeIntervalSince1970, $0) } }
      if let first, frames.first.map({ $0.date < first.date }) ?? true, points.first.map({ $0.0 > first.date.timeIntervalSince1970 }) ?? true {
        points.insert((first.date.timeIntervalSince1970, first.value), at: 0)
      }
      guard let last = points.last, let first = points.first else { return }
      // A new gauge starts at the right and gets a full minute before its line stretches.
      let span = max(60, last.0 - first.0), start = last.0 - span, range = recipe.range(frames)
      func place(_ p: (Double, Double)) -> CGPoint {
        let share = min(1, max(0, (p.1 - range.lowerBound) / (range.upperBound - range.lowerBound)))
        return CGPoint(x: 2 + (size.width - 4) * (p.0 - start) / span, y: size.height - 2 - (size.height - 4) * share)
      }
      var line = Path()
      var before: Double?
      for p in points {
        if let before, p.0 - before < 9 { line.addLine(to: place(p)) } else { line.move(to: place(p)) }
        before = p.0
      }
      ctx.stroke(line, with: .color(skin.trace), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
      let end = place(last)
      ctx.fill(Path(ellipseIn: CGRect(x: end.x - 2, y: end.y - 2, width: 4, height: 4)), with: .color(skin.trace))
    }.accessibilityHidden(true)
  }
}

/// One gauge of the spellbook: its symbol, name, recent line and value.
struct GaugeRow: View {
  @ObservedObject var model: Model
  let gauge: SavedGauge, skin: InstrumentTheme
  let show: (String) -> Void
  let float: (Recipe) -> Void
  @State private var hover = false
  var body: some View {
    let recipe = gauge.recipe
    Button {
      if model.needsCast(gauge) { model.wish.review(gauge) } else { show(Pane.gauge(gauge.id)) }
    } label: {
      HStack(spacing: 7) {
        Symbol(name: recipe.symbol).frame(width: 18).foregroundStyle(skin.trace)
        Text(recipe.title).lineLimit(1)
        Spacer(minLength: 8)
        Spark(recipe: recipe, frames: model.history, skin: skin).frame(width: 64, height: 16)
        Text(model.needsCast(gauge) ? "Not cast" : recipe.display(model.latest.flatMap(recipe.value)))
          .monospacedDigit().foregroundStyle(model.needsCast(gauge) ? .secondary : .primary)
          .lineLimit(1).frame(minWidth: 70, alignment: .trailing)
      }
      .font(.ui(.callout)).padding(.horizontal, 6).padding(.vertical, 3).contentShape(Rectangle())
      .background(hover ? Color.primary.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 4))
    }
    .buttonStyle(.plain).padding(.horizontal, -6).onHover { hover = $0 }
    .help(model.problem(gauge) ?? recipe.spell?.note ?? GaugeDetail.source(recipe))
    .contextMenu {
      Toggle("Show in Menu Bar", isOn: Binding(get: { model.pins.contains(gauge.id) }, set: { model.pin(gauge.id, $0) }))
      Button("Float") { float(recipe) }
      Button("Copy Recipe") { model.copy(gauge) }
      Divider()
      Button("Remove") { try? model.remove(gauge.id) }
    }
  }
}

/// A spell as the user reads it: what it measures, its script, and what it can reach.
struct SpellText: View {
  let spell: Spell, skin: InstrumentTheme
  /// The script scrolls above this height.
  let height: CGFloat
  /// About how many characters fit in a line.
  let columns: Int

  static func span(_ seconds: Int) -> String {
    seconds < 120 ? "\(seconds) s" : seconds < 7200 ? "\(seconds / 60) min" : "\(seconds / 3600) h"
  }
  private var lines: Int { spell.script.split(separator: "\n", omittingEmptySubsequences: false).reduce(0) { $0 + 1 + $1.count / columns } }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if !spell.note.isEmpty {
        Text(spell.note).font(.ui(.callout)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      ScrollView {
        Text(spell.script).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading).padding(8)
      }
      .frame(height: min(height, CGFloat(lines) * 14 + 18))
      .background(skin.well, in: RoundedRectangle(cornerRadius: 4))
      Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
        // The user approves these folders, so each one has its own line and is never cut.
        ForEach(spell.reads, id: \.self) { read in
          fact("folder", "Reads " + read, whole: true).gridCellColumns(2)
        }
        if spell.reads.isEmpty {
          GridRow {
            fact("folder", "Reads none of your files")
            fact("lock", "Cannot change files or apps")
          }
        }
        GridRow {
          fact(
            spell.network ? "network" : "network.slash",
            !spell.network ? "Stays off the network" : spell.reads.isEmpty ? "Uses the network" : "Can send what it reads")
          fact(spell.reads.isEmpty ? "clock" : "lock", spell.reads.isEmpty ? runs : "Cannot change files or apps")
        }
        if !spell.reads.isEmpty { fact("clock", runs) }
      }.font(.ui(.caption))
    }
  }
  private var runs: String { "Runs every " + Self.span(spell.every) }
  private func fact(_ symbol: String, _ text: String, whole: Bool = false) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 5) {
      Image(systemName: symbol).frame(width: 14)
      Text(text).lineLimit(whole ? nil : 1).fixedSize(horizontal: false, vertical: whole)
    }.foregroundStyle(.secondary).help(text)
  }
}
