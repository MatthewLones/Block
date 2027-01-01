import Foundation

// Day boundaries use local calendar intervals so daylight saving changes
// and sessions crossing midnight both contribute the correct duration.
struct DayBook {
    struct Entry: Identifiable {
        let id: UUID
        let seconds: TimeInterval
        let live: Bool
    }

    private(set) var sessions: [Date: [Entry]] = [:]
    private(set) var totals: [Date: TimeInterval] = [:]
    let calendar: Calendar

    init(_ history: [Session] = [], calendar: Calendar = .current) {
        self.calendar = calendar
        for session in history {
            append(id: session.id, from: session.start, to: session.end, live: false)
        }
    }

    private mutating func append(id: UUID, from: Date, to: Date, live: Bool) {
        var cursor = from
        while cursor < to, let day = calendar.dateInterval(of: .day, for: cursor), day.end > cursor {
            let seconds = min(day.end, to).timeIntervalSince(cursor)
            let entry = Entry(id: id, seconds: seconds, live: live)
            if live { sessions[day.start, default: []].insert(entry, at: 0) }
            else { sessions[day.start, default: []].append(entry) }
            totals[day.start, default: 0] += seconds
            cursor = day.end
        }
    }

    func including(_ start: Date?, now: Date) -> DayBook {
        guard let start, now > start else { return self }
        var book = self
        book.append(id: Self.liveID, from: start, to: now, live: true)
        return book
    }
    private static let liveID = UUID()

    func offset(_ day: Date, by value: Int) -> Date {
        calendar.date(byAdding: .day, value: value, to: day) ?? day
    }

    func streak(now: Date) -> Int {
        var day = calendar.startOfDay(for: now)
        if totals[day] == nil { day = offset(day, by: -1) }
        var count = 0
        while totals[day] != nil, count < totals.count {
            count += 1
            day = offset(day, by: -1)
        }
        return count
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        if total < 60 { return "\(max(1, total))s" }
        let hours = total / 3600, minutes = total / 60 % 60
        if hours == 0 { return "\(minutes)m" }
        return minutes == 0 ? "\(hours)h" : "\(hours)h \(minutes)m"
    }
}

// Local civil dates, encoded as day numbers. Two friends who focused on
// Tuesday see a shared Tuesday even when they live in different time zones.
struct FocusActivity: Codable, Equatable {
    let endDay: Int
    let minutes: [Int]
    var firstDay: Int { endDay - minutes.count + 1 }
    var lastWeek: Int { minutes.suffix(7).reduce(0, +) }
    var activeDays: Int { minutes.filter { $0 > 0 }.count }

    static func number(_ date: Date, calendar: Calendar) -> Int {
        let seconds = date.timeIntervalSince1970 + Double(calendar.timeZone.secondsFromGMT(for: date))
        return Int(floor(seconds / 86400))
    }

    static func snapshot(_ book: DayBook, now: Date) -> Self {
        let today = book.calendar.startOfDay(for: now)
        let minutes = (-90...0).map { offset -> Int in
            let seconds = book.totals[book.offset(today, by: offset)] ?? 0
            return seconds > 0 ? min(1500, max(1, Int((seconds / 60).rounded()))) : 0
        }
        return Self(endDay: number(now, calendar: book.calendar), minutes: minutes)
    }

    func amount(on day: Int) -> Int {
        let index = day - firstDay
        return minutes.indices.contains(index) ? minutes[index] : 0
    }

    func together(with other: Self) -> Int {
        minutes.indices.filter { minutes[$0] > 0 && other.amount(on: firstDay + $0) > 0 }.count
    }

    #if DEBUG
    static func sample(days: Int, now: Date = Date()) -> Self {
        let values = (0..<91).reversed().map { ago -> Int in
            if ago == days || (ago > days && (ago * 5 + days) % 9 < 3) { return 0 }
            return 6 + (ago * 47 + days * 31) % 145
        }
        return Self(endDay: number(now, calendar: .current), minutes: values)
    }
    #endif
}
