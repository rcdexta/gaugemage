import AppKit
import Combine
import SwiftUI

extension Notification.Name {
  static let gaugeFilePicker = Notification.Name("GaugeMage.filePicker")
}

struct Preferences: View {
  @Environment(\.colorScheme) private var scheme
  @ObservedObject var model: Model
  private var skin: InstrumentTheme { InstrumentTheme(model.palette, dark: scheme == .dark) }
  enum Pane: String, CaseIterable {
    case appearance = "Appearance", menuBar = "Menu Bar", wishes = "Wishes"

    var symbol: String {
      switch self {
      case .appearance: "paintpalette"
      case .menuBar: "menubar.rectangle"
      case .wishes: "wand.and.stars"
      }
    }
  }
  let pane: Pane

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(pane == .appearance ? model.palette : pane.rawValue)
        .font(skin.heading).foregroundStyle(skin.mastheadInk)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).padding(.vertical, 9)
        .background(skin.mastheadPaper)
      settingsForm
    }.frame(width: 490, height: 500).background(skin.paper)
  }

  private var settingsForm: some View {
    Form {
      switch pane {
      case .appearance:
        Section {
          Picker("Appearance", selection: $model.appearance) {
            ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
          }.pickerStyle(.segmented)
        }
        .listRowBackground(skin.well)
        Section("Theme") {
          LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            ForEach(InstrumentTheme.names, id: \.self) { name in
              Button {
                model.palette = name
              } label: {
                ThemeTile(skin: InstrumentTheme(name, dark: scheme == .dark),
                  selected: model.palette == name, model: model)
              }.buttonStyle(.plain)
            }
          }.padding(.vertical, 4)
        }
        .listRowBackground(skin.well)
        if let reading = model.latest {
          Section("Chip meter preview") {
            ChipView(frames: model.history, reading: reading, skin: skin, end: model.chipEnd,
              stale: model.stale)
              .padding(8).foregroundStyle(skin.ink)
              .background(skin.paper, in: RoundedRectangle(cornerRadius: 6))
          }.listRowBackground(skin.well)
        }
      case .menuBar:
        Section("Pinned signals") {
          ForEach(Model.builtInSignals + model.recipes.map(\.id), id: \.self) { key in
            Toggle(model.recipes.first { $0.id == key }?.recipe.title ?? key, isOn: Binding(
              get: { model.pins.contains(key) },
              set: { on in
                if on {
                  if !model.pins.contains(key) { model.pins.append(key) }
                } else {
                  model.pins.removeAll { $0 == key }
                }
              }))
          }
        }
        .listRowBackground(skin.well)
        Section {
          Picker("CPU graph", selection: $model.cpuMenuStyle) {
            Text("One bar per core").tag("Cores")
            Text("Cluster load").tag("Clusters")
            Text("Total load history").tag("History")
          }
        }
        .listRowBackground(skin.well)
      case .wishes:
        Section {
          Picker("Draft custom wishes with", selection: $model.provider) {
            Text("Codex").tag("Codex")
            Text("Claude Code").tag("Claude Code")
          }
        } footer: {
          Text("Suggestions run locally. Submitting a custom wish sends its text to your signed-in command-line provider.")
        }
        .listRowBackground(skin.well)
        Section("Gauge files") {
          HStack {
            Button("Open gauge files") { NSWorkspace.shared.open(Paths.recipes) }
            Button("Reload files") {
              do { try model.reloadRecipes() } catch { model.issue = error.localizedDescription }
            }
          }
        }.listRowBackground(skin.well)
      }
    }.formStyle(.grouped).scrollContentBackground(.hidden).scrollIndicators(.never)
      .font(skin.bodyFont).foregroundStyle(skin.ink, skin.muted)
  }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
  let model = Model()
  private var status = [String: NSStatusItem](), ordered = [String](),
    tokens = Set<AnyCancellable>()
  private lazy var instruments = InstrumentWindows(model: model) { [weak self] in
    guard let self, let key = self.status["CPU"] == nil ? self.ordered.first : "CPU",
      let button = self.status[key]?.button
    else { return }
    self.show(key, button)
    self.model.view = "CPU"
    self.model.selection = self.model.chipFinding?.sample
  }
  private var settingsWindow: NSWindow?
  private let popover = NSPopover()
  private var host: NSHostingController<Inspector>?
  private var anchor: String?, lastCPU: [Double] = []
  private var lastCPUText = "", lastNetworkText = ""
  func applicationDidFinishLaunching(_ notification: Notification) {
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
    popover.behavior = .transient
    popover.animates = false
    popover.delegate = self
    NotificationCenter.default.publisher(for: .gaugeFilePicker).sink { [weak self] n in
      self?.popover.behavior = (n.object as? Bool) == true ? .applicationDefined : .transient
    }.store(in: &tokens)
    model.start()
    model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateItems() }
      .store(in: &tokens)
    updateItems()
  }
  func applicationWillTerminate(_ notification: Notification) { model.stop() }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if let id = ordered.first, let b = status[id]?.button { show(id, b) }
    return true
  }
  private func installMenu() {
    let m = NSMenu()
    let root = NSMenuItem()
    root.submenu = NSMenu()
    m.addItem(root)
    let settings = NSMenuItem(
      title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
    settings.target = self
    root.submenu?.addItem(settings)
    root.submenu?.addItem(
      withTitle: "Quit GaugeMage", action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q")
    let edit = NSMenuItem()
    edit.submenu = NSMenu(title: "Edit")
    m.addItem(edit)
    for (name, selector, key) in [
      ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"),
      ("Select All", "selectAll:", "a"),
    ] {
      edit.submenu?.addItem(withTitle: name, action: Selector(selector), keyEquivalent: key)
    }
    NSApp.mainMenu = m
  }
  private func updateItems() {
    let allowed = Set(Model.builtInSignals + model.recipes.map(\.id))
    var keys = model.pins.filter { allowed.contains($0) }
    if keys.isEmpty { keys = ["Overview"] }
    if keys != ordered {
      for item in status.values { NSStatusBar.system.removeStatusItem(item) }
      status.removeAll()
      ordered = keys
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
          points = ChipHardware.current.groups(for: cores.count).filter { !$0.ids.isEmpty }.map {
            bank in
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
          attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
          ])
      }
      let links =
        key == "Network"
        ? last.map { reading in
          [
            reading.routeLabel.map { "Default route: " + $0 },
            reading.links?.map {
              $0.transport + " (" + $0.device + ") ↓ " + rate($0.down) + " ↑ " + rate($0.up)
            }.joined(separator: "\n") ?? reading.networkLabel,
          ].compactMap {
            $0
          }.joined(separator: " · ")
        } : nil
      b.toolTip =
        (["GaugeMage", key, links, model.stale ? "awaiting fresh readings" : nil] as [String?])
        .compactMap { $0 }.joined(separator: " · ")
      b.setAccessibilityLabel("GaugeMage " + key + " " + title + (links.map { " · " + $0 } ?? ""))
    }
  }
  @objc private func clicked(_ sender: NSStatusBarButton) {
    let key = sender.identifier?.rawValue ?? "Overview"
    if popover.isShown && anchor == key { popover.performClose(nil) } else { show(key, sender) }
  }
  private func show(_ key: String, _ sender: NSStatusBarButton) {
    if popover.isShown { popover.performClose(nil) }
    anchor = key
    sender.highlight(true)
    let widget = model.recipes.first { $0.id == key }
    model.view = widget?.recipe.owningPane ?? key
    model.selection = nil
    let vc = NSHostingController(
      rootView: Inspector(
        model: model, initialWidget: widget?.id, settings: { [weak self] in self?.openSettings() },
        quit: { NSApp.terminate(nil) },
        detach: { [weak self] gauge, point in
          self?.instruments.show(gauge, at: point)
        }))
    host = vc
    popover.appearance = NSApp.appearance
    popover.contentViewController = vc
    popover.contentSize = NSSize(width: 545, height: 610)
    popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
    popover.contentViewController?.view.window?.makeKey()
  }
  func popoverDidClose(_ notification: Notification) {
    if !popover.isShown {
      if let anchor { status[anchor]?.button?.highlight(false) }
      anchor = nil
      host = nil
      popover.contentViewController = nil
    }
  }
  @objc func openSettings() {
    popover.performClose(nil)
    if settingsWindow == nil {
      let tabs = NSTabViewController()
      tabs.tabStyle = .toolbar
      tabs.canPropagateSelectedChildViewControllerTitle = false
      tabs.title = "GaugeMage Settings"
      for pane in Preferences.Pane.allCases {
        let item = NSTabViewItem(viewController: NSHostingController(
          rootView: Preferences(model: model, pane: pane)))
        item.label = pane.rawValue
        item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
        tabs.addTabViewItem(item)
      }
      let w = NSWindow(contentViewController: tabs)
      w.title = "GaugeMage Settings"
      w.styleMask = [.titled, .closable]
      w.toolbarStyle = .preference
      w.setContentSize(NSSize(width: 490, height: 500))
      w.isReleasedWhenClosed = false
      w.center()
      settingsWindow = w
    }
    NSApp.activate(ignoringOtherApps: true)
    settingsWindow?.makeKeyAndOrderFront(nil)
  }
}
