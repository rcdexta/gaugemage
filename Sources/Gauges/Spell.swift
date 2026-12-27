import CryptoKit
import Foundation

/// A short script that an agent wrote for one gauge. It prints one number.
/// The user reads it before its first run, and it always runs in a sandbox.
struct Spell: Codable, Equatable {
  var script: String
  /// Seconds between two runs.
  var every = 60
  /// The files and folders in the home folder that it can read. The rest of the home folder is closed to it.
  var reads = [String]()
  /// True when it can use the internet and local services, such as Docker.
  var network = false
  /// One plain sentence about what it measures.
  var note = ""

  /// Names exactly what the user approved. A change to the script or to what it can reach needs a new approval.
  var id: String {
    let text = ([script, network ? "network" : ""] + reads.sorted()).joined(separator: "\u{1f}")
    return SHA256.hash(data: Data(text.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
  }

  func validate() throws {
    guard !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, script.utf8.count <= 6000
    else { throw Failure("The spell needs a script of at most 6,000 characters.") }
    guard (5...86_400).contains(every) else { throw Failure("A spell runs every 5 seconds to once a day.") }
    guard reads.count <= 8, reads.allSatisfy({ $0.hasPrefix("~/") || $0.hasPrefix("/") })
    else { throw Failure("List at most 8 files or folders, each with its full path.") }
    let home = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path
    // A * stands for the rest of a name, such as ~/.claude*/projects. It needs a start that says what it means.
    for part in reads.flatMap({ $0.split(separator: "/") }) where part.contains("*") {
      guard part.prefix(while: { $0 != "*" }).count >= 4 else { throw Failure("“\(part)” can match too many folders.") }
    }
    for path in SpellBox.paths(reads) where (home + "/").hasPrefix(path == "/" ? path : path + "/") {
      throw Failure("The spell asks for your whole home folder. Wish for something narrower.")
    }
  }
}
extension Spell {
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    script = try c.decode(String.self, forKey: .script)
    every = try c.decodeIfPresent(Int.self, forKey: .every) ?? 60
    reads = try c.decodeIfPresent([String].self, forKey: .reads) ?? []
    network = try c.decodeIfPresent(Bool.self, forKey: .network) ?? false
    note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
  }
}

/// The spells that the user cast. The recorder runs no other script, so a gauge file from
/// somewhere else does nothing until the user reads it and casts it.
enum CastSpells {
  private static let file = Paths.root.appendingPathComponent("CastSpells.json")
  static func load() -> Set<String> {
    (try? JSONDecoder().decode(Set<String>.self, from: Data(contentsOf: file))) ?? []
  }
  static func add(_ spell: Spell) throws { try save(load().union([spell.id])) }
  static func remove(_ spell: Spell) { try? save(load().subtracting([spell.id])) }
  private static func save(_ ids: Set<String>) throws {
    try JSONEncoder().encode(ids.sorted()).write(to: file, options: .atomic)
  }
}

/// Runs a spell in a macOS sandbox. It cannot change files, control apps or read keys, and it
/// reaches the network and the home folder only as far as the user approved.
enum SpellBox {
  /// Always closed, even inside a folder that the user approved.
  static let secrets = [
    ".ssh", ".gnupg", ".aws", ".azure", ".kube", ".netrc", ".npmrc", ".pypirc", ".config/gh", ".config/gcloud",
    ".codex/auth.json", ".claude/.credentials.json", "Library/Keychains", "Library/Cookies",
    "Library/Safari", "Library/Messages", "Library/Application Support/Google/Chrome",
    "Library/Application Support/Firefox",
  ]

  static func paths(_ reads: [String]) -> [String] {
    reads.flatMap { read -> [String] in
      let path = (read as NSString).expandingTildeInPath
      guard path.contains("*") else { return [path] }
      var found = glob_t()
      defer { globfree(&found) }
      guard glob(path, 0, nil, &found) == 0 else { return [] }
      return (0..<Int(found.gl_pathc)).compactMap { found.gl_pathv[$0].map { String(cString: $0) } }
    }.map { URL(fileURLWithPath: $0).standardized.resolvingSymlinksInPath().path }
  }

  /// `count` is the number of folders that the spell can read, after each * became real names.
  static func profile(_ spell: Spell, _ count: Int) -> String {
    let reads = (0..<count).map { "(subpath (param \"READ\($0)\"))" }.joined(separator: " ")
    let closed = secrets.map { "(subpath (string-append (param \"HOME\") \"/\($0)\"))" }.joined(separator: " ")
    return """
      (version 1)
      (deny default)
      (allow process-exec) (allow process-fork) (allow process-info*) (allow signal (target same-sandbox))
      (allow sysctl-read) (allow system-info) (allow iokit-get-properties) (allow file-ioctl)
      (allow file-read*)
      (deny file-read-data (subpath (param "HOME")) (subpath "/Volumes"))
      (allow file-read-data (literal (param "HOME")) (literal (string-append (param "HOME") "/.gitconfig"))
        (subpath (string-append (param "HOME") "/.config/git"))
        (literal (string-append (param "HOME") "/.CFUserTextEncoding")) \(reads))
      (deny file-read-data \(closed) (regex #"/\\.env[^/]*$") (regex #"/\\.credentials\\.json$"))
      (allow file-read-data file-write* (subpath (param "TEMP")))
      (allow file-write* (literal "/dev/null") (literal "/dev/tty") (literal "/dev/dtracehelper")
        (literal "/dev/stdout") (subpath "/dev/fd"))
      (allow mach-lookup \(services([
        "system.opendirectoryd.libinfo", "system.opendirectoryd.membership", "system.logger", "logd", "bsd.dirhelper",
        "PowerManagement.control", "SystemConfiguration.configd", "diskarbitrationd", "sysmond", "airportd",
      ])))
      \(spell.network
        // A spell that can send data cannot also run ps, which can read what other programs were started with.
        ? "(allow network*) (allow system-socket) (allow mach-lookup \(services(["dnssd.service", "networkd", "trustd", "trustd.agent", "TrustEvaluationAgent", "SystemConfiguration.DNSConfiguration", "ocspd"])))"
        : "(allow process-exec (literal \"/bin/ps\") (with no-sandbox))")
      """
  }
  private static func services(_ names: [String]) -> String {
    names.map { "(global-name \"com.apple.\($0)\")" }.joined(separator: " ")
  }

  /// Runs the spell once and returns its number. It blocks, so call it off the main thread.
  static func run(_ spell: Spell, timeout: TimeInterval = 12) -> Result<Double, Failure> {
    let fm = FileManager.default
    let home = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path
    let folder = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("GaugeMage-" + UUID().uuidString)
    defer { try? fm.removeItem(at: folder) }
    do {
      try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
      try Data((spell.script + "\n").utf8).write(to: folder.appendingPathComponent("spell"))
    } catch { return .failure(Failure(error.localizedDescription)) }
    // The path that the sandbox sees starts with /private, which Foundation leaves out.
    let temp = realpath(folder.path, nil).map { p in defer { free(p) }; return String(cString: p) } ?? folder.path
    var arguments = ["-D", "HOME=" + home, "-D", "TEMP=" + temp]
    let folders = paths(spell.reads)
    for (i, path) in folders.enumerated() {
      let real = realpath(path, nil).map { p in defer { free(p) }; return String(cString: p) } ?? path
      arguments += ["-D", "READ\(i)=" + real]
    }
    // Only the last lines matter, so a script that prints without end cannot fill the memory.
    arguments += [
      "-p", profile(spell, folders.count), "/bin/zsh", "-f", "-c",
      "cd \"$TMPDIR\" && { . ./spell } 2>errors | /usr/bin/tail -c 4096",
    ]
    let result = Tool.run(
      "/usr/bin/sandbox-exec", arguments,
      environment: [
        "HOME": home, "USER": NSUserName(), "TMPDIR": temp, "TMPPREFIX": temp + "/zsh", "LANG": "en_US.UTF-8", "TERM": "dumb",
        "PATH": Wishes.providerFolders.prefix(3).reversed().joined(separator: ":") + ":/usr/bin:/bin:/usr/sbin:/sbin",
      ], timeout: timeout, group: true)
    let errors = (try? String(contentsOf: folder.appendingPathComponent("errors"), encoding: .utf8)) ?? ""
    switch result {
    case .failure(let failure):
      return .failure(Failure(
        failure.reason.hasSuffix("timed out") ? "It took longer than \(Int(timeout)) seconds." : failure.reason))
    case .success(let output): return read(output.text, errors: errors)
    }
  }

  /// The number on the last line. A zero beside an error is a failed read, not a measured zero.
  static func read(_ text: String, errors: String) -> Result<Double, Failure> {
    let problem = errors.split(whereSeparator: \.isNewline).last.map { String($0.prefix(200)) }
    let line = text.split(whereSeparator: \.isNewline).last { !$0.allSatisfy(\.isWhitespace) }.map(String.init) ?? ""
    let plain = line.replacingOccurrences(of: ",", with: "")
    let numbers = plain.matches(of: #/[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?/#).compactMap { Double($0.output) }
    guard numbers.count == 1, let value = numbers.first, value.isFinite else {
      return .failure(Failure(
        problem ?? (line.isEmpty ? "It printed nothing." : "It printed “" + String(line.prefix(80)) + "”, not one number.")))
    }
    if value == 0, let problem { return .failure(Failure(problem)) }
    return .success(value)
  }
}

/// A plain number with its unit: "65,504 stars", "$49,866", "4.2 ms", "61.5°F".
func amount(_ value: Double?, _ unit: String) -> String {
  guard let value else { return "—" }
  let size = abs(value)
  let compact = size >= 1e8
  let shown = compact ? value / (size >= 1e9 ? 1e9 : 1e6) : value
  let places = compact ? 1 : size >= 1000 || value == value.rounded() ? 0 : size >= 100 ? 1 : 2
  var digits = String(format: "%.\(places)f", abs(shown))
  for i in stride(from: digits.prefix { $0 != "." }.count - 3, to: 0, by: -3) {
    digits.insert(",", at: digits.index(digits.startIndex, offsetBy: i))
  }
  if compact { digits += size >= 1e9 ? "B" : "M" }
  let sign = value < 0 && digits.contains(where: { ("1"..."9").contains($0) }) ? "-" : ""
  if ["$", "€", "£", "¥"].contains(unit) { return sign + unit + digits }
  return sign + digits + (unit.isEmpty || unit.hasPrefix("%") || unit.hasPrefix("°") ? "" : " ") + unit
}
