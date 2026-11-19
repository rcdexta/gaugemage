import AppKit

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--sampler",
  let pid = Int32(CommandLine.arguments[2])
{
  do { try runSampler(parent: pid) } catch {
    fputs(error.localizedDescription + "\n", stderr)
    exit(1)
  }
} else {
  let app = NSApplication.shared
  let delegate = AppDelegate()
  app.delegate = delegate
  withExtendedLifetime(delegate) { app.run() }
}
