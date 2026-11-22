import Darwin
import SwiftUI

enum FolderScope: String, CaseIterable {
  case startup = "Startup data"
  case home = "Home"
  var root: URL {
    self == .home
      ? FileManager.default.homeDirectoryForCurrentUser
      : URL(fileURLWithPath: "/System/Volumes/Data", isDirectory: true)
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
  static func scan(_ root: URL, progress: (FolderReport) -> Void) throws -> FolderReport {
    guard let path = strdup(root.path) else { throw POSIXError(.ENOMEM) }
    defer { free(path) }
    let tree = [path, nil].withUnsafeBufferPointer {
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
        date: Date(), largest: Array(sorted.prefix(5)), visited: visited, skipped: skipped)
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
          if entry.fts_level == 0 {
            throw POSIXError(POSIXErrorCode(rawValue: entry.fts_errno) ?? .EIO)
          }
          skipped += 1
        } else if let stat = entry.fts_statp?.pointee {
          if entry.fts_level == 0 { device = stat.st_dev }
          if entry.fts_level == 1 {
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

  var displayed: FolderReport? {
    (running == scope ? partial : nil) ?? reports[scope.root.path]
  }

  func start() {
    guard worker == nil else { return }
    let target = scope
    error = nil
    partial = nil
    running = target
    worker = Task.detached(priority: .background) { [weak self] in
      do {
        let report = try FolderScanner.scan(target.root) { value in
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
      reports[target.root.path] = report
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

struct FolderUsageView: View {
  @ObservedObject var usage: FolderUsage
  let skin: InstrumentTheme
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack {
        Text("Largest folders").bold()
        Spacer()
        Picker("Folder scope", selection: $usage.scope) {
          ForEach(FolderScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.labelsHidden().fixedSize().disabled(usage.running != nil)
        if usage.running != nil {
          Button("Cancel") { usage.cancel() }
        } else {
          Button(usage.displayed == nil ? "Scan" : "Rescan") { usage.start() }
        }
      }
      if let report = usage.displayed {
        if !report.largest.isEmpty {
          HStack {
            Text("Folder")
            Spacer()
            Text("Allocated")
          }.foregroundStyle(skin.muted)
        } else if usage.running == nil {
          Text("No readable folders found.").foregroundStyle(skin.muted)
        }
        ForEach(report.largest) { folder in
          HStack {
            Text(folder.name).lineLimit(1).truncationMode(.middle)
              .help(usage.scope.root.appendingPathComponent(folder.name).path)
            Spacer()
            Text(bytes(Double(folder.allocated))).monospacedDigit()
          }
        }
        Text(
          usage.running != nil && usage.partial != nil
            ? "Scanning · provisional · \(report.visited.formatted()) entries"
            : "Last scan " + report.date.formatted(date: .abbreviated, time: .shortened)
        )
        .foregroundStyle(skin.muted)
        if report.skipped > 0 {
          Text("\(report.skipped.formatted()) unreadable entries skipped").foregroundStyle(
            skin.muted)
        }
      } else {
        Text(
          usage.running == nil
            ? "Scan to rank the five largest immediate folders." : "Scanning folder metadata…"
        )
        .foregroundStyle(skin.muted)
      }
      if let error = usage.error { Text(error).foregroundStyle(skin.ink) }
    }.font(.caption).buttonStyle(.bordered).controlSize(.small)
      .help(
        "Allocated space in readable folders on this volume. Shared APFS blocks can appear in multiple cloned files."
      )
  }
}
