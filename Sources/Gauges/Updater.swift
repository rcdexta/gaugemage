import AppKit
import CryptoKit

/// Keeps GaugeMage up to date. Once a day it reads update.json from gaugemage.app. A newer version is
/// downloaded, and it must carry a valid signature from GaugeMageUpdateKey in Info.plist before it is
/// opened. It installs when GaugeMage quits, when the Mac is idle with no GaugeMage window open (a restart
/// closes floating windows), or when you choose Install in the menu. The request carries no identifiers.
@MainActor final class Updater: ObservableObject {
  static let shared = Updater()

  struct Feed: Decodable, Equatable { let version: String, build: Int, url: URL, size: Int, signature: String }
  struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
  }

  @Published var automatic = UserDefaults.standard.object(forKey: "updatesAutomatically") as? Bool ?? true {
    didSet { UserDefaults.standard.set(automatic, forKey: "updatesAutomatically") }
  }
  /// The version that installs next, once it is downloaded and checked.
  @Published private(set) var ready: String?
  @Published private(set) var checking = false
  @Published private(set) var status = ""

  private var staged: URL?
  private var timer: Timer?
  private static let override = ProcessInfo.processInfo.environment["GAUGEMAGE_UPDATE_FEED"]
  private static var feed: URL { URL(string: override ?? "https://gaugemage.app/update.json")! }
  private static var idleNeeded: TimeInterval {
    #if DEBUG
      if let s = ProcessInfo.processInfo.environment["GAUGEMAGE_UPDATE_IDLE"], let v = TimeInterval(s) { return v }
    #endif
    return 600
  }
  private let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.httpAdditionalHeaders = ["User-Agent": "GaugeMage"]
    return URLSession(configuration: config)
  }()

  static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
  static var build: Int { Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0 }
  /// Only an installed copy in a folder you can write to replaces itself.
  static var canInstall: Bool {
    LoginItem.installed
      && FileManager.default.isWritableFile(atPath: Bundle.main.bundleURL.deletingLastPathComponent().path)
  }

  nonisolated static func verify(_ data: Data, signature: String, key: String?) -> Bool {
    guard let key, let raw = Data(base64Encoded: key), let sig = Data(base64Encoded: signature),
      let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: raw)
    else { return false }
    return publicKey.isValidSignature(sig, for: data)
  }

  func start() {
    guard timer == nil, LoginItem.installed || Self.override != nil else { return }
    timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { _ in
      Task { @MainActor in Updater.shared.tick() }
    }
    timer?.tolerance = 60
    DispatchQueue.main.asyncAfter(deadline: .now() + 30) { self.tick() }
  }

  private func tick() {
    if ready != nil {
      let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
      let open = NSApp.windows.contains { $0.isVisible && !$0.className.contains("StatusBar") }
      if idle >= Self.idleNeeded && !open { install(relaunch: true) }
      return
    }
    let last = UserDefaults.standard.object(forKey: "updateChecked") as? Date ?? .distantPast
    if automatic, Date().timeIntervalSince(last) > 86_400 { Task { await check() } }
  }

  func check() async {
    guard !checking, ready == nil else { return }
    checking = true
    defer { checking = false }
    let now = Date()
    UserDefaults.standard.set(now, forKey: "updateChecked")
    do {
      let (data, response) = try await session.data(from: Self.feed)
      guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("gaugemage.app did not answer.") }
      let feed = try JSONDecoder().decode(Feed.self, from: data)
      guard feed.build > Self.build else {
        status = "GaugeMage \(Self.version) is the newest version. Checked \(shortStamp(now))."
        return
      }
      guard Self.canInstall else {
        status = "GaugeMage \(feed.version) is at gaugemage.app. GaugeMage updates itself once it is in your Applications folder."
        return
      }
      status = "Downloading GaugeMage \(feed.version)…"
      staged = try await stage(feed)
      ready = feed.version
      status = "GaugeMage \(feed.version) is ready. It installs when GaugeMage quits or your Mac is idle."
      tick()
    } catch {
      status = "The update check failed: " + error.localizedDescription
    }
  }

  /// Downloads the disk image, checks its signature, and copies the app out of it.
  private func stage(_ feed: Feed) async throws -> URL {
    guard feed.size < 200 << 20, feed.url.scheme == "https" || Self.override != nil else {
      throw Problem("update.json names an unexpected download.")
    }
    let (download, _) = try await session.download(from: feed.url)
    let image = try Data(contentsOf: download)
    try? FileManager.default.removeItem(at: download)
    guard Self.verify(image, signature: feed.signature, key: Bundle.main.object(forInfoDictionaryKey: "GaugeMageUpdateKey") as? String)
    else { throw Problem("the download does not carry the GaugeMage signature.") }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("GaugeMage-update-\(feed.build)")
    try? FileManager.default.removeItem(at: folder)
    let mount = folder.appendingPathComponent("mount"), app = folder.appendingPathComponent("GaugeMage.app")
    try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
    let dmg = folder.appendingPathComponent("GaugeMage.dmg")
    try image.write(to: dmg)
    try await Task.detached {
      try Self.run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, dmg.path])
      defer { _ = Tool.run("/usr/bin/hdiutil", ["detach", mount.path, "-force"], timeout: 30) }
      try Self.run("/usr/bin/ditto", [mount.appendingPathComponent("GaugeMage.app").path, app.path])
      try Self.run("/usr/bin/codesign", ["--verify", "--strict", app.path])
    }.value
    let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
    guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
      info?["CFBundleVersion"] as? String == String(feed.build)
    else { throw Problem("the download is not the GaugeMage version that update.json names.") }
    return app
  }

  nonisolated private static func run(_ path: String, _ arguments: [String]) throws {
    switch Tool.run(path, arguments, timeout: 60) {
    case .success(let out) where out.status == 0: return
    case .success: throw Problem(URL(fileURLWithPath: path).lastPathComponent + " failed.")
    case .failure(let failure): throw Problem(failure.reason + ".")
    }
  }

  /// Swaps the new app in place of this one. The running copy keeps working until it quits.
  func install(relaunch: Bool) {
    guard let staged else { return }
    self.staged = nil
    ready = nil
    let target = Bundle.main.bundleURL
    let incoming = target.deletingLastPathComponent().appendingPathComponent(".GaugeMage-update.app")
    do {
      try? FileManager.default.removeItem(at: incoming)
      try FileManager.default.copyItem(at: staged, to: incoming)
      _ = try FileManager.default.replaceItemAt(target, withItemAt: incoming)
    } catch {
      try? FileManager.default.removeItem(at: incoming)
      status = "The update could not be installed: " + error.localizedDescription
      return
    }
    try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())
    guard relaunch else { return }
    // Opens the new copy once this one has quit, so the new copy does not see a running GaugeMage and quit.
    let relaunch = Process()
    relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
    relaunch.arguments = [
      "-c", "while /bin/kill -0 \(getpid()) 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open -g \"$0\"", target.path,
    ]
    try? relaunch.run()
    NSApp.terminate(nil)
  }
}
