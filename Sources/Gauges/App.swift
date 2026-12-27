import AppKit
import Combine
import ServiceManagement
import SwiftUI

struct Preferences: View {
  @ObservedObject var model: Model
  enum Pane: String, CaseIterable {
    case general = "General", menuBar = "Menu Bar", wishes = "Wishes"

    var symbol: String {
      switch self {
      case .general: "gearshape"
      case .menuBar: "menubar.rectangle"
      case .wishes: "wand.and.sparkles"
      }
    }
  }
  let pane: Pane
  @State private var openAtLogin = LoginItem.enabled
  @AppStorage("wishShortcut") private var wishShortcut = true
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
            Note("The accent color draws graphs. Orange and red always mean pressure.")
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
            Toggle(key, isOn: pinned(key))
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
      case .wishes:
        Section {
          Toggle("Make a wish from any app with \(HotKey.label)", isOn: $wishShortcut)
          Picker("Spells written by", selection: $model.provider) {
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
            "If GaugeMage cannot measure a wish itself, this tool writes a short script for it. The tool gets only your words and uses your own sign-in. You read every spell before its first run. A spell runs in a sandbox: it cannot change files, and it reaches only the folders and the network that you approved."
          )
        }
        Section {
          ForEach(model.recipes) { gauge in
            LabeledContent(gauge.recipe.title) {
              Text(
                gauge.recipe.spell.map { model.needsCast(gauge) ? "Not cast" : "Spell, every " + SpellText.span($0.every) }
                  ?? GaugeDetail.source(gauge.recipe))
                .foregroundStyle(.secondary).lineLimit(1)
            }
          }
          if model.recipes.isEmpty {
            Text("No gauges yet. Your wishes appear here.").foregroundStyle(.secondary)
          }
          HStack {
            Button("Show in Finder") { NSWorkspace.shared.open(Paths.recipes) }
            Button("Reload") {
              do { try model.reloadRecipes() } catch { model.issue = error.localizedDescription }
            }
          }
          if let issue = model.issue { Text(issue).foregroundStyle(InstrumentTheme.warning) }
        } header: {
          Text("Spellbook · \(model.recipes.count) gauges")
        }
      }
    }
    .formStyle(.grouped)
    // Each tab is as tall as its content, so no tab ends in a blank half window.
    .scrollDisabled(true)
    .frame(width: 500)
    .fixedSize(horizontal: false, vertical: true)
  }

  private func pinned(_ key: String) -> Binding<Bool> {
    Binding(get: { model.pins.contains(key) }, set: { model.pin(key, $0) })
  }

  private var orderNote: some View {
    // The same filter the menu bar uses, so a removed gauge never shows here.
    let shown = model.pins.filter { (Model.builtInSignals + model.recipes.map(\.id)).contains($0) }
    return Note(
      shown.isEmpty
        ? "Nothing is on. The menu bar shows one GaugeMage icon."
        : "Menu bar order, left to right: " + shown.map(model.title).joined(separator: ", ")
          + ". Newly turned on items go to the right.")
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
    settings: { [weak self] in self?.openSettings($0) },
    float: { [weak self] in self?.instruments.show(.gauge($0), at: nil) })
  private var hotKey: HotKey?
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
    hotKey = HotKey { [weak self] in self?.makeWish() }
    UserDefaults.standard.publisher(for: \.wishShortcut).sink { [weak self] _ in
      DispatchQueue.main.async { self?.hotKey?.update() }
    }.store(in: &tokens)
    Updater.shared.start()
    if LoginItem.installed { DispatchQueue.global(qos: .utility).async { AgentHooks.removeLeftovers() } }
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
      // A new readout does not close the panel that added it. A removed one closes its own panel.
      if let open = glance.key, ordered.contains(open), !keys.contains(open) { glance.close() }
      ordered = keys
    }
    if statusItem == nil {
      let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
      item.autosaveName = "GaugeMage.readouts"
      item.button?.target = self
      item.button?.action = #selector(clicked(_:))
      // The menu waits for the release. Opened on the press, it swallows the next click on macOS 27.
      item.button?.sendAction(on: [.leftMouseDown, .rightMouseUp])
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
    if let open = spans.first(where: { $0.key == glance.key }) { glance.mark(rect(open.range, in: b), in: b) }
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
      let title = "\(runs.filter { $0.state == "active" }.count)"
      return (StatusReadout.symbolText("terminal", dot + title), "Active agents " + title, dot + title)
    case "Power":
      let title = watts(last?.power.map { $0.mac ?? $0.measured })
      return (StatusReadout.symbolText("bolt.fill", dot + title), "Power " + title, dot + title)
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
      let value = last.flatMap(g.recipe.value), symbol = Symbol.known(g.recipe.symbol)
      let title = g.recipe.short(value)
      return (
        StatusReadout.symbolText(symbol, dot + title), g.recipe.title + " " + g.recipe.display(value),
        dot + title + symbol
      )
    }
  }

  /// Where a readout sits in the button.
  private func rect(_ range: ClosedRange<CGFloat>, in button: NSStatusBarButton) -> NSRect {
    let image = button.cell?.imageRect(forBounds: button.bounds) ?? button.bounds
    return NSRect(
      x: image.minX + range.lowerBound, y: button.bounds.minY,
      width: range.upperBound - range.lowerBound, height: button.bounds.height)
  }

  /// The item on the display under the pointer, in screen coordinates. Every display draws it at the
  /// same distance from its right edge. nil when the pointer is elsewhere, such as with VoiceOver.
  private func pointedFrame(_ window: NSWindow) -> NSRect? {
    let pointer = NSEvent.mouseLocation
    guard let home = window.screen?.frame,
      let here = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })?.frame
    else { return nil }
    let frame = window.frame.offsetBy(dx: here.maxX - home.maxX, dy: here.maxY - home.maxY)
    return NSMouseInRect(pointer, frame.insetBy(dx: -2, dy: -2), false) ? frame : nil
  }

  /// A click opens the tab of the readout under the pointer, with the panel hanging under it.
  /// Without a pointer it opens the first readout. A right click opens the menu.
  @objc private func clicked(_ sender: NSStatusBarButton) {
    guard let window = sender.window, let first = spans.first else { return }
    // macOS 27 reports every click at the middle of the item, so the pointer decides, not the event.
    let pointed = pointedFrame(window)
    let frame = pointed ?? window.frame
    let origin = sender.convert(rect(0...0, in: sender), to: nil).minX + frame.minX
    let hit = pointed == nil
      ? first : spans[StatusReadout.index(at: NSEvent.mouseLocation.x - origin, in: spans.map(\.range))]
    let corner = NSPoint(x: origin + hit.range.lowerBound, y: frame.minY)
    let readout = rect(hit.range, in: sender)
    if NSApp.currentEvent?.type == .rightMouseUp {
      showMenu(for: hit.key, at: corner, readout: readout, in: sender)
    } else if NSEvent.modifierFlags.contains(.control) {
      // Control-click arrives as a press, so give the release time to pass.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
        self.showMenu(for: hit.key, at: corner, readout: readout, in: sender)
      }
    } else {
      glance.toggle(hit.key, from: sender, readout: readout, under: corner)
    }
  }

  /// The menu behind a right click: what the menu bar shows, then the app's own commands.
  private func showMenu(for key: String, at corner: NSPoint, readout: NSRect, in button: NSStatusBarButton) {
    glance.close()
    let menu = NSMenu()
    menu.addItem(.sectionHeader(title: "Show in Menu Bar"))
    for key in Model.builtInSignals + model.recipes.map(\.id) {
      let item = menu.addItem(withTitle: model.title(key), action: #selector(togglePin(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = key
      item.state = model.pins.contains(key) ? .on : .off
    }
    menu.addItem(.separator())
    let wish = menu.addItem(withTitle: "Make a Wish…", action: #selector(makeWish), keyEquivalent: "w")
    wish.keyEquivalentModifierMask = [.control, .option]
    wish.target = self
    let open = menu.addItem(withTitle: "Open GaugeMage", action: #selector(openPane(_:)), keyEquivalent: "")
    open.target = self
    open.representedObject =
      Model.builtInSignals.contains(key) ? key : key == "Overview" ? nil : Pane.gauge(key)
    menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: "").target = self
    menu.addItem(withTitle: "Quit GaugeMage", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    glance.mark(readout, in: button)
    menu.popUp(positioning: nil, at: corner, in: nil)
    glance.unmark()
  }

  @objc private func togglePin(_ item: NSMenuItem) {
    guard let key = item.representedObject as? String else { return }
    model.pin(key, item.state == .off)
  }

  /// Opens the wish tab under the first readout, on the display with the pointer.
  @objc private func makeWish() {
    guard let button = statusItem?.button, let window = button.window, let home = window.screen?.frame else { return }
    let here = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }?.frame ?? home
    glance.wish(
      under: NSPoint(
        x: button.convert(rect(0...0, in: button), to: nil).minX + window.frame.minX + here.maxX - home.maxX,
        y: window.frame.minY + here.maxY - home.maxY))
  }

  @objc private func openPane(_ item: NSMenuItem) { openWindow(item.representedObject as? String) }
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

extension UserDefaults {
  @objc dynamic var wishShortcut: Bool { object(forKey: "wishShortcut") as? Bool ?? true }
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
