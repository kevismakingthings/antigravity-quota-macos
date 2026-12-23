import Foundation

/// Parses `agy usage --json`, `agy -p /credits` and statusLine payloads.
public enum AgyUsageParser {
    // MARK: Envelope

    static func unwrap(_ raw: JSONValue) -> (json: JSONValue, text: String?, error: String?) {
        guard case .object = raw else { return (raw, nil, nil) }
        if ["ERROR", "FAILED", "FAILURE"].contains(raw["status"]?.string?.uppercased() ?? "") {
            let message = raw["error"]?.text ?? raw["error"]?["message"]?.text ?? raw["response"]?.text ?? "CLI command failed"
            return (raw, nil, String(message.prefix(240)))
        }
        for key in ["response", "result", "output", "text", "message", "content"] {
            guard let s = raw[key]?.text else { continue }
            if let f = s.first, "{[".contains(f), let inner = JSONValue(parsing: s) { return (inner, s, nil) }
            return (raw, s, nil)
        }
        return (raw, nil, nil)
    }

    // MARK: Structured buckets

    static func buckets(from raw: JSONValue, now: Date) -> [QuotaBucket] {
        // agy 1.6+: command.data.groups[].buckets[]
        if let groups = raw["command"]?["data"]?["groups"]?.array {
            return groups.flatMap { group -> [QuotaBucket] in
                let name = group["name"]?.text ?? "Model Quota"
                let models = modelList(group["description"]?.text)
                return (group["buckets"]?.array ?? []).enumerated().map { i, entry in
                    bucket(id: entry["id"]?.text ?? "\(name)-\(i)", entry, label: name, models: models, now: now)
                }
            }
        }
        if let list = raw.array {
            return list.enumerated().compactMap { i, e in
                guard e.object != nil else { return nil }
                return bucket(id: e.first("id", "bucket_id", "bucketId", "model_group", "modelGroup")?.text ?? "bucket_\(i)", e, now: now)
            }
        }
        for key in ["quotas", "quota", "buckets", "limits", "model_quotas", "modelQuotas"] {
            guard let sub = raw[key] else { continue }
            if sub.array != nil { return buckets(from: sub, now: now) }
            if let nested = sub["buckets"], nested.array != nil { return buckets(from: nested, now: now) }
            if let map = sub.object, map.values.contains(where: { $0.object != nil }) {
                return map.sorted { $0.key < $1.key }.compactMap { $1.object == nil ? nil : bucket(id: $0, $1, now: now) }
            }
        }
        return []
    }

    /// "Models within this group: Gemini Neon, Gemini Carbon" -> "Neon · Carbon"
    private static func modelList(_ description: String?) -> String {
        guard let description, let colon = description.firstIndex(of: ":") else { return "" }
        return description[description.index(after: colon)...].split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "Gemini ", with: "") }
            .joined(separator: " · ")
    }

    static func bucket(id: String, _ e: JSONValue, label fixedLabel: String? = nil, models fixedModels: String? = nil, now: Date) -> QuotaBucket {
        var fraction = e.first("remaining_fraction", "remainingFraction")?.number
        if let f = fraction, f > 1 { fraction = f / 100 }
        fraction = fraction ?? e.first("remaining_percent", "remainingPercent")?.number.map { $0 / 100 }
            ?? e["used_fraction"]?.number.map { 1 - $0 }
        let percent = fraction.map { Int((min(1, max(0, $0)) * 100).rounded()) }

        let amountValue = e.first("remaining_amount", "remainingAmount")
        let amount = amountValue?.text ?? amountValue?.number.map(Format.number)

        var reset = ISO.date(e.first("reset_time", "resetTime", "resets_at", "resetsAt")?.string)
        var seconds = e.first("reset_in_seconds", "resetInSeconds")?.number.flatMap { $0 >= 0 && $0 < 1e9 ? Int($0) : nil }
        if let reset, seconds == nil { seconds = max(0, Int(reset.timeIntervalSince(now))) }
        if reset == nil, let seconds { reset = now.addingTimeInterval(Double(seconds)) }

        let label = fixedLabel ?? e.first("label", "name", "model_group", "modelGroup")?.text ?? humanize(id)
        let models = fixedModels ?? e["models"]?.array?.compactMap(\.text).joined(separator: " · ") ?? e["models"]?.text ?? ""
        let windowHint = e.first("window", "limit_type", "limitType")?.text ?? label
        return QuotaBucket(id: id, label: label, models: models, category: category(id, "\(label) \(models)"),
                           window: window(id, windowHint, seconds), percent: percent, amount: amount,
                           resetTime: reset, resetInSeconds: seconds)
    }

    static func window(_ id: String, _ label: String, _ seconds: Int?) -> QuotaWindow {
        let s = "\(id) \(label)".lowercased()
        if s.containsAny("5h", "5-hour", "5 hour", "five_hour", "five-hour", "five hour", "short", "rolling") { return .fiveHour }
        if s.containsAny("week", "7d") { return .weekly }
        if s.containsAny("team", "workspace", "shared", "payg") { return .shared }
        return seconds.map { $0 <= 6 * 3600 ? .fiveHour : .weekly } ?? .other
    }

    static func category(_ id: String, _ label: String) -> QuotaCategory {
        let s = "\(id) \(label)".lowercased()
        if s.containsAny("claude", "anthropic", "gpt", "openai", "partner", "third") { return .partner }
        if s.containsAny("gemini", "neon", "carbon", "hydrogen", "flash", "pro", "orchestrator") { return .gemini }
        return .other
    }

    private static func humanize(_ id: String) -> String {
        let words = id.split(whereSeparator: { "_- ".contains($0) }).map { w -> String in
            let low = w.lowercased()
            if ["gpt", "ai", "api", "payg"].contains(low) { return low.uppercased() }
            return low == "5h" ? "5-Hour" : low.capitalized
        }
        return words.isEmpty ? "Model Quota" : words.joined(separator: " ")
    }

    static func planKind(_ tier: String?, _ accountType: String?) -> String {
        let s = "\(tier ?? "") \(accountType ?? "")".lowercased()
        if s.contains("enterprise") { return "enterprise" }
        if s.containsAny("payg", "pay-as-you-go", "pay as you go") { return s.contains("workspace") ? "workspace_payg" : "gcp_payg" }
        if s.containsAny("team", "workspace", "business") { return "workspace_team" }
        if s.contains("ultra") { return "personal_ultra" }
        if s.contains("pro") { return "personal_pro" }
        if s.contains("plus") { return "personal_plus" }
        if s.containsAny("free", "starter") { return "personal_free" }
        return "personal_pro"
    }

    // MARK: Text tables

    struct UsageText {
        var buckets: [QuotaBucket] = []
        var planName: String?
        var email: String?
        var creditBalance: Double?
    }

    private static let number = #"\d+(?:,\d{3})*(?:\.\d+)?"#
    private static func value(_ s: String?) -> Double? { s.flatMap { Double($0.replacingOccurrences(of: ",", with: "")) } }

    static func parseText(_ text: String, now: Date) -> UsageText {
        var out = UsageText()
        var heading = ""
        for (index, raw) in text.components(separatedBy: .newlines).enumerated() {
            let line = Rx.replace("[*_`]+", in: raw.withoutANSI, with: "").trimmingCharacters(in: .whitespaces)
            let low = line.lowercased()
            if line.isEmpty || "{[".contains(line.first!) || Rx.match(#"^[\s|\-=─━┌┐└┘├┤┬┴┼:+]+$"#, line) != nil { continue }
            let hasDigit = low.contains(where: \.isNumber)
            if low.containsAny("model", "group"), low.containsAny("remaining", "limit"), !hasDigit { continue }

            if let m = Rx.match(#"^(?:plan|tier|subscription)\s*[:\-]\s*(.+)$"#, line), !line.contains("%") {
                out.planName = m[1]?.trimmingCharacters(in: .whitespaces); continue
            }
            if let m = Rx.match(#"[\w.+-]+@[\w.-]+\.[a-z]{2,}"#, line), low.containsAny("account", "email", "signed in") || m[0] == line {
                out.email = m[0]; continue
            }
            if low.contains("credit"), !line.contains("%"), !low.containsAny("claude", "gemini", "gpt") {
                if let n = value(Rx.match(number, line)?[0]) { out.creditBalance = n }
                continue
            }

            // Percentage, "42 / 100", or "120 credits".
            var fraction: Double?, amount: String?
            let match: Rx.Match
            if let m = Rx.match(#"(\d{1,3}(?:\.\d+)?)\s*%"#, line) {
                match = m; fraction = value(m[1]).map { $0 / 100 }
            } else if let m = Rx.match(#"\b(\d+(?:,\d{3})*)\s*/\s*(\d+(?:,\d{3})*)\b"#, line), let n = value(m[1]), let d = value(m[2]) {
                match = m; fraction = n / max(1, d); amount = "\(Format.number(n))/\(Format.number(max(1, d)))"
            } else if let m = Rx.match(#"\b(\#(number))\s*(credits?|requests?|msgs?|messages?|prompts?|left|remaining)\b"#, line) {
                match = m; amount = "\(m[1]!) \(m[2]!.lowercased())"
            } else {
                if low.containsAny("gemini", "claude", "anthropic", "gpt", "openai", "partner", "third-party", "third party", "neon", "carbon", "hydrogen") {
                    heading = line.trimmed("# :-•·")
                }
                continue
            }

            let labelPart = line[..<match.range.lowerBound].replacingOccurrences(of: "|", with: " ")
            let resetPart = line[match.range.upperBound...].replacingOccurrences(of: "|", with: " ")
            let (label, hint) = splitWindow(labelPart, fallback: heading)
            let windowHint = hint ?? splitWindow(resetPart, fallback: "").window
            let reset = resetTime(resetPart, now: now)
            let seconds = reset.map { max(0, Int($0.timeIntervalSince(now))) }
            let suffix = windowHint ?? (seconds.map { $0 <= 6 * 3600 } == true ? "five_hour" : "weekly")
            var id = Rx.replace("[^a-z0-9]+", in: "\(label)_\(suffix)".lowercased(), with: "_").trimmed("_")
            if out.buckets.contains(where: { $0.id == id }) { id += "_\(index)" }
            out.buckets.append(QuotaBucket(id: id, label: label, category: category(id, label),
                                           window: window(id, windowHint ?? label, seconds),
                                           percent: fraction.map { Int((min(1, max(0, $0)) * 100).rounded()) },
                                           amount: amount, resetTime: reset, resetInSeconds: seconds))
        }
        return out
    }

    /// Separates "Gemini 4 (5-hour)" into ("Gemini 4", "5-hour").
    private static func splitWindow(_ raw: String, fallback: String) -> (label: String, window: String?) {
        let junk = " |-–—:•·,/\t"
        let text = raw.trimmed(junk)
        var clean = text, window: String?
        for (pattern, name) in [(#"5[\s-]?hours?|five[\s-]?hours?|5h"#, "5-hour"), (#"weekly|7[\s-]?days?|7d"#, "weekly"), (#"daily|24[\s-]?hours?|24h"#, "daily")] {
            let full = #"\b(?:\#(pattern))\b(?:\s*(?:limit|window|quota|cap))?"#
            if Rx.match(full, clean) != nil { window = name; clean = Rx.replace(full, in: clean, with: "") }
        }
        clean = Rx.replace(#"\(\s*\)"#, in: clean, with: "")
        clean = Rx.replace(#"\s+remaining\s*$"#, in: clean, with: "")
        clean = Rx.replace(#"\s{2,}|\t"#, in: clean, with: " ").trimmed(junk)
        if clean.isEmpty || ["limit", "quota", "window", "baseline", "remaining"].contains(clean.lowercased()) {
            clean = !fallback.isEmpty ? fallback : (text.isEmpty ? "Model Quota" : text)
        }
        return (clean, window)
    }

    static func resetTime(_ text: String, now: Date) -> Date? {
        if let m = Rx.match(#"\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(?::\d{2})?(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})?"#, text) { return ISO.date(m[0]) }

        let parts = Rx.matches(#"(\d+)\s*(days?|d|hours?|hrs?|h|minutes?|mins?|m|seconds?|secs?|s)\b"#, text)
        if !parts.isEmpty {
            let unit: [Character: Double] = ["d": 86400, "h": 3600, "m": 60, "s": 1]
            return now.addingTimeInterval(parts.reduce(0) { $0 + (Double($1[1]!) ?? 0) * (unit[Character($1[2]!.lowercased().prefix(1).description)] ?? 0) })
        }

        guard let m = Rx.match(#"(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\.?\s+(\d{1,2})(?:,?\s+(\d{4}))?(?:[\s,·at]+(\d{1,2}:\d{2}(?:\s*[AP]M)?))?"#, text) else { return nil }
        let year = m[3].flatMap { Int($0) } ?? Calendar.current.component(.year, from: now)
        let time = (m[4] ?? "00:00").uppercased().replacingOccurrences(of: " ", with: "")
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = time.hasSuffix("M") ? "MMM d yyyy h:mma" : "MMM d yyyy HH:mm"
        guard let date = f.date(from: "\(m[1]!.capitalized) \(m[2]!) \(year) \(time)") else { return nil }
        // A yearless date in the past belongs to next year (Dec 30 -> Jan 4).
        return m[3] == nil && date.timeIntervalSince(now) < -86400 ? Calendar.current.date(byAdding: .year, value: 1, to: date) : date
    }

    // MARK: Credits

    public static func parseCredits(_ output: String) -> Double? {
        var text = output
        if let raw = JSONValue(parsing: output) {
            if let n = raw["command"]?["data"]?["remaining_credits"]?.number { return n }
            let u = unwrap(raw)
            if u.error != nil { return nil }
            if let n = u.json.first("balance", "remaining", "ai_credits", "credits")?.number { return n }
            guard let t = u.text else { return nil }
            text = t
        }
        for line in text.withoutANSI.components(separatedBy: .newlines) where line.lowercased().containsAny("balance", "remaining", "available", "credits") {
            if let n = value(Rx.match(number, line)?[0]) { return n }
        }
        return nil
    }

    // MARK: Snapshot

    public static func normalize(raw: JSONValue?, source: String, settings: CLISettings, previous: StateSnapshot?,
                                 rawText: String? = nil, error: String? = nil, now: Date) -> StateSnapshot {
        let unwrapped = raw.map(unwrap)
        let error = error ?? unwrapped?.error
        let root = unwrapped?.json ?? .null
        var buckets = error == nil ? buckets(from: root, now: now) : []
        var meta = UsageText()
        if let text = unwrapped?.text ?? rawText, error == nil {
            meta = parseText(text, now: now)
            if buckets.isEmpty { buckets = meta.buckets }
        }

        let account = root["account"], plan = root["plan"], credits = root["credits"], cost = root["cost"]
        let tier = root.first("subscription_tier", "subscriptionTier", "plan_tier")?.text ?? plan?.first("name", "tier")?.text ?? plan?.text
            ?? account?["subscription_tier"]?.text ?? meta.planName ?? previous?.plan.name
        let kind = planKind(tier, root["account_type"]?.text ?? account?["type"]?.text)

        var status = SyncStatus.ok, updated = now
        if settings.byokActive && buckets.isEmpty {
            status = .byok
        } else if error != nil {
            status = .error
            if let previous, !previous.buckets.isEmpty { buckets = previous.buckets; status = .stale; updated = previous.updatedAt }
        } else if buckets.isEmpty && !StateSnapshot.Plan(name: "", kind: kind).isWorkspace && kind != "gcp_payg" {
            status = .noData
        }

        return StateSnapshot(
            status: status, source: source, updatedAt: updated, error: error,
            account: .init(email: root["email"]?.text ?? account?["email"]?.text ?? meta.email ?? previous?.account.email, byokActive: settings.byokActive),
            plan: .init(name: tier ?? (status == .ok ? "Google AI Plan" : "Antigravity"), kind: kind),
            buckets: buckets,
            credits: .init(balance: credits?.first("remaining", "balance")?.number ?? root.first("ai_credits", "aiCredits")?.number
                               ?? meta.creditBalance ?? previous?.credits.balance,
                           overagesEnabled: settings.overagesEnabled ?? credits?["overages_enabled"]?.bool ?? previous?.credits.overagesEnabled),
            cost: cost?.object != nil ? .init(totalUsd: cost?["total_usd"]?.number, subagentUsd: cost?["subagent_usd"]?.number,
                                              estimated: cost?["estimated"]?.bool ?? true) : previous?.cost,
            agentState: root.first("state", "agent_state")?.text ?? "idle")
    }
}
