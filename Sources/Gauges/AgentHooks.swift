import Foundation

/// Opt-in hooks that let Claude Code and Codex report run and approval events to GaugeMage.
/// Only GaugeMage's own entries are added or removed. Other hooks are left as they are.
enum AgentHooks {
  struct Target: Identifiable, Equatable {
    var id: String { file.path }
    let agent: String, file: URL
    var label: String { file.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }
  }

  static func targets() -> [Target] {
    let fm = FileManager.default
    let home = URL(fileURLWithPath: NSHomeDirectory())
    let claude = ((try? fm.contentsOfDirectory(atPath: home.path)) ?? [])
      .filter { $0 == ".claude" || $0.hasPrefix(".claude-") }.sorted()
      .map { home.appendingPathComponent($0) }
      .filter { fm.fileExists(atPath: $0.appendingPathComponent("projects").path) }
      .map { Target(agent: "Claude Code", file: $0.appendingPathComponent("settings.json")) }
    let codex = home.appendingPathComponent(".codex")
    return claude
      + (fm.fileExists(atPath: codex.path)
        ? [Target(agent: "Codex", file: codex.appendingPathComponent("hooks.json"))] : [])
  }

  /// Exit quietly when GaugeMage is moved or deleted, so a stale hook never shows an error.
  static func command(_ target: Target) -> String {
    let exe = (Bundle.main.executablePath ?? "").replacingOccurrences(of: "'", with: "'\\''")
    let agent = target.agent == "Codex" ? "codex" : "claude"
    return "[ -x '\(exe)' ] && '\(exe)' --hook \(agent) || true " + marker
  }
  /// A shell comment that identifies GaugeMage's entries wherever the app is installed.
  static let marker = "# GaugeMage run hook"

  private static func events(_ target: Target) -> [(String, String?)] {
    target.agent == "Codex"
      ? ["SessionStart", "UserPromptSubmit", "PermissionRequest", "PostToolUse", "Stop"].map { ($0, nil) }
      : [
        ("SessionStart", nil), ("UserPromptSubmit", nil), ("PermissionRequest", nil),
        ("PermissionDenied", nil), ("PostToolUse", nil), ("Stop", nil),
        ("Notification", "idle_prompt|elicitation_dialog"),
      ]
  }

  private static func isOurs(_ handler: Any) -> Bool {
    guard let command = (handler as? [String: Any])?["command"] as? String else { return false }
    return command.contains(marker)
  }

  private static func load(_ file: URL) throws -> [String: Any] {
    guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
    let data = try Data(contentsOf: file)
    if data.isEmpty { return [:] }
    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw Failure(file.lastPathComponent + " is not a JSON object. GaugeMage left it unchanged.")
    }
    return object
  }

  static func installed(_ target: Target) -> Bool {
    let hooks = (try? load(target.file))?["hooks"] as? [String: Any] ?? [:]
    return hooks.values.contains { groups in
      ((groups as? [[String: Any]]) ?? []).contains { group in
        ((group["hooks"] as? [Any]) ?? []).contains(where: isOurs)
      }
    }
  }

  static func install(_ target: Target) throws {
    var root = try load(target.file)
    var hooks = strip(root["hooks"] as? [String: Any] ?? [:])
    for (event, matcher) in events(target) {
      var handler: [String: Any] = ["type": "command", "command": command(target)]
      // Claude Code runs async hooks in the background, so logging never delays the agent.
      if target.agent == "Claude Code" { handler["async"] = true }
      var group: [String: Any] = ["hooks": [handler]]
      if let matcher { group["matcher"] = matcher }
      hooks[event] = ((hooks[event] as? [Any]) ?? []) + [group]
    }
    root["hooks"] = hooks
    try write(root, to: target.file)
  }

  static func remove(_ target: Target) throws {
    var root = try load(target.file)
    let hooks = strip(root["hooks"] as? [String: Any] ?? [:])
    if hooks.isEmpty { root.removeValue(forKey: "hooks") } else { root["hooks"] = hooks }
    try write(root, to: target.file)
  }

  private static func strip(_ hooks: [String: Any]) -> [String: Any] {
    var out = [String: Any]()
    for (event, value) in hooks {
      guard let groups = value as? [[String: Any]] else {
        out[event] = value
        continue
      }
      let kept = groups.compactMap { group -> [String: Any]? in
        guard let handlers = group["hooks"] as? [Any] else { return group }
        let rest = handlers.filter { !isOurs($0) }
        if rest.isEmpty { return nil }
        var copy = group
        copy["hooks"] = rest
        return copy
      }
      if !kept.isEmpty { out[event] = kept }
    }
    return out
  }

  private static func write(_ root: [String: Any], to link: URL) throws {
    let fm = FileManager.default
    // Write through a symlinked dotfile instead of replacing the link.
    let file = link.resolvingSymlinksInPath()
    let backup = file.appendingPathExtension("gaugemage-backup")
    if fm.fileExists(atPath: file.path), !fm.fileExists(atPath: backup.path) {
      try fm.copyItem(at: file, to: backup)
    }
    var data = try JSONSerialization.data(
      withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    data.append(10)
    try data.write(to: file, options: .atomic)
  }
}
