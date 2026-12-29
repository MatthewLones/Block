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
