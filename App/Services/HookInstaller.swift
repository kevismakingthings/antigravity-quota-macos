import AntigravityQuotaCore
import Foundation

/// Installs the helper outside the app bundle so hooks keep working if the app is moved.
enum HookInstaller {
    static let name = "antigravity-quota-helper"
    static var installed: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/\(name)") }

    static var bundled: URL? {
        let candidates = [Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(name)"),
                          Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent(name)]
        return candidates.compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static func setHooks(_ on: Bool) throws {
        if on { try copyHelper(); try HookConfig.install(command: "\(quotedPath) hook") } else { try HookConfig.uninstall() }
    }

    static func setStatusline(_ on: Bool) throws {
        if on { try copyHelper(); try StatuslineConfig.install(command: "\(quotedPath) statusline") } else { try StatuslineConfig.uninstall() }
    }

    /// Keeps the installed helper in step with app updates.
    static func refreshHelper() {
        if HookConfig.isInstalled() || StatuslineConfig.isInstalled() { try? copyHelper() }
    }

    private static var quotedPath: String { "'\(installed.path.replacingOccurrences(of: "'", with: "'\\''"))'" }

    private static func copyHelper() throws {
        guard let bundled else { throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "The hook helper is missing from the app. Reinstall Antigravity Quota."]) }
        let fm = FileManager.default
        if fm.contentsEqual(atPath: bundled.path, andPath: installed.path) { return }
        try fm.createDirectory(at: installed.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temporary = installed.deletingLastPathComponent().appendingPathComponent(".\(name).\(UUID().uuidString)")
        try fm.copyItem(at: bundled, to: temporary)
        // rename() swaps the file atomically, so a hook running right now is unaffected.
        guard rename(temporary.path, installed.path) == 0 else {
            try? fm.removeItem(at: temporary)
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
