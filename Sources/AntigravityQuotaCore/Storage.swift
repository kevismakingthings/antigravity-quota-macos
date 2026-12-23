import Foundation

public enum FileStore {
    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return e
    }

    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .iso8601
        return d
    }

    public static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        (try? Data(contentsOf: url)).flatMap { try? decoder().decode(type, from: $0) }
    }

    public static func write<T: Encodable>(_ value: T, to url: URL) throws { try write(encoder().encode(value), to: url) }

    /// Atomic, owner-only write.
    static func write(_ data: Data, to url: URL) throws {
        let url = url.resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// Where the app, the hook helper and the statusLine bridge exchange data.
///
/// This is deliberately not the App Group container: hooks run inside Antigravity, and macOS would
/// ask the user whether Antigravity may access another app's data. The app mirrors to the widget instead.
public struct DataPaths: Sendable {
    public let state: URL
    public let jobs: URL

    public init(root: URL) {
        state = root.appendingPathComponent("state.json")
        jobs = root.appendingPathComponent("jobs", isDirectory: true)
    }

    public static func standard(environment: [String: String] = ProcessInfo.processInfo.environment) -> DataPaths {
        if let override = environment["ANTIGRAVITY_QUOTA_STATE"], !override.isEmpty {
            return DataPaths(root: URL(fileURLWithPath: override).deletingLastPathComponent())
        }
        return DataPaths(root: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/AntigravityQuota", isDirectory: true))
    }
}

public struct JobStore: Sendable {
    public let directory: URL
    public init(directory: URL) { self.directory = directory }

    func url(for id: String) -> URL {
        let name = Rx.replace("[^a-z0-9._-]+", in: id, with: "_").trimmed("._")
        return directory.appendingPathComponent("\(name.isEmpty ? "unknown" : String(name.prefix(96))).json")
    }

    public func load(id: String) -> JobRecord? { FileStore.read(JobRecord.self, from: url(for: id)) }

    public func loadAll() -> [JobRecord] {
        files().compactMap { FileStore.read(JobRecord.self, from: $0) }.sorted { $0.id < $1.id }
    }

    /// Skips the write when nothing changed, so file watchers stay quiet.
    public func save(_ job: JobRecord) throws {
        if load(id: job.id) != job { try FileStore.write(job, to: url(for: job.id)) }
    }

    /// Drops finished jobs after two minutes and silent ones after ten.
    public func prune(now: Date) {
        for file in files() {
            guard let job = FileStore.read(JobRecord.self, from: file) else { continue }
            if now.timeIntervalSince(job.updatedAt) > (job.isActive ? JobTile.staleAfter : 120) { try? FileManager.default.removeItem(at: file) }
        }
    }

    private func files() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }
    }
}
