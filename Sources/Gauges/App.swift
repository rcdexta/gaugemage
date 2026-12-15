import AppKit
import Combine
import ServiceManagement
import SwiftUI

struct Preferences: View {
  @ObservedObject var model: Model
  enum Pane: String, CaseIterable {
    case general = "General", menuBar = "Menu Bar", runs = "Agents", gauges = "Gauges"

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
  @State private var openAtLogin = LoginItem.enabled
  @ObservedObject private var updater = Updater.shared

  var body: some View {
    Form {
      switch pane {
      case .general:
        Section {
          Picker("Appearance", selection: $model.appearance) {
            ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
          }.pickerStyle(.segmented)
          LabeledContent("Accent color") { AccentPicker(accent: $model.palette) }
          Toggle("Open at Login", isOn: $openAtLogin)
            .onChange(of: openAtLogin) { _, on in
              LoginItem.set(on)
              openAtLogin = LoginItem.enabled
            }
            .disabled(!LoginItem.installed)
        } footer: {
          VStack(alignment: .leading, spacing: 4) {
            Note("The accent color draws graphs. Purple always means an agent waits for you. Orange and red always mean pressure.")
            if !LoginItem.installed { Note("Open at Login works once GaugeMage is in your Applications folder.") }
          }
        }
        Section {
          Toggle("Check for Updates Automatically", isOn: $updater.automatic)
          LabeledContent("GaugeMage \(Updater.version)") {
            if let ready = updater.ready {
              Button("Install \(ready) and Restart") { updater.install(relaunch: true) }
            } else {
              Button("Check Now") { Task { await updater.check() } }.disabled(updater.checking)
            }
          }
        } footer: {
          VStack(alignment: .leading, spacing: 4) {
            if !updater.status.isEmpty { Note(updater.status) }
            Note("Once a day GaugeMage asks gaugemage.app whether a newer version exists. The request carries no ID and no data from your Mac. GaugeMage installs a download only if it carries the GaugeMage signature.")
          }
        }
      case .menuBar:
        Section {
          ForEach(Model.builtInSignals, id: \.self) { key in
            Toggle(title(key), isOn: pinned(key))
            // The CPU graph styles the CPU item, so it sits under that switch.
            if key == "CPU" {
              Picker("CPU graph", selection: $model.cpuMenuStyle) {
                Text("One bar per core").tag("Cores")
                Text("Cluster load").tag("Clusters")
                Text("Total load history").tag("History")
              }.padding(.leading, 16).disabled(!model.pins.contains("CPU"))
            }
          }
        } header: {
          Text("Show in menu bar")
        } footer: {
          if model.recipes.isEmpty { orderNote }
        }
        // Saved gauges are the user's own, so they sit apart from the built-in readings.
        if !model.recipes.isEmpty {
          Section {
            ForEach(model.recipes) { gauge in
              Toggle(isOn: pinned(gauge.id)) {
                Text(gauge.recipe.title)
                Text(GaugeDetail.source(gauge.recipe))
              }
            }
          } header: {
            Text("Saved gauges")
          } footer: {
            orderNote
          }
        }
      case .runs:
        Section {
          Text(
            "GaugeMage finds agents without hooks. A hook adds the moments when an agent waits for your approval or reply. Install a hook in each folder below that your agents use."
          ).foregroundStyle(.secondary)
          if targets.isEmpty {
            Text("No Claude Code or Codex configuration was found in your home folder.").foregroundStyle(.secondary)
          }
          ForEach(targets) { target in
            LabeledContent {
              HStack {
                if installed.contains(target.id) {
                  Label("Installed", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
                }
                Button(installed.contains(target.id) ? "Remove" : "Install") { toggle(target) }
              }
            } label: {
              // The folder tells same-agent rows apart, so it leads.
              Text(target.label)
              Text(
                target.agent
                  + (target.agent == "Codex" ? " · runs the hook only after you trust it with /hooks in Codex" : ""))
            }
          }
          if let problem {
            Text(problem).foregroundStyle(InstrumentTheme.warning)
          }
        } header: {
          Text("Approval tracking")
        } footer: {
          Note(
            "A hook records the event name, the tool name, the session, the working folder and the process ID. It never records prompts, code or commands."
          )
        }
      case .gauges:
        Section {
          Picker("Draft custom gauges with", selection: $model.provider) {
            Text("Codex").tag("Codex")
            Text("Claude Code").tag("Claude Code")
          }
          LabeledContent("Command-line tool") {
            if let path = Wishes.providerExecutable(model.provider) {
              Text(path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).foregroundStyle(.secondary)
            } else {
              Label("Not found", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(InstrumentTheme.warning)
            }
          }
        } footer: {
          Note(
            "When you describe a new gauge in the window, GaugeMage sends only that description to this tool. The tool uses your own sign-in."
          )
        }
        Section {
          ForEach(model.recipes) { gauge in
            LabeledContent(gauge.recipe.title) {
              Text(GaugeDetail.source(gauge.recipe)).foregroundStyle(.secondary).lineLimit(1)
            }
          }
          if model.recipes.isEmpty {
            Text("No gauge files yet. Gauges you save in the window appear here.").foregroundStyle(.secondary)
          }
          HStack {
            Button("Show in Finder") { NSWorkspace.shared.open(Paths.recipes) }
            Button("Reload") {
              do { try model.reloadRecipes() } catch { model.issue = error.localizedDescription }
            }
          }
          if let issue = model.issue { Text(issue).foregroundStyle(InstrumentTheme.warning) }
        } header: {
          Text("Gauge files · \(model.recipes.count) loaded")
        }
      }
    }
    .formStyle(.grouped)
    // Each tab is as tall as its content, so no tab ends in a blank half window.
    .scrollDisabled(true)
    .frame(width: 500)
    .fixedSize(horizontal: false, vertical: true)
    .onAppear(perform: reload)
  }

  private func pinned(_ key: String) -> Binding<Bool> {
    Binding(
      get: { model.pins.contains(key) },
      set: { on in
        model.pins.removeAll { $0 == key }
        if on { model.pins.append(key) }
      })
  }

  private var orderNote: some View {
    // The same filter the menu bar uses, so a removed gauge never shows here.
    let shown = model.pins.filter { (Model.builtInSignals + model.recipes.map(\.id)).contains($0) }
    return Note(
      shown.isEmpty
        ? "Nothing is on. The menu bar shows one GaugeMage icon."
        : "Menu bar order, left to right: " + shown.map(title).joined(separator: ", ")
          + ". Newly turned on items go to the right.")
  }

  private func title(_ key: String) -> String {
    model.recipes.first { $0.id == key }?.recipe.title ?? key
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
  /// One menu bar item draws every pinned readout, so another app's item can't land between them.
  private var statusItem: NSStatusItem?
  private var ordered = [String](), spans = [(key: String, range: ClosedRange<CGFloat>)]()
  private var tokens = Set<AnyCancellable>()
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
  private var lastSignature = ""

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
    Updater.shared.start()
    // A new install opens at login and shows its window once, so the user sees where it lives.
    // A copy that runs from the disk image registers later, once it is in Applications.
    let d = UserDefaults.standard
    if !d.bool(forKey: "loginItemDefaulted"), LoginItem.installed {
      d.set(true, forKey: "loginItemDefaulted")
      LoginItem.set(true)
    }
    if !d.bool(forKey: "launched") {
      d.set(true, forKey: "launched")
      openWindow(nil)
    }
  }

  func applicationWillTerminate(_ notification: Notification) {
    model.stop()
    Updater.shared.install(relaunch: false)
  }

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
        let host = NSHostingController(rootView: Preferences(model: model, pane: pane))
        host.sizingOptions = .preferredContentSize
        let item = NSTabViewItem(viewController: host)
        item.label = pane.rawValue
        item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
        tabs.addTabViewItem(item)
      }
      let w = NSWindow(contentViewController: tabs)
      w.title = "GaugeMage Settings"
      w.styleMask = [.titled, .closable]
      w.toolbarStyle = .preference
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
      ordered = keys
    }
    if statusItem == nil {
      let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
      item.autosaveName = "GaugeMage.readouts"
      item.button?.target = self
      item.button?.action = #selector(clicked(_:))
      item.button?.imagePosition = .imageOnly
      statusItem = item
    }
    guard let b = statusItem?.button else { return }
    let last = model.latest
    let parts = keys.map { segment($0, last) }
    let signature = (keys + parts.map(\.signature)).joined(separator: "|")
    guard signature != lastSignature || b.image == nil else { return }
    lastSignature = signature
    let combined = StatusReadout.combined(parts.map(\.image))
    b.image = combined.image
    spans = zip(keys, combined.spans).map { ($0, $1) }
    let words = parts.map(\.words).joined(separator: ", ")
    // No tooltip: macOS shows a changed tooltip again at the pointer, so a live one follows it across the screen.
    b.setAccessibilityLabel("GaugeMage. " + words)
  }

  /// One readout: its image, the words for its tooltip and VoiceOver, and what makes it change.
  private func segment(_ key: String, _ last: Reading?) -> (
    image: NSImage, words: String, signature: String
  ) {
    let dot = model.stale ? "· " : ""
    switch key {
    case "CPU":
      let title = last.map { String(format: "%.0f%%", $0.cpu) } ?? "…"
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
      return (
        StatusReadout.cpu(
          dot + title, points: points, style: model.cpuMenuStyle,
          coreCount: ProcessInfo.processInfo.processorCount),
        "CPU " + title,
        dot + title + model.cpuMenuStyle + points.map { String(Int($0.rounded())) }.joined(separator: ",")
      )
    case "Network":
      let down = StatusReadout.rate(last?.rx)
      let up = StatusReadout.rate(last?.tx)
      let transport = last?.networkSymbol
      let route = last?.routeLabel.map { ", " + $0 } ?? ""
      return (
        StatusReadout.network(down: down, up: up, symbol: transport, stale: model.stale),
        "Network ↓ " + down + " ↑ " + up + route, dot + down + up + (transport ?? "")
      )
    case "Agents":
      let runs = last?.runs ?? []
      let waiting = runs.filter { $0.state == "waiting" || $0.state == "input" }
      let active = runs.filter { $0.state == "active" }.count
      let title = waiting.isEmpty ? "\(active)" : "\(waiting.count) waiting"
      // The hand means approval. A run that waits only for a reply gets the reply bubble.
      let symbol =
        waiting.isEmpty
        ? "terminal" : waiting.contains { $0.state == "waiting" } ? "hand.raised.fill" : "text.bubble.fill"
      return (
        StatusReadout.symbolText(symbol, dot + title, tint: waiting.isEmpty ? nil : .systemPurple),
        "Agents " + title, dot + symbol + title
      )
    case "Memory":
      let title = bytes(last?.memory)
      return (StatusReadout.symbolText("memorychip", dot + title), "Memory " + title, dot + title)
    case "Disk Space":
      let title = bytes(last?.diskFree)
      return (
        StatusReadout.symbolText("internaldrive", dot + title), "Disk " + title + " free", dot + title
      )
    case "Overview":
      return (StatusReadout.symbolText("gauge.with.dots.needle.50percent", ""), "Overview", "overview")
    default:
      guard let g = model.recipes.first(where: { $0.id == key }) else {
        return (StatusReadout.symbolText(nil, key), key, key)
      }
      let title = g.recipe.title + " " + g.recipe.display(last.flatMap(g.recipe.value))
      return (StatusReadout.symbolText(nil, dot + title), title, dot + title)
    }
  }

  /// A click opens the tab of the readout under the pointer, with the panel hanging under it.
  /// Without a pointer, such as from VoiceOver, it opens the first readout.
  @objc private func clicked(_ sender: NSStatusBarButton) {
    guard let first = spans.first else { return glance.toggle("Overview", from: sender) }
    var hit = first
    var segment: NSRect?
    if let event = NSApp.currentEvent, event.window === sender.window, let cell = sender.cell {
      let image = cell.imageRect(forBounds: sender.bounds)
      let x = sender.convert(event.locationInWindow, from: nil).x - image.minX
      func distance(_ r: ClosedRange<CGFloat>) -> CGFloat {
        r.contains(x) ? 0 : min(abs(x - r.lowerBound), abs(x - r.upperBound))
      }
      hit = spans.min { distance($0.range) < distance($1.range) } ?? first
      segment = NSRect(
        x: image.minX + hit.range.lowerBound, y: sender.bounds.minY,
        width: hit.range.upperBound - hit.range.lowerBound, height: sender.bounds.height)
    }
    glance.toggle(hit.key, from: sender, segment: segment)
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

/// GaugeMage as a login item. Only an installed app registers, never a development build or a
/// copy that macOS runs from the disk image or a quarantine folder.
enum LoginItem {
  static var installed: Bool {
    let path = Bundle.main.bundlePath
    return path.hasSuffix(".app") && !path.hasPrefix("/Volumes/")
      && !path.contains("/AppTranslocation/") && !path.contains("/.build/")
  }
  static var enabled: Bool { SMAppService.mainApp.status == .enabled }
  static func set(_ on: Bool) {
    guard installed else { return }
    try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
  }
}
