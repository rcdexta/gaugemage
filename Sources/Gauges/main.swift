import AppKit

#if !arch(arm64)
  #error("GaugeMage requires an Apple Silicon Mac (arm64).")
#endif

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--hook" {
  // An agent that started before the update can still call the old hook.
  exit(0)
} else if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--sampler",
  let pid = Int32(CommandLine.arguments[2])
{
  do { try runSampler(parent: pid) } catch {
    fputs(error.localizedDescription + "\n", stderr)
    exit(1)
  }
} else {
  Typeface.register()
  let app = NSApplication.shared
  let delegate = AppDelegate()
  app.delegate = delegate
  withExtendedLifetime(delegate) { app.run() }
}
