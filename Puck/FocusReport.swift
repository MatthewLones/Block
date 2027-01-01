import Foundation

struct FocusWeek {
    let start: Date
    let days: [Date]
    let seconds: [TimeInterval]

    var total: TimeInterval { seconds.reduce(0, +) }
    var activeDays: Int { seconds.filter { $0 > 0 }.count }
    var peak: TimeInterval { seconds.max() ?? 0 }
    var bestDay: Date? {
        guard peak > 0, let i = seconds.firstIndex(of: peak) else { return nil }
        return days[i]
    }

    // Keep the recap and heatmap aligned even in regions with Monday-first calendars.
    static func sunday(containing date: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: 1 - calendar.component(.weekday, from: day), to: day) ?? day
    }

    init(book: DayBook, containing date: Date) {
        let first = Self.sunday(containing: date, calendar: book.calendar)
        start = first
        days = (0..<7).map { book.offset(first, by: $0) }
        seconds = days.map { book.totals[$0] ?? 0 }
    }
}

enum MedalTrack: String, CaseIterable, Identifiable {
    case hours = "Focus time"
    case streak = "Day streak"
    case sessions = "Sessions"

    var id: String { rawValue }
    var targets: [Int] {
        switch self {
        case .hours: [1, 5, 10, 25, 50, 100, 250, 500, 1000]
        case .streak: [3, 7, 14, 30, 60, 100, 180, 365]
        case .sessions: [1, 10, 25, 50, 100, 250, 500, 1000]
        }
    }

    func tier(for target: Int) -> Int {
        guard let index = targets.firstIndex(of: target) else { return 0 }
        return index + 1
    }

    func title(_ number: Int) -> String {
        switch self {
        case .hours: number == 1 ? "1 hour" : "\(number) hours"
        case .streak: "\(number) days"
        case .sessions: number == 1 ? "1 session" : "\(number) sessions"
        }
    }
}

struct MedalProgress {
    let track: MedalTrack
    private(set) var value: Double = 0
    private(set) var earned: [Int: Date] = [:]
    var next: Int? { track.targets.first { earned[$0] == nil } }
    var fraction: Double { next.map { min(1, value / Double($0)) } ?? 1 }
    var featured: Int { earned.keys.max() ?? track.targets[0] }

    mutating func reach(_ amount: Double, on day: Date) {
        guard amount > value else { return }
        value = amount
        while let goal = next, amount >= Double(goal) { earned[goal] = day }
    }
}

// Only computed on opening Highlights. A live session contributes to the recap,
// while records and medals use saved sessions, including the user's older history.
struct FocusReport {
    private(set) var longest: Session?
    private(set) var bestWeek: FocusWeek?
    private(set) var longestRun = 0
    private(set) var runEnd: Date?
    private(set) var hours = MedalProgress(track: .hours)
    private(set) var streak = MedalProgress(track: .streak)
    private(set) var sessions = MedalProgress(track: .sessions)
    let earliest: Date
    let current: Date

    var topMedals: [(track: MedalTrack, goal: Int, date: Date)] {
        MedalTrack.allCases.compactMap { track in
            let earned = progress(track).earned
            guard let goal = earned.keys.max(), let date = earned[goal] else { return nil }
            return (track, goal, date)
        }
    }

    func progress(_ track: MedalTrack) -> MedalProgress {
        switch track {
        case .hours: hours
        case .streak: streak
        case .sessions: sessions
        }
    }

    init(book: DayBook, history: [Session], now: Date, started: Date?) {
        let calendar = book.calendar
        let days = book.totals.keys.sorted()
        current = FocusWeek.sunday(containing: now, calendar: calendar)
        earliest = FocusWeek.sunday(containing: min(days.first ?? now, started ?? now), calendar: calendar)
        // Read original sessions, since DayBook splits overnight entries at midnight.
        var longestSeconds: TimeInterval = 0
        for session in history.sorted(by: { $0.end < $1.end }) where session.end > session.start {
            let seconds = session.end.timeIntervalSince(session.start)
            if seconds > longestSeconds {
                longest = session
                longestSeconds = seconds
            }
            sessions.reach(sessions.value + 1, on: session.end)
        }

        var previous: Date?
        var run = 0
        var time: TimeInterval = 0
        var weekStart: Date?
        for day in days {
            run = previous.map { calendar.isDate(book.offset($0, by: 1), inSameDayAs: day) } == true ? run + 1 : 1
            previous = day
            if run > longestRun {
                longestRun = run
                runEnd = day
                streak.reach(Double(run), on: day)
            }
            time += book.totals[day] ?? 0
            hours.reach(time / 3600, on: day)
            let start = FocusWeek.sunday(containing: day, calendar: calendar)
            if start != weekStart {
                let week = FocusWeek(book: book, containing: day)
                if week.total > (bestWeek?.total ?? 0) { bestWeek = week }
                weekStart = start
            }
        }
    }
}

// A value owned only by the Activity view. No Model reference, storage or sync.
struct ActivitySample {
    let sessions: [Session]
    let book: DayBook

    #if DEBUG
    // Developer preview on this build. UI tests choose their own fixture.
    static let defaultPreview = !ProcessInfo.processInfo.arguments.contains("-uiTest")
    init(now: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: now)
        var items = [Session]()
        // A full year, a couple of breaks, and a recent run. Spread sessions
        // across daylight hours even on 23-hour days.
        for ago in 0..<365 {
            if ago == 68 || (ago > 68 && (ago % 9 == 0 || (ago + ago / 14) % 7 == 5 || (77...82).contains(ago) || (208...221).contains(ago))) { continue }
            guard let day = calendar.date(byAdding: .day, value: -ago, to: today) else { continue }
            let pattern = (ago * 13 + ago / 3 + ago / 7) % 11
            let count = ago == 0 ? 2 : 1 + (pattern % 3)
            for slot in 0..<count {
                let minutes = [34, 12, 48, 65, 22, 92, 52, 26, 7, 38, 70][(pattern + slot * 5) % 11]
                var start = day + Double(7 + slot * 5) * 3600
                if ago == 0 {
                    let available = now.timeIntervalSince(today)
                    start = today + available * (slot == 0 ? 0.25 : 0.7)
                }
                let duration = ago == 32 && slot == 0 ? 167 : minutes
                let end = min(start + Double(duration * 60), now)
                if end > start { items.append(Session(start: start, end: end, emergency: false)) }
                if ago == 0 && now.timeIntervalSince(today) < 7200 { break }
            }
        }
        sessions = items.sorted { $0.start > $1.start }
        book = DayBook(sessions, calendar: calendar)
    }
    #else
    private init() { sessions = []; book = DayBook() }
    #endif
}

// Friends only receive these aggregates after a separate opt-in. No session
// identifiers, dates, start/end times, app choices or medal dates are included.
struct FriendStats: Codable, Equatable {
    let seconds, days, sessions, longest, bestWeek, streak: Int

    static func summary(_ report: FocusReport, activeDays: Int) -> Self {
        let longest = report.longest.map { $0.end.timeIntervalSince($0.start) } ?? 0
        return Self(seconds: Int((report.hours.value * 3600).rounded(.down)),
                    days: activeDays, sessions: Int(report.sessions.value), longest: Int(longest),
                    bestWeek: Int(report.bestWeek?.total ?? 0), streak: report.longestRun)
    }

    func value(_ track: MedalTrack) -> Double {
        switch track {
        case .hours: Double(seconds) / 3600
        case .streak: Double(streak)
        case .sessions: Double(sessions)
        }
    }

    func awards(_ track: MedalTrack) -> [Int] {
        track.targets.filter { Double($0) <= value(track) }
    }
}
