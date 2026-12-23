import Foundation

public enum ConfigError: LocalizedError, Equatable {
    case unreadable(String)
    case statuslineInUse

    public var errorDescription: String? {
        switch self {
        case .unreadable(let path): "\(path) isn't valid JSON, so it was left unchanged. Fix the file and try again."
        case .statuslineInUse: "Another statusLine command is already set up, so it was left unchanged."
        }
    }
}

/// Edits one key of a user's JSON config, keeping everything else and a one-time backup.
enum ConfigFile {
    static func edit(_ url: URL, _ change: (inout [String: Any]) throws -> Void) throws {
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: url), !data.isEmpty {
            guard let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ConfigError.unreadable(url.path) }
            root = existing
            let backup = url.appendingPathExtension("antigravity-quota.bak")
            if !FileManager.default.fileExists(atPath: backup.path) { try FileStore.write(data, to: backup) }
        } else if FileManager.default.fileExists(atPath: url.path), (try? Data(contentsOf: url)) == nil {
            throw ConfigError.unreadable(url.path)
        }
        try change(&root)
        var data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(0x0A)
        try FileStore.write(data, to: url)
    }

    static func read(_ url: URL) -> JSONValue? { (try? Data(contentsOf: url)).flatMap { JSONValue(parsing: $0) } }
    static func home(_ path: String) -> URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(path) }
}

public struct CLISettings: Sendable {
    public var overagesEnabled: Bool?
    public var byokActive: Bool
    public init(overagesEnabled: Bool? = nil, byokActive: Bool = false) { self.overagesEnabled = overagesEnabled; self.byokActive = byokActive }

    public static var defaultURL: URL { ConfigFile.home(".gemini/antigravity-cli/settings.json") }

    public static func read(from url: URL = defaultURL, environment: [String: String] = ProcessInfo.processInfo.environment) -> CLISettings {
        let raw = ConfigFile.read(url) ?? .null
        return CLISettings(overagesEnabled: raw.first("useG1Credits", "useAiCredits")?.bool,
                           byokActive: raw["modelProvider"]?.string == "gemini" || raw["geminiApiKey"]?.text != nil
                               || !(environment["GEMINI_API_KEY"] ?? "").isEmpty)
    }

    public static func setOverages(_ enabled: Bool, at url: URL = defaultURL) throws {
        try ConfigFile.edit(url) { $0["useG1Credits"] = enabled }
    }
}

public enum HookConfig {
    static let key = "antigravity-quota-monitor"
    public static var defaultURL: URL { ConfigFile.home(".gemini/config/hooks.json") }

    public static func isInstalled(at url: URL = defaultURL) -> Bool { ConfigFile.read(url)?[key] != nil }

    public static func install(command: String, at url: URL = defaultURL) throws {
        let handler: [String: Any] = ["type": "command", "command": command, "timeout": 5]
        let matched: [[String: Any]] = [["matcher": "*", "hooks": [handler]]]
        try ConfigFile.edit(url) {
            $0[key] = ["enabled": true, "SessionStart": [handler], "PreInvocation": [handler], "PreToolUse": matched,
                       "PostToolUse": matched, "PostInvocation": [handler], "Stop": [handler]]
        }
    }

    public static func uninstall(at url: URL = defaultURL) throws { try ConfigFile.edit(url) { $0[key] = nil } }
}

public enum StatuslineConfig {
    static let marker = "antigravity-quota-helper"

    public static func isInstalled(at url: URL = CLISettings.defaultURL) -> Bool {
        ConfigFile.read(url)?["statusLine"]?["command"]?.string?.contains(marker) == true
    }

    public static func install(command: String, at url: URL = CLISettings.defaultURL) throws {
        try ConfigFile.edit(url) {
            if let current = ($0["statusLine"] as? [String: Any])?["command"] as? String, !current.isEmpty, !current.contains(marker) {
                throw ConfigError.statuslineInUse
            }
            $0["statusLine"] = ["type": "command", "command": command, "enabled": true, "stack_with_default": true]
        }
    }

    public static func uninstall(at url: URL = CLISettings.defaultURL) throws {
        guard isInstalled(at: url) else { return }
        try ConfigFile.edit(url) { $0["statusLine"] = nil }
    }
}
