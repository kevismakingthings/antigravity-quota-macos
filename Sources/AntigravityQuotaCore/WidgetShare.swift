import Foundation

/// What the sandboxed widget can see. The app writes it; the widget only reads it and asks for refreshes.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public var state: StateSnapshot?
    public var jobs: [JobRecord]
    public var warnAt: Int
    public init(state: StateSnapshot?, jobs: [JobRecord], warnAt: Int) { self.state = state; self.jobs = jobs; self.warnAt = warnAt }
}

public enum WidgetShare {
    public static let appGroup = "group.io.github.kevismakingthings.antigravity-quota"
    public static let kind = "AntigravityQuotaWidget"

    #if os(macOS)
    public static var container: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) }
    #else
    public static var container: URL? { nil }
    #endif
    public static func snapshotURL(in container: URL) -> URL { container.appendingPathComponent("widget.json") }
    public static func refreshRequestURL(in container: URL) -> URL { container.appendingPathComponent("refresh-request") }

    public static func requestRefresh() {
        if let container { try? Data().write(to: refreshRequestURL(in: container)) }
    }
}
