import Foundation

/// Earlier versions could add hooks to Claude Code and Codex to track approvals. This version has
/// no use for them, so it takes out its own entries. Other hooks are left as they are.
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

  /// A shell comment that identifies GaugeMage's entries wherever the app is installed.
  static let marker = "# GaugeMage run hook"

  /// Removes every entry that an earlier version installed, and its event log.
  static func removeLeftovers() {
    for target in targets() where installed(target) { try? remove(target) }
    try? FileManager.default.removeItem(at: Paths.root.appendingPathComponent("Runs"))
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
