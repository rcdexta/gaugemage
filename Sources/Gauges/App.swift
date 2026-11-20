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
  private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content)
    -> some View
  {
    VStack(alignment: .leading, spacing: 7) {
      Text(title).font(skin.heading).accessibilityAddTraits(.isHeader)
      VStack(alignment: .leading, spacing: 9, content: content)
        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        .background(skin.well, in: RoundedRectangle(cornerRadius: skin.radius))
    }
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        section("Appearance") {
          Picker("Appearance", selection: $model.appearance) {
            ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
          }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity)
          LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            ForEach(InstrumentTheme.names, id: \.self) { name in
              Button {
                model.palette = name
              } label: {
                ThemeTile(
                  skin: InstrumentTheme(name, dark: scheme == .dark),
                  selected: model.palette == name)
              }.buttonStyle(.plain)
            }
          }

        }
        section("Pinned signals") {
          Picker("CPU graph", selection: $model.coreMenu) {
            Text("Per-core load").tag(true)
            Text("Total load history").tag(false)
          }
          ForEach(Model.builtInSignals + model.recipes.map(\.id), id: \.self) { key in
            Toggle(
              model.recipes.first { $0.id == key }?.recipe.title ?? key,
              isOn: Binding(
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
        section("Wishes") {
          Picker("Draft custom wishes with", selection: $model.provider) {
            Text("Codex").tag("Codex")
            Text("Claude Code").tag("Claude Code")
          }
          Text(
            "Suggestions run locally. Submitting a custom wish sends its text to your signed-in command-line provider."
          ).font(.caption).foregroundStyle(skin.muted)
          HStack {
            Button("Open gauge files") { NSWorkspace.shared.open(Paths.recipes) }
            Button("Reload files") {
              do { try model.reloadRecipes() } catch { model.issue = error.localizedDescription }
            }
          }
        }
      }.padding(16)
    }.frame(width: 460, height: 590)
      .font(.system(size: 13, design: skin.design)).foregroundStyle(skin.ink).tint(skin.trace)
      .background(skin.paper.ignoresSafeArea())

  }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
  let model = Model()
  private var status = [String: NSStatusItem](), ordered = [String](),
    tokens = Set<AnyCancellable>()
  private lazy var instruments = InstrumentWindows(model: model)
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
        let points = model.coreMenu ? last?.cores ?? [] : model.history.suffix(20).map(\.cpu)
        let label = (model.stale ? "· " : "") + title
        if label + String(model.coreMenu) != lastCPUText || points != lastCPU || b.image == nil {
          lastCPUText = label + String(model.coreMenu)
          lastCPU = points
          b.image = StatusReadout.cpu(label, points: points, perCore: model.coreMenu)
          b.imagePosition = .imageOnly
        }
      case "Network":
        let down = rate(last?.rx)
        let up = rate(last?.tx)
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
          [reading.routeLabel.map { "Default route: " + $0 }, reading.networkLabel].compactMap {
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
    model.view = key
    model.selection = nil
    let vc = NSHostingController(
      rootView: Inspector(
        model: model, settings: { [weak self] in self?.openSettings() },
        quit: { NSApp.terminate(nil) },
        detach: { [weak self] gauge, point in
          self?.instruments.show(gauge, at: point)
        }))
    host = vc
    popover.contentViewController = vc
    popover.contentSize = NSSize(width: 545, height: 610)
    popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
    popover.contentViewController?.view.window?.makeKey()
  }
  func popoverDidClose(_ notification: Notification) {
    if !popover.isShown {
      host = nil
      popover.contentViewController = nil
    }
  }
  @objc func openSettings() {
    popover.performClose(nil)
    if settingsWindow == nil {
      let w = NSWindow(
        contentViewController: NSHostingController(rootView: Preferences(model: model)))
      w.title = "GaugeMage Settings"
      w.styleMask = [.titled, .closable, .fullSizeContentView]
      w.titlebarAppearsTransparent = true
      w.titlebarSeparatorStyle = .none
      w.isReleasedWhenClosed = false
      w.center()
      settingsWindow = w
    }
    NSApp.activate(ignoringOtherApps: true)
    settingsWindow?.makeKeyAndOrderFront(nil)
  }
}
