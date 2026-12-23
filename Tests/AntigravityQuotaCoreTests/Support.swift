import Foundation
@testable import AntigravityQuotaCore

let ref = ISO.date("2026-12-16T09:30:00Z")!

func json(_ text: String) -> JSONValue { JSONValue(parsing: text)! }

func withTempDir<T>(_ body: (URL) throws -> T) throws -> T {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("agq-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    return try body(dir)
}

func write(_ text: String, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
}

func normalize(_ raw: JSONValue?, source: String = "agy_usage", overages: Bool? = nil, byok: Bool = false,
               previous: StateSnapshot? = nil, text: String? = nil, error: String? = nil) -> StateSnapshot {
    AgyUsageParser.normalize(raw: raw, source: source,
                             settings: CLISettings(overagesEnabled: overages, byokActive: byok),
                             previous: previous, rawText: text, error: error, now: ref)
}
