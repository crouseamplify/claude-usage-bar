import Foundation

struct UsageReader {

    static func read() -> UsageSummary {
        let buckets = DateBuckets()
        let projectsURL = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".claude/projects")

        // Pre-fill daily points so every day in the 30-day window is present
        var perDay: [String: DayUsage] = [:]
        for key in buckets.allKeys { perDay[key] = .empty }

        var summary = UsageSummary()
        var messages: [String: MessageRecord] = [:]

        if let enumerator = FileManager.default.enumerator(
            at: projectsURL, includingPropertiesForKeys: nil
        ) {
            for case let url as URL in enumerator {
                guard url.pathExtension == "jsonl" else { continue }
                // First folder below projects/; subagent transcripts are nested deeper. Counting back
                // by level still works when the enumerator returns symlink-resolved paths.
                let projectFolder = url.pathComponents[url.pathComponents.count - enumerator.level]
                parseJSONL(at: url, projectKey: projectFolder, summary: &summary, messages: &messages)
            }
        }
        tally(messages.values, buckets: buckets, summary: &summary, perDay: &perDay)

        // Build sorted daily points
        summary.dailyPoints = buckets.allKeys
            .sorted()
            .compactMap { key -> DailyPoint? in
                guard let date = buckets.dateFor(key: key),
                      let usage = perDay[key] else { return nil }
                return DailyPoint(date: date, usage: usage)
            }

        return summary
    }

    // MARK: - Private

    /// One API response. Claude Code writes a line per content block, all sharing the
    /// same `message.id`, and may copy lines into other files (e.g. subagent transcripts).
    private struct MessageRecord {
        var timestamp: String
        var projectKey: String
        var model: String?
        var usage: TokenUsage
    }

    private static func parseJSONL(
        at url: URL,
        projectKey: String,
        summary: inout UsageSummary,
        messages: inout [String: MessageRecord]
    ) {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return }
        let decoder = JSONDecoder()

        if summary.byProject[projectKey] == nil {
            summary.byProject[projectKey] = ProjectSummary(displayName: projectDisplayName(from: projectKey))
        }

        for line in content.split(separator: "\n", omittingEmptySubsequences: true) {
            let data = Data(line.utf8)
            guard let msg = try? decoder.decode(SessionMessage.self, from: data),
                  msg.type == "assistant",
                  let ts = msg.timestamp,
                  let apiMsg = msg.message,
                  let tokenUsage = apiMsg.usage,
                  apiMsg.model != "<synthetic>"
            else { continue }

            // Lines without an id can't be matched to others, so each counts on its own.
            let id = apiMsg.id ?? UUID().uuidString
            guard var record = messages[id] else {
                messages[id] = MessageRecord(timestamp: ts, projectKey: projectKey, model: apiMsg.model, usage: tokenUsage)
                continue
            }
            // The earliest line decides the day and project; the project key breaks ties so
            // the result doesn't depend on file order. Output tokens only grow while a
            // response streams, so the largest count is the final usage.
            if (ts, projectKey) < (record.timestamp, record.projectKey) {
                record.timestamp = ts
                record.projectKey = projectKey
            }
            if (tokenUsage.outputTokens ?? 0) > (record.usage.outputTokens ?? 0) {
                record.usage = tokenUsage
            }
            messages[id] = record
        }
    }

    private static func tally(
        _ messages: some Sequence<MessageRecord>,
        buckets: DateBuckets,
        summary: inout UsageSummary,
        perDay: inout [String: DayUsage]
    ) {
        for message in messages {
            let tokenUsage = message.usage
            let projectKey = message.projectKey
            let day = String(message.timestamp.prefix(10))
            let pricing = ModelPricing.forModel(
                message.model,
                messageDate: parseTimestamp(message.timestamp) ?? Date(),
                promptTokens: tokenUsage.promptTokens
            )

            if day == buckets.today {
                summary.today.add(tokenUsage: tokenUsage, pricing: pricing)
                summary.sevenDay.add(tokenUsage: tokenUsage, pricing: pricing)
                summary.thirtyDay.add(tokenUsage: tokenUsage, pricing: pricing)
                perDay[day]?.add(tokenUsage: tokenUsage, pricing: pricing)
                let modelKey = message.model ?? "unknown"
                summary.todayByModel[modelKey, default: ModelCost()]
                    .add(tokenUsage: tokenUsage, pricing: pricing)
                summary.byProject[projectKey]?.today.add(tokenUsage: tokenUsage, pricing: pricing)
                summary.byProject[projectKey]?.sevenDay.add(tokenUsage: tokenUsage, pricing: pricing)
                summary.byProject[projectKey]?.thirtyDay.add(tokenUsage: tokenUsage, pricing: pricing)
                summary.byProject[projectKey]?.todayByModel[modelKey, default: ModelCost()]
                    .add(tokenUsage: tokenUsage, pricing: pricing)
            } else if buckets.sevenDaySet.contains(day) {
                summary.sevenDay.add(tokenUsage: tokenUsage, pricing: pricing)
                summary.thirtyDay.add(tokenUsage: tokenUsage, pricing: pricing)
                perDay[day]?.add(tokenUsage: tokenUsage, pricing: pricing)
                summary.byProject[projectKey]?.sevenDay.add(tokenUsage: tokenUsage, pricing: pricing)
                summary.byProject[projectKey]?.thirtyDay.add(tokenUsage: tokenUsage, pricing: pricing)
            } else if buckets.thirtyDaySet.contains(day) {
                summary.thirtyDay.add(tokenUsage: tokenUsage, pricing: pricing)
                perDay[day]?.add(tokenUsage: tokenUsage, pricing: pricing)
                summary.byProject[projectKey]?.thirtyDay.add(tokenUsage: tokenUsage, pricing: pricing)
            }
        }
    }

    private static let isoWithFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoWithoutFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// Parses a session message's ISO 8601 timestamp so cost calculations can pick the
    /// pricing tier that was in effect when the message actually happened.
    private static func parseTimestamp(_ ts: String) -> Date? {
        isoWithFraction.date(from: ts) ?? isoWithoutFraction.date(from: ts)
    }

    static func projectDisplayName(from folderName: String) -> String {
        let s = folderName.hasPrefix("-") ? String(folderName.dropFirst()) : folderName
        // Strip known macOS path prefixes, leaving just the project-relative path.
        // Google Drive paths: Users-<name>-Library-CloudStorage-GoogleDrive-<email>-My-Drive-<rest>
        // The email segment contains dashes, so .*? (non-greedy) anchors on the literal -My-Drive-.
        let patterns = [
            #"^Users-[^-]+-Library-CloudStorage-GoogleDrive-.*?-My-Drive-(?:Code-Projects-|code-|Projects-)?"#,
            #"^Users-[^-]+-(?:Documents|Desktop|code|Code|Projects|Developer)-"#,
            #"^Users-[^-]+-"#,
        ]
        for pattern in patterns {
            if let range = s.range(of: pattern, options: .regularExpression) {
                let candidate = String(s[range.upperBound...])
                if !candidate.isEmpty { return candidate }
            }
        }
        return s
    }
}

// MARK: - Date helpers

struct DateBuckets {
    let today: String
    let sevenDaySet: Set<String>
    let thirtyDaySet: Set<String>
    let allKeys: [String]
    private let keyToDate: [String: Date]

    init() {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        fmt.locale = Locale(identifier: "en_US_POSIX")

        let cal = Calendar.current
        let now = Date()

        func key(_ offset: Int) -> String {
            fmt.string(from: cal.date(byAdding: .day, value: offset, to: now)!)
        }

        let todayKey   = key(0)
        let sevenKeys  = (1...6).map  { key(-$0) }
        let thirtyKeys = (7...29).map { key(-$0) }
        let all        = [todayKey] + sevenKeys + thirtyKeys

        today        = todayKey
        sevenDaySet  = Set(sevenKeys)
        thirtyDaySet = Set(thirtyKeys)
        allKeys      = all
        keyToDate    = Dictionary(uniqueKeysWithValues: all.compactMap { k in
            fmt.date(from: k).map { (k, $0) }
        })
    }

    func dateFor(key: String) -> Date? { keyToDate[key] }
}
