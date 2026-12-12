import Darwin
import MacProbe
import SwiftUI

enum FolderScope: String, CaseIterable {
  case startup = "Startup data"
  case home = "Home"
  case agents = "Agent folders"
  /// Where a scan starts. Agent folders are each measured whole.
  var roots: [URL] {
    switch self {
    case .startup: [URL(fileURLWithPath: "/System/Volumes/Data", isDirectory: true)]
    case .home: [FileManager.default.homeDirectoryForCurrentUser]
    case .agents: AgentFolders.present()
    }
  }
  /// Reports are cached by the scanned path, as before agent folders existed.
  var key: String { self == .agents ? "agents" : roots[0].path }
  /// The folder a row names.
  func url(_ name: String) -> URL {
    self == .agents
      ? URL(fileURLWithPath: (name as NSString).expandingTildeInPath)
      : roots[0].appendingPathComponent(name)
  }
}

/// Folders where coding agents keep sessions, logs and caches, with the agent that owns each.
enum AgentFolders {
  static let known = [
    "~/.codex": "Codex", "~/.gemini": "Gemini CLI and Antigravity", "~/.cursor": "Cursor",
    "~/.factory": "Droid", "~/.local/share/opencode": "OpenCode", "~/.config/opencode": "OpenCode",
    "~/.local/share/goose": "Goose", "~/.config/goose": "Goose", "~/.local/share/crush": "Crush",
    "~/.config/crush": "Crush", "~/.pi": "Pi", "~/.local/share/amp": "Amp", "~/.config/amp": "Amp",
    "~/.copilot": "Copilot CLI", "~/.qwen": "Qwen Code", "~/.aider": "Aider",
  ]
  /// Claude Code's temporary task output.
  static var claudeTemp: String { "/private/tmp/claude-\(getuid())" }
  /// The agent for a row's path. Claude Code also owns every ~/.claude* entry: its settings, its
  /// state file and that file's backups, and folders named for CLAUDE_CONFIG_DIR.
  static func agent(_ path: String) -> String? {
    known[path] ?? (path.hasPrefix("~/.claude") || path == claudeTemp ? "Claude Code" : nil)
  }
  static func present() -> [URL] {
    let fm = FileManager.default
    let home = fm.homeDirectoryForCurrentUser
    let claude = ((try? fm.contentsOfDirectory(atPath: home.path)) ?? [])
      .filter { $0.hasPrefix(".claude") }.map { home.appendingPathComponent($0).path }
    return (known.keys.map { ($0 as NSString).expandingTildeInPath } + claude + [claudeTemp])
      .filter { fm.fileExists(atPath: $0) }.sorted().map { URL(fileURLWithPath: $0) }
  }
}

struct FolderSize: Codable, Identifiable {
  let name: String, allocated: Int64
  var id: String { name }
}

struct FolderReport: Codable {
  let date: Date, largest: [FolderSize], visited: Int, skipped: Int
}

/// Measures folders in parallel with getattrlistbulk, as dfdu does. Each folder stays on its own
/// volume and never follows links. A scan runs only when asked, so it uses up to 8 cores.
enum FolderScanner {
  /// Ranks the first-level folders of one root. With `byRoot`, it measures each root whole, and
  /// a root it cannot read is skipped.
  static func scan(_ roots: [URL], byRoot: Bool = false, progress: (FolderReport) -> Void) throws
    -> FolderReport
  {
    let measured: [(name: String, path: String)]
    if byRoot {
      measured = roots.map { (($0.path as NSString).abbreviatingWithTildeInPath, $0.path) }
    } else if let root = roots.first {
      var volume = stat()
      guard lstat(root.path, &volume) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
      // Folders only, on the root's volume: a mount point or a link is another tree.
      measured = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted().compactMap { name in
        let path = root.appendingPathComponent(name).path
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_dev == volume.st_dev
        else { return nil }
        return (name, path)
      }
    } else {
      measured = []
    }
    guard let job = gm_du_open() else { throw POSIXError(.ENOMEM) }
    defer { gm_du_close(job) }
    for entry in measured { gm_du_add(job, entry.path) }
    func report() -> FolderReport {
      var visited: Int64 = 0
      var skipped: Int64 = 0
      gm_du_counts(job, &visited, &skipped)
      let sizes = measured.indices.compactMap { i -> FolderSize? in
        let total = gm_du_total(job, Int32(i))
        return total < 0 ? nil : FolderSize(name: measured[i].name, allocated: total)
      }
      let sorted = sizes.sorted {
        $0.allocated == $1.allocated ? $0.name < $1.name : $0.allocated > $1.allocated
      }
      return FolderReport(
        date: Date(), largest: Array(sorted.prefix(byRoot ? sorted.count : 5)), visited: Int(visited),
        skipped: Int(skipped))
    }
    let done = DispatchSemaphore(value: 0)
    let threads = Int32(min(8, ProcessInfo.processInfo.activeProcessorCount))
    Thread.detachNewThread {
      gm_du_run(job, threads)
      done.signal()
    }
    while done.wait(timeout: .now() + 1) == .timedOut {
      if Task.isCancelled { gm_du_cancel(job) } else { progress(report()) }
    }
    try Task.checkCancellation()
    return report()
  }
}

@MainActor
final class FolderUsage: ObservableObject {
  @Published var scope = FolderScope.startup { didSet { error = nil } }
  @Published private(set) var running: FolderScope?
  @Published private(set) var partial: FolderReport?
  @Published private(set) var error: String?
  private var reports: [String: FolderReport]
  private var worker: Task<Void, Never>?
  private let cacheKey = "allocatedFolderReports.v1"

  init() {
    reports =
      (UserDefaults.standard.data(forKey: cacheKey).flatMap {
        try? JSONDecoder().decode([String: FolderReport].self, from: $0)
      }) ?? [:]
  }

  var displayed: FolderReport? { report(scope) }
  func report(_ target: FolderScope) -> FolderReport? {
    (running == target ? partial : nil) ?? reports[target.key]
  }

  func start() {
    guard worker == nil else { return }
    let target = scope
    error = nil
    partial = nil
    running = target
    worker = Task.detached(priority: .background) { [weak self] in
      do {
        let report = try FolderScanner.scan(target.roots, byRoot: target == .agents) { value in
          DispatchQueue.main.async { [weak self] in self?.partial = value }
        }
        try Task.checkCancellation()
        await self?.finish(report, target: target)
      } catch {
        await self?.finish(
          nil, target: target, error: error is CancellationError ? nil : error.localizedDescription)
      }
    }
  }

  func cancel() { worker?.cancel() }

  private func finish(_ report: FolderReport?, target: FolderScope, error: String? = nil) {
    if let report {
      reports[target.key] = report
      if let data = try? JSONEncoder().encode(reports) {
        UserDefaults.standard.set(data, forKey: cacheKey)
      }
    }
    self.error = error
    partial = nil
    running = nil
    worker = nil
  }
}

