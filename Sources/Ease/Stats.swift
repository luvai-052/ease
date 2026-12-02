import Foundation

struct DayStat: Codable, Equatable {
    var taken = 0
    var skipped = 0
    var snoozed = 0
    var activeSeconds = 0
    var eyesOffSeconds = 0

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        taken = try c.decodeIfPresent(Int.self, forKey: .taken) ?? 0
        skipped = try c.decodeIfPresent(Int.self, forKey: .skipped) ?? 0
        snoozed = try c.decodeIfPresent(Int.self, forKey: .snoozed) ?? 0
        activeSeconds = try c.decodeIfPresent(Int.self, forKey: .activeSeconds) ?? 0
        eyesOffSeconds = try c.decodeIfPresent(Int.self, forKey: .eyesOffSeconds) ?? 0
    }
}

/// Per-day counters, kept locally in UserDefaults.
@MainActor
final class StatsStore: ObservableObject {
    @Published private(set) var days: [String: DayStat] = [:]
    private let key = "stats.v1"
    private var unsavedSeconds = 0

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([String: DayStat].self, from: data) {
            days = decoded
        }
    }

    static func dayKey(_ date: Date) -> String { formatter.string(from: date) }

    var today: DayStat { days[Self.dayKey(Date())] ?? DayStat() }

    /// The last `count` days, oldest first.
    func recent(_ count: Int) -> [(date: Date, stat: DayStat)] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        return (0..<count).reversed().map { offset in
            let date = cal.date(byAdding: .day, value: -offset, to: start)!
            return (date, days[Self.dayKey(date)] ?? DayStat())
        }
    }

    func record(_ change: (inout DayStat) -> Void) {
        let k = Self.dayKey(Date())
        var stat = days[k] ?? DayStat()
        change(&stat)
        days[k] = stat
        save()
    }

    func record(eyesOff seconds: Int) {
        let k = Self.dayKey(Date())
        days[k, default: DayStat()].eyesOffSeconds += seconds
        unsavedSeconds += 1
        if unsavedSeconds >= 60 { save() }
    }

    func addActiveSecond() {
        let k = Self.dayKey(Date())
        days[k, default: DayStat()].activeSeconds += 1
        unsavedSeconds += 1
        if unsavedSeconds >= 60 { save() }
    }

    func save() {
        unsavedSeconds = 0
        // Keep about three months.
        if days.count > 100 {
            for k in days.keys.sorted().dropLast(90) { days.removeValue(forKey: k) }
        }
        if let data = try? JSONEncoder().encode(days) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
