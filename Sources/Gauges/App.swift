import AppKit
import Combine
import SwiftUI

struct Preferences: View {
  @ObservedObject var model: Model
  enum Pane: String, CaseIterable {
    case general = "General", menuBar = "Menu Bar", runs = "Runs", gauges = "Gauges"

    var symbol: String {
      switch self {
      case .general: "gearshape"
      case .menuBar: "menubar.rectangle"
      case .runs: "terminal"
      case .gauges: "waveform.path.ecg"
      }
    }
  }
  let pane: Pane
  @State private var targets = [AgentHooks.Target]()
  @State private var installed = Set<String>()
  @State private var problem: String?

  var body: some View {
    Form {
      switch pane {
      case .general:
        Section {
          Picker("Appearance", selection: $model.appearance) {
            ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
          }.pickerStyle(.segmented)
          LabeledContent("Accent color") { AccentPicker(accent: $model.palette) }
        } footer: {
          Note("The accent color draws graphs. Purple always means an agent waits for you. Orange and red always mean pressure.")
        }
      case .menuBar:
        Section("Show in menu bar") {
          ForEach(Model.builtInSignals + model.recipes.map(\.id), id: \.self) { key in
            Toggle(
              model.recipes.first { $0.id == key }?.recipe.title ?? key,
              isOn: Binding(
                get: { model.pins.contains(key) },
                set: { on in
                  model.pins.removeAll { $0 == key }
                  if on { model.pins.append(key) }
                }))
          }
        }
        Section {
          Picker("CPU graph", selection: $model.cpuMenuStyle) {
            Text("One bar per core").tag("Cores")
            Text("Cluster load").tag("Clusters")
            Text("Total load history").tag("History")
          }
        }
      case .runs:
        Section {
          if targets.isEmpty {
            Text("No Claude Code or Codex configuration was found in your home folder.").foregroundStyle(.secondary)
          }
          ForEach(targets) { target in
            LabeledContent {
              HStack {
                Text(installed.contains(target.id) ? "On" : "Off").foregroundStyle(.secondary)
                Button(installed.contains(target.id) ? "Remove" : "Install") { toggle(target) }
              }
            } label: {
              Text(target.agent)
              Text(target.label)
            }
          }
          if let problem {
            Text(problem).foregroundStyle(InstrumentTheme.warning)
          }
        } header: {
          Text("Approval tracking")
        } footer: {
          Note(
            "GaugeMage finds runs from the process list without hooks. Hooks add the moments when an agent waits for your approval or your reply. A hook records the event name, the tool name, the session, the working folder and the process ID. It never records prompts, code or commands. Codex asks you to review a new hook before it runs it."
          )
        }
      case .gauges:
        Section {
          Picker("Draft custom gauges with", selection: $model.provider) {
            Text("Codex").tag("Codex")
            Text("Claude Code").tag("Claude Code")
          }
        } footer: {
          Note("Ideas run locally. When you ask the provider, GaugeMage sends only the text you typed to your signed-in command-line provider.")
        }
        Section("Gauge files") {
          HStack {
            Button("Show in Finder") { NSWorkspace.shared.open(Paths.recipes) }
            Button("Reload") {
              do { try model.reloadRecipes() } catch { model.issue = error.localizedDescription }
            }
          }
          if let issue = model.issue { Text(issue).foregroundStyle(InstrumentTheme.warning) }
        }
      }
    }
    .formStyle(.grouped)
    .frame(width: 500, height: 420)
    .onAppear(perform: reload)
  }

  private func reload() {
    guard pane == .runs else { return }
    targets = AgentHooks.targets()
    installed = Set(targets.filter(AgentHooks.installed).map(\.id))
  }

  private func toggle(_ target: AgentHooks.Target) {
    do {
      if installed.contains(target.id) { try AgentHooks.remove(target) } else { try AgentHooks.install(target) }
      problem = nil
    } catch {
      problem = target.label + ": " + error.localizedDescription
    }
    reload()
  }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let model = Model()
  private var status = [String: NSStatusItem](), ordered = [String](),
    tokens = Set<AnyCancellable>()
  private lazy var glance = Glance(
    model: model, open: { [weak self] in self?.openWindow($0) },
    settings: { [weak self] in self?.openSettings($0) })
  private lazy var instruments = InstrumentWindows(model: model) { [weak self] in
    guard let self else { return }
    self.openWindow("CPU")
    self.model.selection = self.model.chipFinding?.sample
  }
  private var mainWindow: NSWindow?
  private var settingsWindow: NSWindow?
  private var settingsTabs: NSTabViewController?
  private var lastCPU: [Double] = []
  private var lastCPUText = "", lastNetworkText = "", lastRunsText = ""

  func applicationDidFinishLaunching(_ notification: Notification) {
    #if DEBUG
      if let folder = Snapshot.folder {
        NSApp.setActivationPolicy(.prohibited)
        model.start()
        Snapshot.run(model, into: folder)
        return
      }
    #endif
    guard
      NSRunningApplication.runningApplications(
        withBundleIdentifier: Bundle.main.bundleIdentifier ?? "org.gaugemage.app"
      ).filter({ $0.processIdentifier != getpid() && !$0.isTerminated }).isEmpty
    else {
      NSApp.terminate(nil)
      return
    }
    NSApp.setActivationPolicy(.accessory)
    installMenu()
    model.start()
    model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateItems() }
      .store(in: &tokens)
    updateItems()
  }

  func applicationWillTerminate(_ notification: Notification) { model.stop() }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    openWindow(nil)
    return true
  }

  private func installMenu() {
    let bar = NSMenu()
    func submenu(_ title: String) -> NSMenu {
      let item = NSMenuItem()
      item.submenu = NSMenu(title: title)
      bar.addItem(item)
      return item.submenu!
    }
    let app = submenu("GaugeMage")
    app.addItem(withTitle: "About GaugeMage", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
    app.addItem(.separator())
    app.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
    app.addItem(.separator())
    app.addItem(withTitle: "Hide GaugeMage", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    app.addItem(withTitle: "Quit GaugeMage", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let edit = submenu("Edit")
    for (name, selector, key) in [
      ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"),
    ] {
      edit.addItem(withTitle: name, action: Selector(selector), keyEquivalent: key)
    }
    let window = submenu("Window")
    window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
    window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    window.addItem(.separator())
    window.addItem(withTitle: "GaugeMage", action: #selector(showWindow), keyEquivalent: "0").target = self
    NSApp.windowsMenu = window
    NSApp.mainMenu = bar
  }

  @objc private func showWindow() { openWindow(nil) }
  @objc private func showSettings() { openSettings(nil) }

  /// The window gives GaugeMage a Dock icon while it is open, like other menu bar apps with a window.
  func openWindow(_ pane: String?) {
    glance.close()
    if let pane { model.view = pane }
    model.selection = nil
    if mainWindow == nil {
      let host = NSHostingController(
        rootView: MainWindow(
          model: model,
          detach: { [weak self] instrument, point in self?.instruments.show(instrument, at: point) },
          settings: { [weak self] in self?.openSettings($0) }))
      host.sceneBridgingOptions = [.toolbars, .title]
      let w = NSWindow(contentViewController: host)
      w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
      w.toolbarStyle = .unified
      w.setContentSize(NSSize(width: 960, height: 640))
      w.isReleasedWhenClosed = false
      w.delegate = self
      w.center()
      w.setFrameAutosaveName("GaugeMage.main")
      mainWindow = w
    }
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    mainWindow?.makeKeyAndOrderFront(nil)
  }

  func windowWillClose(_ notification: Notification) {
    // Release the closed window so its views stop updating, then leave the Dock when nothing is open.
    if (notification.object as? NSWindow) === mainWindow {
      DispatchQueue.main.async { self.mainWindow = nil }
    }
    DispatchQueue.main.async {
      if self.mainWindow?.isVisible != true && self.settingsWindow?.isVisible != true {
        NSApp.setActivationPolicy(.accessory)
      }
    }
  }

  func openSettings(_ pane: String?) {
    glance.close()
    if settingsWindow == nil {
      let tabs = NSTabViewController()
      tabs.tabStyle = .toolbar
      tabs.canPropagateSelectedChildViewControllerTitle = false
      tabs.title = "GaugeMage Settings"
      for pane in Preferences.Pane.allCases {
        let item = NSTabViewItem(
          viewController: NSHostingController(rootView: Preferences(model: model, pane: pane)))
        item.label = pane.rawValue
        item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
        tabs.addTabViewItem(item)
      }
      let w = NSWindow(contentViewController: tabs)
      w.title = "GaugeMage Settings"
      w.styleMask = [.titled, .closable]
      w.toolbarStyle = .preference
      w.setContentSize(NSSize(width: 500, height: 420))
      w.isReleasedWhenClosed = false
      w.delegate = self
      w.center()
      settingsWindow = w
      settingsTabs = tabs
    }
    if let pane, let index = Preferences.Pane.allCases.firstIndex(where: { $0.rawValue == pane }) {
      settingsTabs?.selectedTabViewItemIndex = index
    }
    NSApp.activate(ignoringOtherApps: true)
    settingsWindow?.makeKeyAndOrderFront(nil)
  }

  private func updateItems() {
    let allowed = Set(Model.builtInSignals + model.recipes.map(\.id))
    var keys = model.pins.filter { allowed.contains($0) }
    if keys.isEmpty { keys = ["Overview"] }
    if keys != ordered {
      glance.close()
      for item in status.values { NSStatusBar.system.removeStatusItem(item) }
      status.removeAll()
      ordered = keys
      lastCPUText = ""
      lastNetworkText = ""
      lastRunsText = ""
      for key in keys.reversed() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.identifier = NSUserInterfaceItemIdentifier(key)
        item.button?.target = self
        item.button?.action = #selector(clicked(_:))
        status[key] = item
      }
    }
    let last = model.latest
    for (key, item) in status {
      guard let b = item.button else { continue }
      var title = ""
      var symbol: String?
      switch key {
      case "CPU":
        title = last.map { String(format: "%.0f%%", $0.cpu) } ?? "…"
        let points: [Double]
        switch model.cpuMenuStyle {
        case "Cores": points = last?.cores ?? []
        case "History": points = model.history.suffix(20).map(\.cpu)
        default:
          let cores = last?.cores ?? []
          points = ChipHardware.current.groups(for: cores.count).filter { !$0.ids.isEmpty }.map { bank in
            bank.ids.reduce(0) { $0 + cores[$1] } / Double(bank.ids.count)
          }
        }
        let label = (model.stale ? "· " : "") + title
        if label + model.cpuMenuStyle != lastCPUText || points != lastCPU || b.image == nil {
          lastCPUText = label + model.cpuMenuStyle
          lastCPU = points
          b.image = StatusReadout.cpu(
            label, points: points, style: model.cpuMenuStyle,
            coreCount: ProcessInfo.processInfo.processorCount)
          b.imagePosition = .imageOnly
        }
      case "Network":
        let down = StatusReadout.rate(last?.rx)
        let up = StatusReadout.rate(last?.tx)
        title = "↓ " + down + "\n↑ " + up
        let transport = last?.networkSymbol
        let signature = title + (transport ?? "") + (model.stale ? "·" : "")
        if signature != lastNetworkText || b.image == nil {
          lastNetworkText = signature
          b.image = StatusReadout.network(down: down, up: up, symbol: transport, stale: model.stale)
          b.imagePosition = .imageOnly
        }
      case "Runs":
        let runs = last?.runs ?? []
        let waiting = runs.filter { $0.state == "waiting" || $0.state == "input" }.count
        let active = runs.filter { $0.state == "active" }.count
        title = waiting > 0 ? "\(waiting) waiting" : "\(active)"
        let name = waiting > 0 ? "hand.raised.fill" : "terminal"
        if name != lastRunsText || b.image == nil {
          lastRunsText = name
          let image = NSImage(systemSymbolName: name, accessibilityDescription: "Agent runs")
          if waiting > 0 {
            b.image = image?.withSymbolConfiguration(.init(paletteColors: [.systemPurple]))
            b.image?.isTemplate = false
          } else {
            b.image = image
          }
          b.imagePosition = .imageLeading
        }
      case "Memory":
        title = bytes(last?.memory)
        symbol = "memorychip"
      case "Disk Space":
        title = bytes(last?.diskFree)
        symbol = "internaldrive"
      case "Overview": symbol = "gauge.with.dots.needle.50percent"
      default:
        if let g = model.recipes.first(where: { $0.id == key }) {
          title = g.recipe.title + " " + g.recipe.display(last.flatMap(g.recipe.value))
        }
      }
      if model.stale { title = "· " + title }
      if let symbol, b.image == nil {
        b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: key)
        b.imagePosition = .imageLeading
      }
      if key != "CPU", key != "Network", b.attributedTitle.string != title {
        b.attributedTitle = NSAttributedString(
          string: title,
          attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)])
      }
      let links =
        key == "Network"
        ? last.map { reading in
          [
            reading.routeLabel.map { "Default route: " + $0 },
            reading.links?.map {
              $0.transport + " (" + $0.device + ") ↓ " + rate($0.down) + " ↑ " + rate($0.up)
            }.joined(separator: "\n") ?? reading.networkLabel,
          ].compactMap { $0 }.joined(separator: " · ")
        } : nil
      b.toolTip =
        (["GaugeMage", key, links, model.stale ? "awaiting fresh readings" : nil] as [String?])
        .compactMap { $0 }.joined(separator: " · ")
      b.setAccessibilityLabel("GaugeMage " + key + " " + title + (links.map { " · " + $0 } ?? ""))
    }
  }

  @objc private func clicked(_ sender: NSStatusBarButton) {
    glance.toggle(sender.identifier?.rawValue ?? "Overview", from: sender)
  }
}

/// A grouped-form footer, read like System Settings: secondary and leading.
private struct Note: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View {
    Text(text).foregroundStyle(.secondary).multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}
