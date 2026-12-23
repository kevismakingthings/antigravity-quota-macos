import Foundation

public enum ISO {
    public static func date(_ raw: String?) -> Date? {
        guard var s = raw?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        s = s.replacingOccurrences(of: " ", with: "T")
        if Rx.match(#"(Z|[+-]\d{2}:?\d{2})$"#, s) == nil { s += "Z" }
        if Rx.match(#"T\d{2}:\d{2}(Z|[+-])"#, s) != nil {
            s = Rx.replace(#"(T\d{2}:\d{2})"#, in: s, with: "$1:00")
        }
        s = Rx.replace(#"\.\d+"#, in: s, with: "")
        return ISO8601DateFormatter().date(from: s)
    }
}

public enum Format {
    public static func countdown(_ seconds: Int?, seconds showSeconds: Bool = false) -> String {
        guard let seconds else { return "—" }
        let s = max(0, seconds)
        if s == 0 { return "Resetting…" }
        let (d, h, m) = (s / 86400, s % 86400 / 3600, s % 3600 / 60)
        if d > 0 { return h > 0 ? "\(d)d \(h)h" : "\(d)d" }
        if h > 0 { return "\(h)h \(pad(m))m" }
        return showSeconds ? "\(m)m \(pad(s % 60))s" : "\(max(1, m))m"
    }

    public static func resetDate(_ date: Date?, now: Date) -> String {
        guard let date else { return "" }
        let cal = Calendar.current
        let time = formatted(date, "h:mm a")
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date)).day ?? 0
        if days == 0 { return "Today, \(time)" }
        if days == 1 { return "Tomorrow, \(time)" }
        return "\(formatted(date, "EEE, MMM d")) · \(time)"
    }

    public static func age(of date: Date, now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(date)))
        if s < 45 { return "just now" }
        if s < 3600 { return "\(max(1, s / 60))m ago" }
        if s < 86400 { return "\(s / 3600)h ago" }
        return "\(s / 86400)d ago"
    }

    public static func elapsed(since date: Date, now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(date)))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        return "\(s / 3600)h \(pad(s % 3600 / 60))m"
    }

    static func number(_ v: Double) -> String {
        v == v.rounded() && abs(v) < 1e15 ? String(Int(v)) : String(v)
    }

    private static func pad(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    private static func formatted(_ date: Date, _ pattern: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = pattern
        return f.string(from: date)
    }
}

/// Small NSRegularExpression wrapper (works the same on macOS and Linux).
enum Rx {
    private static func regex(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: [.caseInsensitive]) }

    struct Match {
        let groups: [String?]
        let range: Range<String.Index>
        subscript(i: Int) -> String? { groups[i] }
    }

    static func matches(_ p: String, _ s: String) -> [Match] {
        regex(p).matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { m in
            guard let r = Range(m.range, in: s) else { return nil }
            return Match(groups: (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } }, range: r)
        }
    }

    static func match(_ p: String, _ s: String) -> Match? { matches(p, s).first }

    static func replace(_ p: String, in s: String, with t: String) -> String {
        regex(p).stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: t)
    }
}

extension String {
    func trimmed(_ chars: String) -> String { trimmingCharacters(in: CharacterSet(charactersIn: chars)) }
    func containsAny(_ needles: String...) -> Bool { needles.contains { self.contains($0) } }
    var withoutANSI: String { Rx.replace("\u{1B}\\[[0-9;]*m", in: self, with: "") }
}
