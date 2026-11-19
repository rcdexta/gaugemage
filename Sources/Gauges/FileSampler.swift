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
final class FileSampler {
  private let queue = DispatchQueue(label: "GaugeMage.files", qos: .utility), lock = NSLock()
  private var values = [String: Double](), stamp = Date.distantPast, timer: DispatchSourceTimer?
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
    return Date().timeIntervalSince(stamp) < 10 && !values.isEmpty ? values : nil
  }
  private func refresh() {
    var result = [String: Double]()
    var objects = [String: [String: Double]]()
    for url
      in (try? FileManager.default.contentsOfDirectory(
        at: Paths.recipes, includingPropertiesForKeys: nil)) ?? [] where url.pathExtension == "json"
    {
      guard let data = try? Data(contentsOf: url),
        let r = try? JSONDecoder().decode(Recipe.self, from: data), r.sensor == .fileValue,
        let path = r.file, let field = r.field
      else { continue }
      if objects[path] == nil {
        objects[path] = (try? JSONReading.fields(JSONReading.lastObject(path))) ?? [:]
      }
      result[r.sourceKey] = objects[path]?[field]
    }
    lock.lock()
    values = result
    stamp = Date()
    lock.unlock()
  }
}
