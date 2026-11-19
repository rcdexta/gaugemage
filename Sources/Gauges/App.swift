import AppKit
import Combine
import SwiftUI

extension Notification.Name {
  static let gaugeFilePicker = Notification.Name("GaugeMage.filePicker")
}

struct Preferences: View {
  @Environment(\.colorScheme) private var scheme
  @ObservedObject var model: Model
  var body: some View {
    Form {
      Section("Appearance") {
        Picker("Appearance", selection: $model.appearance) {
          ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
        }.pickerStyle(.segmented)
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
          ForEach(InstrumentTheme.names, id: \.self) { name in
            Button {
              model.palette = name
            } label: {
              ThemeTile(
                skin: InstrumentTheme(name, dark: scheme == .dark), selected: model.palette == name)
            }.buttonStyle(.plain)
          }
        }

      }
      Section("Pinned signals") {
        ForEach(["CPU", "Network", "Memory"] + model.recipes.map(\.id), id: \.self) { key in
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
      Section("Wishes") {
        Picker("Draft custom wishes with", selection: $model.provider) {
          Text("Codex").tag("Codex")
          Text("Claude Code").tag("Claude Code")
        }
        Text(
          "Suggestions run locally. Submitting a custom wish sends its text to your signed-in command-line provider."
        ).font(.caption).foregroundStyle(.secondary)
        HStack {
          Button("Open gauge files") { NSWorkspace.shared.open(Paths.recipes) }
          Button("Reload files") {
            do { try model.reloadRecipes() } catch { model.issue = error.localizedDescription }
          }
        }
      }
    }.formStyle(.grouped).padding(8).frame(width: 460, height: 590)
  }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
  let model = Model()
  private var status = [String: NSStatusItem](), ordered = [String](),
    tokens = Set<AnyCancellable>()
  private var settingsWindow: NSWindow?
  private let popover = NSPopover()
  private var host: NSHostingController<Inspector>?
  private var anchor: String?, lastCPU: [Double] = []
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
    let allowed = Set(["CPU", "Network", "Memory"] + model.recipes.map(\.id))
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
        item.length = 69
        title = last.map { String(format: "%.0f%%", $0.cpu) } ?? "…"
        let points = model.history.suffix(20).map(\.cpu)
        if points != lastCPU || b.image == nil {
          lastCPU = points
          let img = NSImage(size: NSSize(width: 28, height: 15), flipped: false) { _ in
            NSColor.black.setFill()
            for (i, v) in points.enumerated() {
              NSBezierPath(
                rect: NSRect(x: CGFloat(i) * 1.35, y: 1, width: 1.05, height: max(1, 13 * v / 100))
              ).fill()
            }
            return true
          }
          img.isTemplate = true
          b.image = img
          b.imagePosition = .imageLeading
        }
      case "Network": title = "↓ " + rate(last?.rx) + "\n↑ " + rate(last?.tx)
      case "Memory":
        title = bytes(last?.memory)
        symbol = "memorychip"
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
      if b.attributedTitle.string != title {
        let small = key == "Network"
        let style = NSMutableParagraphStyle()
        if small {
          style.minimumLineHeight = 10
          style.maximumLineHeight = 10
        }
        b.attributedTitle = NSAttributedString(
          string: title,
          attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: small ? 9 : 12, weight: .medium),
            .paragraphStyle: style,
          ])
        if small { item.length = 78 }
      }
      b.toolTip = "GaugeMage · " + key + (model.stale ? " · awaiting fresh readings" : "")
      b.setAccessibilityLabel("GaugeMage " + key + " " + title)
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
        quit: { NSApp.terminate(nil) }))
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
      w.styleMask = [.titled, .closable]
      w.isReleasedWhenClosed = false
      w.center()
      settingsWindow = w
    }
    NSApp.activate(ignoringOtherApps: true)
    settingsWindow?.makeKeyAndOrderFront(nil)
  }
}
