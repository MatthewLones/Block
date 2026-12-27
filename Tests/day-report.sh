#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
file=$(mktemp -d)
trap 'rm -f "$file/main.swift"; rmdir "$file"' EXIT
{
  echo 'import Foundation'
  sed -n '/^struct Session:/,/^}/p' Block/Model.swift
  cat Block/Days.swift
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
print("Day totals, live session, DST transitions, streak expiry and 10,000 sessions passed.")
SWIFT
} >"$file/main.swift"
xcrun swift "$file/main.swift"
