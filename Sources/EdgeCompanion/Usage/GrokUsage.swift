import EdgeCore
import Foundation

/// Grok plan usage through the Grok Build CLI's own `grok usage --json`. The CLI makes the signed-in
/// request itself, so this app never reads `~/.grok/auth.json` or any other credential. Until xAI
/// turns plan usage on for the installed build the command exits 1 with "can't show your plan's
/// usage here yet"; the widget shows that as "not available yet" and keeps asking, so it starts
/// working on its own. The JSON is read by `GrokUsageParser` (EdgeCore), which doesn't depend on
/// exact field names.
enum GrokUsage {
  enum Fetch {
    case notInstalled
    case outcome(GrokUsageOutcome)
    case failed
  }

  /// Apps don't inherit the shell's PATH, so look where the installer puts the binary.
  static func findBinary() -> String? {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let candidates = [
      "\(home)/.grok/bin/grok", "\(home)/.local/bin/grok", "/opt/homebrew/bin/grok", "/usr/local/bin/grok",
    ]
    return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  static func fetch() -> Fetch {
    guard let binary = findBinary() else { return .notInstalled }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: binary)
    process.arguments = ["usage", "--json"]
    process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
    var env = ProcessInfo.processInfo.environment
    env["NO_COLOR"] = "1"
    process.environment = env
    let out = Pipe(), err = Pipe()
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = out
    process.standardError = err

    let done = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in done.signal() }
    do { try process.run() } catch { return .failed }
    if done.wait(timeout: .now() + 20) == .timedOut {
      process.terminate()
      return .failed
    }
    let stdout = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    let stderr = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    return .outcome(GrokUsageParser.interpret(exitCode: process.terminationStatus, stdout: stdout, stderr: stderr))
  }
}
