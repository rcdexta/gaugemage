import Foundation

// Only inspect the end of regular files. A slow volume cannot stall the core sampler.
enum JSONReading {
  static func lastObject(_ path: String) throws -> [String: Any] {
    let url = URL(fileURLWithPath: path)
    guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
      throw Failure("Select a regular JSON or JSON Lines file.")
    }
    let h = try FileHandle(forReadingFrom: url)
    defer { try? h.close() }
    let end = try h.seekToEnd()
    let limit: UInt64 = 128 * 1024
    try h.seek(toOffset: end > limit ? end - limit : 0)
    let data = try h.read(upToCount: Int(limit)) ?? Data()
    if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] { return obj }
    let lines = data.split(separator: 10)
    for line in (end > limit ? lines.dropFirst() : lines[...]).reversed() {
      if let obj = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] {
        return obj
      }
    }
    throw Failure("No JSON object in the last 128 KiB of the selected file.")
  }
  static func fields(_ object: [String: Any], prefix: String = "") -> [String: Double] {
    var result = [String: Double]()
    for (key, v) in object {
      let name = prefix.isEmpty ? key : prefix + "." + key
      if let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite {
        result[name] = n.doubleValue
      } else if let child = v as? [String: Any] {
        result.merge(fields(child, prefix: name)) { old, _ in old }
      }
    }
    return result
  }
}
/// Reads what the saved gauges take from outside: numbers in JSON files, and the spells that the user cast.
final class FileSampler {
  /// The last run of one spell.
  private struct Run {
    var value: Double?, problem: String?
    var next = Date.distantPast, fresh = Date.distantPast, busy = false
  }
  private let queue = DispatchQueue(label: "GaugeMage.files", qos: .utility), lock = NSLock()
  private let casting = DispatchQueue(label: "GaugeMage.spells", qos: .utility, attributes: .concurrent)
  private var values = [String: Double](), stamp = Date.distantPast, timer: DispatchSourceTimer?
  private var runs = [String: Run](), names = Set<String>()
  init() {
    let t = DispatchSource.makeTimerSource(queue: queue)
    t.schedule(deadline: .now(), repeating: 4)
    t.setEventHandler { [weak self] in self?.refresh() }
    t.resume()
    timer = t
  }
  func latest() -> [String: Double]? {
    lock.lock()
    defer { lock.unlock() }
    var all = Date().timeIntervalSince(stamp) < 10 ? values : [:]
    for (key, run) in runs where run.fresh > Date() { all[key] = run.value }
    return all.isEmpty ? nil : all
  }
  /// Why a spell has no number now, by source key.
  func problems() -> [String: String]? {
    lock.lock()
    defer { lock.unlock() }
    let found = runs.filter { $0.value.fresh <= Date() }.compactMapValues(\.problem)
    return found.isEmpty ? nil : found
  }
  /// The apps that a saved gauge watches, so the recorder keeps them even when they use little.
  func watched() -> Set<String> {
    lock.lock()
    defer { lock.unlock() }
    return names
  }
  private func refresh() {
    let recipes = ((try? FileManager.default.contentsOfDirectory(
      at: Paths.recipes, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }
      .compactMap { try? JSONDecoder().decode(Recipe.self, from: Data(contentsOf: $0)) }
    var result = [String: Double]()
    var objects = [String: [String: Double]]()
    for r in recipes where r.sensor == .fileValue {
      guard let path = r.file, let field = r.field else { continue }
      if objects[path] == nil {
        objects[path] = (try? JSONReading.fields(JSONReading.lastObject(path))) ?? [:]
      }
      result[r.sourceKey] = objects[path]?[field]
    }
    let approved = recipes.contains { $0.spell != nil } ? CastSpells.load() : []
    var due = [String: Spell]()
    for r in recipes {
      if let spell = r.spell, approved.contains(spell.id), (try? spell.validate()) != nil { due[r.sourceKey] = spell }
    }
    lock.lock()
    values = result
    stamp = Date()
    names = Set(recipes.filter { $0.sensor == .processPower }.flatMap(\.processes))
    runs = runs.filter { due[$0.key] != nil }
    due = due.filter { key, _ in
      let run = runs[key] ?? Run()
      // At most four spells run at the same time.
      guard !run.busy, run.next <= Date(), runs.values.filter(\.busy).count < 4 else { return false }
      runs[key, default: Run()].busy = true
      return true
    }
    lock.unlock()
    for (key, spell) in due {
      casting.async { [weak self] in
        let result = SpellBox.run(spell)
        guard let self else { return }
        self.lock.lock()
        defer { self.lock.unlock() }
        guard var run = self.runs[key] else { return }
        run.busy = false
        run.next = Date().addingTimeInterval(Double(spell.every))
        switch result {
        case .success(let value):
          // A number stays valid for three runs. After that the gauge shows a gap, not an old value.
          (run.value, run.problem, run.fresh) = (value, nil, Date().addingTimeInterval(Double(spell.every) * 3 + 20))
        case .failure(let failure): run.problem = failure.localizedDescription
        }
        self.runs[key] = run
      }
    }
  }
}
