import SwiftUI

private extension FocusWeek {
    var duration: String { total > 0 ? DayBook.duration(total) : "0m" }

    func dates(through today: Date) -> String {
        let last = max(start, min(days[6], today))
        let format = Date.FormatStyle.dateTime.month(.abbreviated).day()
        if last == start { return start.formatted(format.year()) }
        return start.formatted(format) + " – " + last.formatted(format.year())
    }
}

struct HighlightsRow: View {
    let week: FocusWeek

    var body: some View {
        HStack(spacing: 10) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<7, id: \.self) { index in
                    Capsule().fill(week.seconds[index] > 0 ? Style.mint : .white.opacity(0.22))
                        .frame(width: 3, height: 4 + 16 * week.seconds[index] / max(week.peak, 1))
                }
            }.frame(height: 20, alignment: .bottom)
            Text("Highlights").font(.subheadline.weight(.semibold))
            Spacer(minLength: 0)
            Text(week.total > 0 ? week.duration + " this week" : "Weekly recap")
                .font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()).padding(.vertical, -7)
    }
}

struct Highlights: View {
    let sample: ActivitySample?
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("haptics") private var haptics = true
    @State private var selectedWeek: Date?
    @State private var report: FocusReport?
    @State private var track: MedalTrack?
    @State private var sharing = false
    @State private var selectedDay: Date?
    @State private var tilting = false
    @State private var lastTiltEnd = Date.distantPast

    private struct Revision: Equatable {
        let count: Int
        let today: Date
        let started: Date?
        let calendar: Calendar
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { tick in
            let book = sample?.book ?? model.book
            let started = sample == nil ? model.data.started : nil
            let history = sample?.sessions ?? model.data.history
            let today = book.calendar.startOfDay(for: tick.date)
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Text("Highlights").font(Style.heading(36)).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                    Button { sharing = true } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.medium)).foregroundStyle(Style.mint)
                            .padding(.horizontal, 12).frame(minHeight: 40).background(Style.mint.opacity(0.08), in: Capsule())
                    }.buttonStyle(.plain).accessibilityLabel("Share highlights")
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.footnote).foregroundStyle(.secondary)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Close")
                }.padding(.top, 24)
                if let report {
                    let start = selectedWeek ?? report.current
                    let live = book.including(started, now: tick.date)
                    let week = FocusWeek(book: live, containing: start)
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 28) {
                            recap(week, today: today, report: report)
                            RecordGallery(report: report)
                            milestones(report)
                        }.padding(.top, 12).padding(.bottom, 26)
                    }.sheet(isPresented: $sharing) {
                        ShareHighlights(week: week, today: today, report: report, sample: sample != nil).sheetStyle()
                    }
                } else { Spacer() }
            }.padding(.horizontal, 20)
                .onChange(of: Revision(count: history.count, today: today,
                                       started: started, calendar: book.calendar), initial: true) { _, _ in
                    report = FocusReport(book: book, history: history, now: tick.date, started: started)
                    selectedWeek = nil
                    selectedDay = nil
                }
        }
        .presentationDetents([.large])
        .sensoryFeedback(.selection, trigger: selectedWeek) { _, _ in haptics }
        .sheet(item: $track) { track in
            if let report { MedalDetail(progress: report.progress(track)).sheetStyle() }
        }
    }

    private func recap(_ week: FocusWeek, today: Date, report: FocusReport) -> some View {
        let current = week.start == report.current
        let earlier = week.start > report.earliest
        let index = week.days.firstIndex { $0 == selectedDay }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                Button { move(-1, from: week) } label: {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44)
                }.disabled(!earlier).accessibilityLabel("Previous week")
                Spacer(minLength: 0)
                Text(week.dates(through: today)).font(.subheadline.weight(.medium))
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Button { move(1, from: week) } label: {
                    Image(systemName: "chevron.right").frame(width: 44, height: 44)
                }.disabled(current).accessibilityLabel("Next week")
            }.font(.footnote.bold()).padding(.horizontal, -12)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(current ? "This week" : "Weekly recap").font(.subheadline).foregroundStyle(Style.mint)
                    Text(week.duration).font(Style.heading(42)).lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer()
            }
            WeekBars(week: week, today: today, selected: selectedDay) { day in
                selectedDay = selectedDay == day ? nil : day
            }
            HStack(spacing: 4) {
                if let index {
                    Text(week.days[index].formatted(.dateTime.weekday(.wide)))
                    Spacer()
                    Text(week.seconds[index] > 0 ? DayBook.duration(week.seconds[index]) : "0m").foregroundStyle(Style.mint)
                } else {
                    Text(week.activeDays == 1 ? "1 active day" : "\(week.activeDays) active days")
                    Spacer()
                    if let day = week.bestDay {
                        Text("Best on " + day.formatted(.dateTime.weekday(.wide))).foregroundStyle(Style.mint)
                    }
                }
            }.font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
        }.padding(.horizontal, 18).padding(.top, 5).padding(.bottom, 18)
            .background(RecapBackground().clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous)))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.08)).allowsHitTesting(false))
            .modifier(CardMotion(onHold: { active in
                tilting = active
                if !active { lastTiltEnd = .now }
            }))
            .simultaneousGesture(DragGesture(minimumDistance: 26).onEnded { drag in
                guard !tilting, Date.now.timeIntervalSince(lastTiltEnd) > 0.12 else { return }
                let delta = drag.translation
                guard abs(delta.width) > 45, abs(delta.width) > abs(delta.height) * 1.6 else { return }
                if delta.width > 0 && earlier { move(-1, from: week) }
                if delta.width < 0 && !current { move(1, from: week) }
            })
    }

    private func move(_ step: Int, from week: FocusWeek) {
        withAnimation(reduced ? nil : .snappy(duration: 0.24)) {
            selectedDay = nil
            selectedWeek = (sample?.book ?? model.book).offset(week.start, by: 7 * step)
        }
    }

    private func milestones(_ report: FocusReport) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Milestones").font(Style.heading(27))
            HStack(alignment: .top, spacing: 8) {
                ForEach(MedalTrack.allCases) { item in
                    let progress = report.progress(item)
                    let earned = !progress.earned.isEmpty
                    Button { track = item } label: {
                        VStack(spacing: 8) {
                            Medal(track: item, tier: progress.earned.count).frame(width: 76, height: 76)
                            Text(item.rawValue).font(.footnote.weight(.semibold))
                            Text((earned ? "" : "First at ") + item.title(progress.featured))
                                .foregroundStyle(earned ? item.tint : Color.secondary).font(.caption)
                        }.lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity)
                    }.buttonStyle(PuckPress()).accessibilityLabel(item.rawValue + " milestones")
                        .accessibilityValue("\(progress.earned.count) earned")
                }
            }
        }
    }
}

private struct RecapBackground: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.12, green: 0.28, blue: 0.26), Color(red: 0.07, green: 0.115, blue: 0.13)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

private struct WeekBars: View {
    let week: FocusWeek
    let today: Date
    var selected: Date?
    var tap: ((Date) -> Void)?

    var body: some View {
        HStack(alignment: .bottom, spacing: 7) {
            ForEach(0..<7, id: \.self) { index in
                let date = week.days[index]
                let amount = week.seconds[index]
                let height = amount == 0 ? 4 : 8 + 65 * amount / max(week.peak, 1)
                let bright = selected.map { $0 == date } ?? (amount == week.peak)
                VStack(spacing: 7) {
                    ZStack(alignment: .bottom) {
                        Capsule().fill(.white.opacity(date > today ? 0.025 : 0.055))
                        if amount > 0 {
                            Capsule().fill(LinearGradient(colors: [Style.mint, Color(red: 0.17, green: 0.62, blue: 0.55)],
                                                           startPoint: .top, endPoint: .bottom))
                                .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 1))
                                .opacity(bright ? 1 : 0.6).frame(height: height)
                        } else if date <= today {
                            Capsule().fill(.white.opacity(0.18)).frame(height: 4)
                        }
                    }.frame(maxWidth: 26).frame(height: 73)
                    Text(["S","M","T","W","T","F","S"][index]).font(.caption.weight(.semibold))
                        .foregroundStyle(date == selected ? Style.mint : .white.opacity(date > today ? 0.27 : 0.75))
                }.frame(maxWidth: .infinity).contentShape(Rectangle())
                    .onTapGesture { if date <= today { tap?(date) } }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(date.formatted(.dateTime.weekday(.wide)))
                    .accessibilityValue(amount > 0 ? DayBook.duration(amount) : "No sessions")
                    .accessibilityHidden(date > today)
            }
        }
    }
}

struct WeeklyCard: View {
    let week: FocusWeek
    let today: Date
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Puck").font(Style.heading(26))
                Spacer()
                Text(week.dates(through: today)).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer()
            Text("WEEKLY RECAP").font(.caption2.bold()).tracking(1.6).foregroundStyle(Style.mint)
            Text(week.duration).font(Style.heading(46)).minimumScaleFactor(0.55).lineLimit(1)
            Spacer()
            WeekBars(week: week, today: today)
        }.foregroundStyle(.white).padding(24).frame(width: 300, height: 300).background(RecapBackground())
    }
}


private struct ShareHighlights: View {
    let week: FocusWeek
    let today: Date
    let report: FocusReport
    let sample: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var position: Int? = 0
    @State private var preview: ShareBadge?
    private var cards: [ShareBadge] {
        var items = [ShareBadge]()
        if week.total > 0 {
            items.append(ShareBadge(kind: "Weekly recap", value: week.duration, date: today, week: week))
        }
        if let session = report.longest {
            items.append(ShareBadge(kind: "Longest session", value: DayBook.duration(session.end.timeIntervalSince(session.start)),
                                    date: session.start))
        }
        if let best = report.bestWeek {
            items.append(ShareBadge(kind: "Best week", value: best.duration, date: best.start))
        }
        if let end = report.runEnd {
            items.append(ShareBadge(kind: "Longest streak", value: report.longestRun == 1 ? "1 day" : "\(report.longestRun) days", date: end))
        }
        for (track, goal, date) in report.topMedals {
            items.append(ShareBadge(kind: track.rawValue, value: track.title(goal), date: date,
                                    medal: track, medalTier: track.tier(for: goal)))
        }
        return items
    }

    var body: some View {
        let items = cards
        VStack(spacing: 16) {
            PanelHeader(title: "Share", simple: true) { dismiss() }
                .padding(.horizontal, 20)
            if items.isEmpty {
                Spacer()
                Text("Complete a session to share your first highlight.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
                Spacer()
            } else {
                GeometryReader { proxy in
                    let width = max(1, min(300, proxy.size.width - 60, proxy.size.height))
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 14) {
                            ForEach(items.indices, id: \.self) { index in
                                let item = items[index]
                                Button { preview = item } label: {
                                    item.card.dynamicTypeSize(.large)
                                        .clipShape(RoundedRectangle(cornerRadius: 26))
                                        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(.white.opacity(0.1)))
                                        .scaleEffect(width / 300).frame(width: width, height: width)
                                }.buttonStyle(PuckPress()).accessibilityLabel(item.kind).accessibilityValue(item.value)
                                    .id(index)
                            }
                        }.scrollTargetLayout()
                    }
                    .contentMargins(.horizontal, (proxy.size.width - width) / 2, for: .scrollContent)
                    .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
                    .scrollPosition(id: $position, anchor: .center)
                }.frame(maxHeight: 300)
                HStack(spacing: 6) {
                    ForEach(items.indices, id: \.self) { index in
                        let active = index == (position ?? 0)
                        Capsule().fill(active ? Style.mint : Color.white.opacity(0.22))
                            .frame(width: active ? 16 : 6, height: 6)
                    }
                }.animation(.snappy(duration: 0.2), value: position).accessibilityHidden(true)
                Text("Tap a card to share")
                    .font(.subheadline).foregroundStyle(.secondary).padding(.bottom, 12)
            }
        }.presentationDetents([.height(510), .large])
            .sheet(item: $preview) { BadgeSheet(badge: $0, sample: sample).sheetStyle() }
    }
}
