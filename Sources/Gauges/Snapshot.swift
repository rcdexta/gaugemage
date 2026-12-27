#if DEBUG
  import AppKit
  import SwiftUI

  /// Debug builds only. Renders the window panes and glance panels to PNG files without
  /// showing a window, adding a status item or taking focus.
  /// Usage: GAUGEMAGE_SNAPSHOT=<folder> [GAUGEMAGE_SNAPSHOT_DARK=1] [GAUGEMAGE_SNAPSHOT_WAIT=<seconds>]
  /// .build/debug/GaugeMage
  /// GAUGEMAGE_SNAPSHOT_WISH=1 renders every step of a wish instead. It saves gauges, so it needs its own
  /// GAUGEMAGE_DATA_DIRECTORY.
  /// Debug builds only, for site screenshots: with GAUGEMAGE_SNAPSHOT_DEMO=1, runs show stand-in
  /// project names, so published images never show the real folders on this Mac.
  enum DemoNames {
    static let on = ProcessInfo.processInfo.environment["GAUGEMAGE_SNAPSHOT_DEMO"] == "1"
    static let names = [
      "website", "api", "mobile-app", "docs", "infra", "design-system", "data-pipeline", "billing",
    ]
    static func project(_ directory: String) -> String? {
      guard on else { return nil }
      let hash = directory.utf8.reduce(5381) { ($0 << 5) &+ $0 &+ Int($1) }
      return names[Int(hash.magnitude % UInt(names.count))]
    }
    /// A documentation address in place of a specific one, so published images never show this Mac's addresses.
    static func address(_ l: OpenPorts.Listener) -> OpenPorts.Listener {
      guard on, l.exposed, !["*", "::", "0.0.0.0"].contains(l.address) else { return l }
      return OpenPorts.Listener(process: l.process, pid: l.pid, port: l.port, address: "192.0.2.10", exposed: true)
    }
  }

  @MainActor
  enum Snapshot {
    static var folder: URL? {
      ProcessInfo.processInfo.environment["GAUGEMAGE_SNAPSHOT"].map {
        URL(fileURLWithPath: $0, isDirectory: true)
      }
    }

    static func run(_ model: Model, into folder: URL) {
      let dark = ProcessInfo.processInfo.environment["GAUGEMAGE_SNAPSHOT_DARK"] == "1"
      NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let suffix = dark ? "-dark" : "-light"
      let host = NSHostingController(
        rootView: MainWindow(model: model, detach: { _, _ in }, settings: { _ in }))
      host.sceneBridgingOptions = [.toolbars, .title]
      let window = NSWindow(contentViewController: host)
      window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
      window.toolbarStyle = .unified
      window.setContentSize(NSSize(width: 960, height: 640))
      var steps: [() -> Void] = []
      for pane in Model.builtInSignals + model.recipes.prefix(1).map({ Pane.gauge($0.id) }) {
        steps.append { model.view = pane }
        steps.append {
          save(window.contentView?.superview, folder, "window-" + slug(pane) + suffix)
        }
      }
      // The shared cursor, scrubbed a third of the way back.
      steps.append {
        model.view = "CPU"
        model.selection = model.history.dropLast(model.history.count / 3).last?.date
      }
      steps.append { save(window.contentView?.superview, folder, "window-cpu-scrubbed" + suffix) }
      steps.append { model.selection = nil }
      steps.append {
        model.folderUsage.scope = .agents
        model.view = "Disk Space"
      }
      steps.append { save(window.contentView?.superview, folder, "window-agent-folders" + suffix) }
      for pane in [Preferences.Pane.general] {
        steps.append {
          let view = NSHostingView(rootView: Preferences(model: model, pane: pane))
          view.frame = NSRect(x: 0, y: 0, width: 500, height: 420)
          let sheet = NSWindow(
            contentRect: view.frame, styleMask: .titled, backing: .buffered, defer: false)
          sheet.contentView = view
          view.layoutSubtreeIfNeeded()
          save(view, folder, "settings-" + slug(pane.rawValue) + suffix)
        }
      }
      func glance(_ key: String, _ name: String) {
        let view = NSHostingView(
          rootView: GlanceView(
            model: model, key: key, open: { _ in }, settings: { _ in }, float: { _ in }, resized: { _ in }
          )
          .background(Color(nsColor: .windowBackgroundColor)))
        view.frame = NSRect(origin: .zero, size: view.fittingSize)
        let panel = NSWindow(
          contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        panel.contentView = view
        view.layoutSubtreeIfNeeded()
        save(view, folder, name + suffix)
      }
      let environment = ProcessInfo.processInfo.environment
      if environment["GAUGEMAGE_SNAPSHOT_WISH"] == "1", environment["GAUGEMAGE_DATA_DIRECTORY"] != nil {
        steps = wishSteps(model, glance) { save(window.contentView?.superview, folder, "window-" + $0 + suffix) }
        steps.append {
          let view = NSHostingView(rootView: Preferences(model: model, pane: .wishes))
          view.frame = NSRect(x: 0, y: 0, width: 500, height: 420)
          let sheet = NSWindow(contentRect: view.frame, styleMask: .titled, backing: .buffered, defer: false)
          sheet.contentView = view
          view.layoutSubtreeIfNeeded()
          save(view, folder, "settings-wishes" + suffix)
        }
        return play(model, steps + [{ NSApp.terminate(nil) }])
      }
      // Every graph style of every tab, then the saved styles again.
      let styles = model.panelStyles
      for signal in Model.builtInSignals {
        for option in GraphStyle.options[signal] ?? [] {
          steps.append { model.panelStyles[signal] = option.tag }
          steps.append { glance(signal, "glance-" + slug(signal) + "-" + slug(option.tag)) }
        }
      }
      steps.append { glance("Power", "glance-power") }
      // GAUGEMAGE_SNAPSHOT_MOVE=<name> also shows the flow after that one owner moved.
      if let name = ProcessInfo.processInfo.environment["GAUGEMAGE_SNAPSHOT_MOVE"] {
        steps.append {
          if let owner = model.latest?.power?.owners.first(where: { $0.name == name }) { model.setEfficiency(owner, true) }
          model.view = "Power"
        }
        for _ in 0..<20 { steps.append {} }
        steps.append { glance("Power", "glance-power-moved") }
        steps.append { save(window.contentView?.superview, folder, "window-power-moved" + suffix) }
      }
      steps.append { model.panelStyles = styles }
      steps.append { NSApp.terminate(nil) }
      play(model, steps)
    }

    /// Every step of a wish, with a spell that really runs.
    private static func wishSteps(
      _ model: Model, _ glance: @escaping (String, String) -> Void, _ window: @escaping (String) -> Void
    ) -> [() -> Void] {
      let wish = model.wish
      let stars = Recipe(
        title: "Ghostty Stars", sensor: .spell, unit: "stars", symbol: "star",
        spell: Spell(
          script: """
            curl -fsSL https://api.github.com/repos/ghostty-org/ghostty \\
              | plutil -extract stargazers_count raw -
            """, every: 300, network: true, note: "Reads the public star count of Ghostty from GitHub."))
      var steps: [() -> Void] = []
      func shot(_ name: String, _ words: String, _ step: @escaping () -> WishSession.Step) {
        steps.append {
          wish.pose(words, step())
          glance(GlanceView.wish, "wish-" + name)
        }
      }
      var id = ""
      shot("1-empty", "") { .idle }
      shot("2-match", "how fast is my download") { .idle }
      shot("3-new", "github stars of ghostty") { .idle }
      shot("4-writing", "github stars of ghostty") { .writing("Claude Code", since: Date() - 3) }
      shot("5-spell", "github stars of ghostty") { .spell(stars, id: nil) }
      shot("5-spell-energy", "energy per token that my agents write") { .spell(Grimoire.energyPerToken, id: nil) }
      shot("6-casting", "github stars of ghostty") { .casting(stars) }
      steps.append {
        try? CastSpells.add(stars.spell!)
        id = (try? model.save(stars, in: "Overview")) ?? ""
      }
      for (i, age) in [0.25, 0.6, 0.9, 1.2, 1.35].enumerated() {
        shot("7-dust-\(i)", "github stars of ghostty") { .made(id, value: 65504, at: Date() - age) }
      }
      shot("8-made", "github stars of ghostty") { .made(id, value: 65504, at: Date() - 60) }
      shot("9-fizzled", "github stars of ghostty") {
        .failed("curl: (6) Could not resolve host: api.github.com", stars)
      }
      shot("10-refused", "fan speed") { .failed("This Mac does not let a script read the fan speed.", nil) }
      shot("11-fields", "") {
        .fields(Recipe(title: "File", sensor: .fileValue, file: "/tmp/build.json"), ["build.seconds": 41.2, "tests.failed": 0, "tests.passed": 74])
      }
      steps.append {
        for idea in Wishes.ideas(model.latest) where ["ping", "commits"].contains(where: { idea.matches($0) }) {
          if let spell = idea.recipe.spell { try? CastSpells.add(spell) }
          _ = try? model.save(idea.recipe, in: "Overview")
        }
        var other = stars
        other.title = "From a friend"
        other.spell?.script += "\n"
        _ = try? model.save(other, in: "Overview")
      }
      // The recorder runs the new spells now.
      for _ in 0..<25 { steps.append {} }
      shot("12-spellbook", "") { .idle }
      for title in ["Ghostty Stars", "From a friend"] {
        steps.append { model.view = model.recipes.first { $0.recipe.title == title }.map { Pane.gauge($0.id) } ?? "CPU" }
        steps.append { window("spell-" + slug(title)) }
      }
      return steps
    }

    private static func play(_ model: Model, _ steps: [() -> Void]) {
      // Record for a while so run lanes have history, then give SwiftUI a moment between steps.
      let wait = Double(ProcessInfo.processInfo.environment["GAUGEMAGE_SNAPSHOT_WAIT"] ?? "") ?? 7
      Task { @MainActor in
        try? await Task.sleep(for: .seconds(wait))
        // Offscreen views never start their tasks, so the Network tab gets a real check up front.
        let ports = await OpenPorts.check(runs: Set((model.latest?.runs ?? []).map(\.pid)))
        ListeningPorts.last = OpenPorts.Check(
          date: ports.date, listeners: ports.listeners?.map(DemoNames.address), firewall: ports.firewall,
          failure: ports.failure, names: ports.names, runs: ports.runs)
        for step in steps {
          step()
          try? await Task.sleep(for: .milliseconds(800))
        }
      }
    }

    private static func slug(_ s: String) -> String {
      s.lowercased().replacingOccurrences(of: " ", with: "-").replacingOccurrences(
        of: ":", with: "-")
    }

    private static func save(_ view: NSView?, _ folder: URL, _ name: String) {
      guard let view, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
        return
      }
      view.layoutSubtreeIfNeeded()
      view.cacheDisplay(in: view.bounds, to: rep)
      try? rep.representation(using: .png, properties: [:])?.write(
        to: folder.appendingPathComponent(name + ".png"))
    }
  }
#endif
