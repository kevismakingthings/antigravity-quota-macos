// Run by Antigravity hooks and the agy statusLine. It must never block or fail an agent,
// so every error is swallowed and it always exits 0.
import AntigravityQuotaCore
import Foundation

let mode = CommandLine.arguments.dropFirst().first ?? ""
if mode == "hook" || mode == "statusline" {
    let payload = JSONValue(parsing: FileHandle.standardInput.readDataToEndOfFile())
    let paths = DataPaths.standard()
    if let payload {
        if mode == "hook" {
            JobReporter.process(payload, store: JobStore(directory: paths.jobs), now: Date())
        } else {
            StatuslineBridge.process(payload, paths: paths, settings: CLISettings.read(), now: Date())
        }
    }
    if mode == "hook" { print("{}") }
} else {
    print("usage: antigravity-quota-helper hook|statusline  (reads JSON on stdin)")
}
exit(0)
