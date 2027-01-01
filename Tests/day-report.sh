#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
file=$(mktemp -d)
trap 'rm -f "$file/main.swift"; rmdir "$file"' EXIT
{
  echo 'import Foundation'
  sed -n '/^struct Session:/,/^}/p' Puck/Model.swift
  cat Puck/Days.swift Puck/FocusReport.swift
  sed -n '/^struct TiltPosition:/,/^}/p' Puck/CardMotion.swift
  cat <<'SWIFT'
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "America/Toronto")!
let formatter = ISO8601DateFormatter()
func at(_ s: String) -> Date { formatter.date(from: s)! }
let start = at("2026-03-07T23:30:00-05:00")
let day = at("2026-03-08T00:00:00-05:00")
let end = at("2026-03-09T00:00:00-04:00")
let night = Session(start: start, end: end, emergency: false)
let book = DayBook([night], calendar: calendar)
precondition(book.totals.count == 2 && book.totals[day] == 23*3600 && book.totals[end] == nil)
precondition(book.streak(now: end) == 2 && book.streak(now: book.offset(end, by: 1)) == 0)
let current = book.including(end, now: end + 30)
precondition(current.streak(now: end + 30) == 3 && current.sessions[end]?.first?.live == true)
precondition(book.totals[end] == nil)
let fall = at("2026-11-01T00:00:00-04:00")
let longDay = Session(start: fall, end: book.offset(fall, by: 1), emergency: true)
precondition(DayBook([longDay], calendar: calendar).totals[fall] == 25*3600)
let history = (0..<10000).map { index -> Session in
    let t = book.offset(day, by: -index / 10) + Double(index % 10)*60
    return Session(start: t, end: t + 15, emergency: false)
}
let large = DayBook(history, calendar: calendar)
precondition(large.sessions.count == 1000 && large.streak(now: day + 800) == 1000)
precondition(large.totals.values.allSatisfy { $0 == 150 })
precondition(DayBook.duration(3661) == "1h 1m" && DayBook.duration(59) == "59s")
func report(_ history: [Session], _ now: Date, started: Date? = nil) -> FocusReport {
    FocusReport(book: DayBook(history, calendar: calendar), history: history, now: now, started: started)
}
let blank = report([], end)
precondition(blank.longest == nil && blank.bestWeek == nil && blank.longestRun == 0)
precondition(blank.hours.next == 1 && blank.sessions.next == 1 && blank.streak.next == 3)
let started = report([], end + 120, started: start)
precondition(started.earliest < started.current && started.sessions.value == 0)
let live = DayBook(calendar: calendar).including(start, now: end + 120)
let thisWeek = FocusWeek(book: live, containing: end)
precondition(thisWeek.days[0] == day && thisWeek.days[1] == end && thisWeek.days.count == 7)
precondition(thisWeek.total == 23*3600+120 && thisWeek.activeDays == 2 && thisWeek.bestDay == day)
precondition(FocusWeek(book: live, containing: start).total == 1800)
let overnight = report([night], end)
precondition(overnight.sessions.value == 1 && overnight.longest?.id == night.id)
precondition(overnight.hours.value == 23.5 && overnight.hours.earned[10] == day)
precondition(overnight.bestWeek?.total == 23*3600 && overnight.longestRun == 2)
precondition(report([longDay], longDay.end).bestWeek?.total == 25*3600)
let newYear = at("2027-01-01T08:00:00-05:00")
let yearWeek = FocusWeek(book: book, containing: newYear)
precondition(yearWeek.start == at("2026-12-27T00:00:00-05:00"))
let days = [0,1,2,5,6,7,8].map { day -> Session in
    let when = book.offset(newYear, by: day)
    return Session(start: when, end: when+3600, emergency: false)
}
let earned = report(days.reversed(), book.offset(newYear, by: 10))
precondition(earned.longestRun == 4 && earned.streak.earned[3] == calendar.startOfDay(for: days[2].start))
precondition(earned.hours.earned[5] == calendar.startOfDay(for: days[4].start))
precondition(earned.sessions.earned[1] == days[0].end && earned.streak.next == 7)
let full = report(history, day + 800)
precondition(full.longestRun == 1000 && full.streak.next == nil && full.sessions.next == nil)
precondition(full.hours.value*3600 == 150000 && full.bestWeek?.total == 7*150)
precondition(full.streak.fraction == 1 && blank.streak.fraction == 0)
precondition(earned.hours.fraction == 0.7 && earned.streak.fraction == 4.0/7)
precondition(MedalTrack.streak.tier(for: 30) == 4 && MedalTrack.sessions.tier(for: 1) == 1)
#if DEBUG
let derived = FriendStats.summary(earned, activeDays: 7)
let fields = try JSONSerialization.jsonObject(with: JSONEncoder().encode(derived)) as! [String:Any]
precondition(Set(fields.keys) == ["seconds","days","sessions","bestWeek","longest","streak"])
precondition(derived.days == 7 && derived.sessions == 7 && derived.streak == 4)
precondition(derived.awards(.streak) == [3] && derived.awards(.hours) == [1,5])
let bounds = CGSize(width: 310, height: 160)
precondition(TiltPosition.at(CGPoint(x:155,y:80), in:bounds) == TiltPosition())
precondition(TiltPosition.at(CGPoint(x:310,y:0), in:bounds) == TiltPosition(x:1,y:-1))
precondition(TiltPosition.at(CGPoint(x:-200,y:190), in:bounds) == TiltPosition(x:-1,y:1))
precondition(TiltPosition.at(CGPoint(x:77.5,y:120), in:bounds) == TiltPosition(x:-0.5,y:0.5))
let original = try JSONEncoder().encode(night)
let previewNow = at("2026-12-29T13:41:00-05:00")
let preview = ActivitySample(now: previewNow, calendar: calendar)
let previewReport = report(preview.sessions,previewNow)
precondition(preview.sessions.count > 450 && preview.book.totals.count > 250)
precondition(preview.sessions.allSatisfy { $0.start < $0.end && $0.end <= previewNow })
precondition(preview.book.streak(now: previewNow) == 68)
precondition(previewReport.longestRun == 68 && previewReport.earliest < book.offset(previewNow, by:-359))
precondition(previewReport.hours.earned.count >= 5 && previewReport.hours.next != nil)
precondition(previewReport.topMedals.count == 3)
for medal in previewReport.topMedals {
    let awards = previewReport.progress(medal.track).earned
    precondition(medal.goal == awards.keys.max() && awards[medal.goal] == medal.date)
}
for date in [day, fall, fall+600, day+3600, previewNow, newYear] {
    let items = ActivitySample(now:date, calendar:calendar).sessions
    for (later, earlier) in zip(items, items.dropFirst()) { precondition(later.start >= earlier.end) }
}
let saved = try JSONDecoder().decode(Session.self,from:original)
precondition(saved.id == night.id && book.totals.count == 2 && book.sessions[day]?.count == 1)
print("Preview: \(preview.sessions.count) sessions, \(preview.book.totals.count) days, \(Int(previewReport.hours.value)) hours, \(previewReport.longestRun) day streak.")
#endif
print("Recaps, personal records, milestone dates, new year, empty and live history passed.")
print("Day totals, live session, DST transitions, streak expiry and 10,000 sessions passed.")
SWIFT
} >"$file/main.swift"
xcrun swift -D DEBUG "$file/main.swift"
