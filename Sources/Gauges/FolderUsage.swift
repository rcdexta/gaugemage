import Darwin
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

/// Walk metadata on a background worker. fts stays on the starting volume and never follows links.
enum FolderScanner {
  /// Ranks the first-level folders of one root. With `byRoot`, it measures each root whole, and
  /// a root it cannot read is skipped.
  static func scan(_ roots: [URL], byRoot: Bool = false, progress: (FolderReport) -> Void) throws
    -> FolderReport
  {
    guard !roots.isEmpty else { return FolderReport(date: Date(), largest: [], visited: 0, skipped: 0) }
    let paths: [UnsafeMutablePointer<CChar>?] = roots.map { strdup($0.path) }
    defer { paths.forEach { free($0) } }
    guard !paths.contains(nil) else { throw POSIXError(.ENOMEM) }
    let tree = (paths + [nil]).withUnsafeBufferPointer {
      fts_open($0.baseAddress, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil)
    }
    guard let tree else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    defer { fts_close(tree) }
    var totals = [String: Int64]()
    var linkedFiles = Set<ino_t>()
    var folder: String?
    var device: dev_t?
    var visited = 0
    var skipped = 0
    func report() -> FolderReport {
      let sizes: [FolderSize] = totals.map { FolderSize(name: $0.key, allocated: $0.value) }
      let sorted = sizes.sorted {
        $0.allocated == $1.allocated ? $0.name < $1.name : $0.allocated > $1.allocated
      }
      return FolderReport(
        date: Date(), largest: Array(sorted.prefix(byRoot ? sorted.count : 5)), visited: visited,
        skipped: skipped)
    }
    let clock = ContinuousClock()
    var lastProgress = clock.now
    while true {
      try Task.checkCancellation()
      let deadline = clock.now.advanced(by: .milliseconds(4))
      for _ in 0..<512 {
        errno = 0
        guard let pointer = fts_read(tree) else {
          if errno != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
          return report()
        }
        let entry = pointer.pointee
        let kind = Int32(entry.fts_info)
        if kind == FTS_DP { continue }
        if kind == FTS_ERR || kind == FTS_DNR || kind == FTS_NS || kind == FTS_DC {
          if entry.fts_level == 0 && !byRoot {
            throw POSIXError(POSIXErrorCode(rawValue: entry.fts_errno) ?? .EIO)
          }
          skipped += 1
        } else if let stat = entry.fts_statp?.pointee {
          if entry.fts_level == 0 {
            device = stat.st_dev
            if byRoot { folder = (String(cString: entry.fts_path) as NSString).abbreviatingWithTildeInPath }
          }
          if entry.fts_level == 1 && !byRoot {
            folder =
              kind == FTS_D && stat.st_dev == device
              ? URL(
                fileURLWithFileSystemRepresentation: entry.fts_path, isDirectory: true,
                relativeTo: nil
              ).lastPathComponent : nil
          }
          if let folder, stat.st_dev == device,
            kind == FTS_D || stat.st_nlink <= 1 || linkedFiles.insert(stat.st_ino).inserted
          {
            totals[folder, default: 0] += Int64(stat.st_blocks) * 512
          }
        }
        visited += 1
        if clock.now >= deadline { break }
      }
      if lastProgress.duration(to: clock.now) >= .seconds(1) {
        progress(report())
        lastProgress = clock.now
      }
      Thread.sleep(forTimeInterval: 0.045)
    }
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

