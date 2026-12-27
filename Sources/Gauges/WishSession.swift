import AppKit
import SwiftUI

/// One wish, from its words to a gauge. The model keeps it, so it goes on when the panel closes.
final class WishSession: ObservableObject {
  enum Step: Equatable {
    case idle
    /// The agent writes a spell.
    case writing(String, since: Date)
    /// The user reads the spell. `id` is set when the gauge already exists.
    case spell(Recipe, id: String?)
    /// The first run.
    case casting(Recipe)
    /// The user picks a number from a JSON file.
    case fields(Recipe, [String: Double])
    /// The gauge exists. `value` is its first number.
    case made(String, value: Double?, at: Date)
    /// `recipe` is set when a spell failed, so the agent can mend it.
    case failed(String, Recipe?)
  }
  @Published var text = ""
  @Published private(set) var step = Step.idle
  private unowned let model: Model
  private var question: Wishes.Question?
  /// The words that the agent got, for a second attempt.
  private var asked = ""
  init(model: Model) { self.model = model }

  /// The installed agent that answers: the user's choice, or the other one when only that is installed.
  var provider: String? {
    [model.provider, "Claude Code", "Codex"].first { Wishes.providerExecutable($0) != nil }
  }

  /// New words end the last wish, so the field always describes what is below it.
  func type(_ words: String) {
    guard words != text else { return }
    text = words
    if step != .idle { reset() }
  }

  func reset(clear: Bool = false) {
    question?.cancel()
    question = nil
    step = .idle
    if clear { text = "" }
  }

  /// Clears a wish that came true, once the user leaves it. A wish in progress stays.
  func finish() {
    if case .made = step { reset(clear: true) }
  }

  /// A pasted recipe is a wish that somebody else already worked out.
  func submit() {
    let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !words.isEmpty else { return }
    if words.hasPrefix("{") {
      do {
        let recipe = try JSONDecoder().decode(Recipe.self, from: Data(words.utf8)).shared
        try recipe.validate()
        text = recipe.title
        grant(recipe)
      } catch { step = .failed("This is not a GaugeMage recipe. " + error.localizedDescription, nil) }
    } else {
      ask(words)
    }
  }

  func grant(_ recipe: Recipe) {
    if recipe.sensor == .spell {
      step = .spell(recipe, id: nil)
    } else if recipe.sensor == .fileValue {
      chooseFile(recipe)
    } else {
      make(Wishes.resolve(recipe, in: model.latest), value: nil)
    }
  }

  /// Shows the spell of a saved gauge that has no approval, such as one from a copied file.
  func review(_ gauge: SavedGauge) {
    text = gauge.recipe.title
    step = .spell(gauge.recipe, id: gauge.id)
  }

  func ask(_ words: String, broken: (spell: Spell, error: String)? = nil) {
    guard let provider else {
      step = .failed("Install Claude Code or Codex and sign in. Then GaugeMage can grant any wish.", nil)
      return
    }
    question?.cancel()
    let question = Wishes.Question(provider)
    self.question = question
    asked = words
    step = .writing(provider, since: Date())
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = Result { try question.ask(words, broken: broken) }
      DispatchQueue.main.async {
        guard let self, self.question === question else { return }
        self.question = nil
        switch result {
        case .success(let recipe): self.grant(recipe)
        case .failure(let error): self.step = .failed(error.localizedDescription, nil)
        }
      }
    }
  }

  func mend(_ recipe: Recipe, _ error: String) {
    guard let spell = recipe.spell else { return }
    ask(asked.isEmpty ? recipe.title + ". " + spell.note : asked, broken: (spell, error))
  }

  /// The approval and the first run. A gauge exists only after the spell gave a number.
  func cast(_ recipe: Recipe, id: String?) {
    guard let spell = recipe.spell else { return }
    step = .casting(recipe)
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      // macOS can ask for access to a folder during the first run, so it gets more time.
      let result = SpellBox.run(spell, timeout: 40)
      DispatchQueue.main.async {
        guard let self, self.step == .casting(recipe) else { return }
        switch result {
        case .failure(let failure): self.step = .failed(failure.localizedDescription, recipe)
        case .success(let value):
          do {
            try CastSpells.add(spell)
            try self.model.reloadRecipes()
            self.make(recipe, value: value, id: id)
          } catch { self.step = .failed(error.localizedDescription, nil) }
        }
      }
    }
  }

  func make(_ recipe: Recipe, value: Double?, id: String? = nil) {
    do {
      let same = model.recipes.first { $0.recipe.shared == recipe.shared && $0.recipe.file == recipe.file }
      let id = try id ?? same?.id ?? model.save(recipe, in: recipe.sensor.pane ?? "Overview")
      step = .made(id, value: value ?? model.latest.flatMap(recipe.value), at: Date())
    } catch { step = .failed(error.localizedDescription, nil) }
  }

  func undo(_ id: String) {
    try? model.remove(id)
    reset(clear: true)
  }

  private func chooseFile(_ recipe: Recipe) {
    let panel = NSOpenPanel()
    panel.title = "Choose a JSON or JSON Lines file"
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK, let path = panel.url?.path else { return }
    var recipe = recipe
    recipe.file = path
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = Result { try JSONReading.fields(JSONReading.lastObject(path)) }
      DispatchQueue.main.async {
        switch result {
        case .success(let numbers) where numbers.isEmpty: self?.step = .failed("This file has no numeric fields.", nil)
        case .success(let numbers): self?.step = .fields(recipe, numbers)
        case .failure(let error): self?.step = .failed(error.localizedDescription, nil)
        }
      }
    }
  }

  #if DEBUG
    /// For screenshots.
    func pose(_ words: String, _ step: Step) { (text, self.step) = (words, step) }
  #endif
}
