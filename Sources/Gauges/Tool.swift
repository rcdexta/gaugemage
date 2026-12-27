import Foundation

/// Runs a command-line tool to completion and returns its exit status and output.
/// A tool that cannot start or times out is a failure: show it as unavailable, never as an empty or safe reading.
/// It blocks until the tool exits, so call it off the main thread and outside the sampling loop.
enum Tool {
  struct Output: Equatable { let status: Int32, text: String }
  struct Failure: Error, Equatable { let reason: String }

  /// With `group`, a timeout also ends every process that the tool started.
  static func run(
    _ path: String, _ arguments: [String], environment: [String: String]? = nil, timeout: TimeInterval = 5,
    group: Bool = false
  ) -> Result<Output, Failure> {
    assert(!Thread.isMainThread, "Tool.run blocks. Call it off the main thread.")
    let process = Process(), pipe = Pipe()
    let name = URL(fileURLWithPath: path).lastPathComponent
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    if let environment { process.environment = environment }
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    if group {
      process.standardInput = FileHandle.nullDevice
      process.qualityOfService = .utility
    }
    do { try process.run() } catch { return .failure(Failure(reason: name + " could not start")) }
    var late = false
    let stop = DispatchWorkItem {
      guard process.isRunning else { return }
      late = true
      let id = process.processIdentifier
      if group, getpgid(id) == id { kill(-id, SIGKILL) } else { process.terminate() }
    }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: stop)
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    stop.cancel()
    if late || process.terminationReason == .uncaughtSignal { return .failure(Failure(reason: name + " timed out")) }
    return .success(Output(status: process.terminationStatus, text: String(decoding: data, as: UTF8.self)))
  }
}
