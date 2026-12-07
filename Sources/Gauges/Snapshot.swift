#if DEBUG
  import AppKit
  import SwiftUI

  /// Debug builds only. Renders the window panes and glance panels to PNG files without
  /// showing a window, adding a status item or taking focus.
  /// Usage: GAUGEMAGE_SNAPSHOT=<folder> [GAUGEMAGE_SNAPSHOT_DARK=1] [GAUGEMAGE_SNAPSHOT_WAIT=<seconds>]
  /// .build/debug/GaugeMage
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
      for pane in [Preferences.Pane.general, .runs] {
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
            model: model, key: key, open: { _ in }, settings: { _ in }, resized: { _ in }
          )
          .background(Color(nsColor: .windowBackgroundColor)))
        view.frame = NSRect(origin: .zero, size: view.fittingSize)
        let panel = NSWindow(
          contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        panel.contentView = view
        view.layoutSubtreeIfNeeded()
        save(view, folder, name + suffix)
      }
      // Every graph style of every tab, then the saved styles again.
      let styles = model.panelStyles
      for signal in Model.builtInSignals {
        for option in GraphStyle.options[signal] ?? [] {
          steps.append { model.panelStyles[signal] = option.tag }
          steps.append { glance(signal, "glance-" + slug(signal) + "-" + slug(option.tag)) }
        }
      }
      steps.append { model.panelStyles = styles }
      steps.append { NSApp.terminate(nil) }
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
