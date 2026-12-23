import AntigravityQuotaCore
import Foundation

struct CommandResult: Sendable {
    var output: String
    var errorOutput: String
    var exitCode: Int32
    var timedOut: Bool
}

/// Runs local `agy` commands. None of the ones used here consume model quota.
enum AgyClient {
    static func run(_ binary: URL, _ arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        try await Task.detached {
            let process = Process(), out = Pipe(), err = Pipe()
            process.executableURL = binary
            process.arguments = arguments
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = out
            process.standardError = err
            // agy treats the working directory as a workspace, so keep it out of the user's folders.
            process.currentDirectoryURL = FileManager.default.temporaryDirectory
            let timedOut = Flag()
            try process.run()
            let timer = DispatchSource.makeTimerSource(queue: .global())
            timer.schedule(deadline: .now() + timeout)
            timer.setEventHandler { timedOut.set(); process.terminate() }
            timer.resume()
            async let errorData = Task.detached { err.fileHandleForReading.readDataToEndOfFile() }.value
            let data = out.fileHandleForReading.readDataToEndOfFile()
            let errors = await errorData
            process.waitUntilExit()
            timer.cancel()
            return CommandResult(output: String(decoding: data, as: UTF8.self), errorOutput: String(decoding: errors, as: UTF8.self),
                                 exitCode: process.terminationStatus, timedOut: timedOut.isSet)
        }.value
    }

    static func locate() async -> URL? {
        if let url = AgyLocator.find() { return url }
        guard let r = try? await run(URL(fileURLWithPath: "/bin/zsh"), ["-lc", "command -v agy"], timeout: 5) else { return nil }
        let path = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return FileManager.default.isExecutableFile(atPath: path) ? URL(fileURLWithPath: path) : nil
    }

    static func fetchState(_ agy: URL, previous: StateSnapshot?) async -> StateSnapshot {
        let settings = CLISettings.read()
        func snapshot(_ raw: JSONValue?, text: String? = nil, error: String? = nil) -> StateSnapshot {
            AgyUsageParser.normalize(raw: raw, source: "agy_usage", settings: settings, previous: previous, rawText: text, error: error, now: Date())
        }
        do {
            let r = try await run(agy, ["usage", "--json"], timeout: 20)
            if r.timedOut { return snapshot(nil, error: "`agy usage` timed out.") }
            let start = r.output.firstIndex(of: "{").map { String(r.output[$0...]) } ?? r.output
            guard r.exitCode == 0, !r.output.isEmpty else {
                let message = [r.errorOutput, r.output].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
                return snapshot(JSONValue(parsing: start), error: String((message ?? "`agy usage` exited with status \(r.exitCode).").prefix(240)))
            }
            var state = snapshot(JSONValue(parsing: start), text: r.output)
            if state.status == .ok, !state.plan.isWorkspace, !state.account.byokActive,
               let credits = try? await run(agy, ["-p", "/credits", "--output-format", "json"], timeout: 10), credits.exitCode == 0,
               let balance = AgyUsageParser.parseCredits(credits.output) {
                state.credits.balance = balance
            }
            return state
        } catch {
            return snapshot(nil, error: "Couldn't run agy: \(error.localizedDescription)")
        }
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isSet: Bool { lock.withLock { value } }
        func set() { lock.withLock { value = true } }
    }
}
