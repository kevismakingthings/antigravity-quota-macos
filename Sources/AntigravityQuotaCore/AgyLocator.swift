import Foundation

public enum AgyLocator {
    /// GUI apps get a minimal PATH, so check the known install locations too.
    public static func find(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                            environment: [String: String] = ProcessInfo.processInfo.environment,
                            systemPaths: [String] = ["/opt/homebrew/bin/agy", "/usr/local/bin/agy"]) -> URL? {
        var paths = [environment["AGY_BIN"] ?? ""]
        paths += (environment["PATH"] ?? "").split(separator: ":").map { "\($0)/agy" }
        paths += [".local/bin/agy", ".gemini/bin/agy"].map { home.appendingPathComponent($0).path } + systemPaths
        return paths.first { !$0.isEmpty && FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }
}
