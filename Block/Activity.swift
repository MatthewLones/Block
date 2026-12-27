import SwiftUI

struct Activity: View {
    @Environment(Model.self) private var model
    @State private var selection: Date?
    @State private var limit = 8
    @State private var badge: ShareBadge?
    @State private var friends = false
    @Environment(\.calendar) private var calendar

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 15)) { tick in
            let book = model.book.including(model.data.started, now: tick.date)
            let today = calendar.startOfDay(for: tick.date)
            let day = selection.map { min(today, calendar.startOfDay(for: $0)) } ?? today
            let streak = book.streak(now: tick.date)
            let entries = book.sessions[day] ?? []
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Heading("Activity")
                        Button { friends = true } label: {
                            Image(systemName: "person.2.fill").frame(width: 44, height: 44).charcoalButton()
                        }.buttonStyle(.plain).accessibilityLabel("Friends")
                    }
                    VStack(spacing: 16) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Current streak").font(.subheadline).foregroundStyle(.secondary)
                                Text("\(streak) " + (streak == 1 ? "day" : "days"))
                                    .font(Style.heading(37)).foregroundStyle(Style.mint).lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            Spacer()
                            Button { badge = ShareBadge(kind: "Focus streak", value: "\(streak) " + (streak == 1 ? "day" : "days"), date: today) } label: {
                                Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44).charcoalButton()
                            }.buttonStyle(.plain).accessibilityLabel("Share streak").disabled(streak == 0)
                        }
                        FocusGrid(book: book, today: today, day: day) { next in
                            selection = next == today ? nil : next
                            limit = 8
                        }
                    }.plate()

                    HStack(alignment: .firstTextBaseline) {
                        Text(day == today ? "Today" : day.formatted(.dateTime.month(.abbreviated).day().year()))
                            .font(Style.heading(28))
                        Spacer()
                        if let seconds = book.totals[day] {
                            Text(DayBook.duration(seconds)).font(.headline).foregroundStyle(Style.mint)
                        }
                    }.padding(.top, 6)
                    if entries.isEmpty {
                        Text("No sessions this day").foregroundStyle(.secondary).font(.subheadline)
                    }
                    ForEach(Array(entries.prefix(limit))) { entry in
                        let value = DayBook.duration(entry.seconds)
                        Button {
                            badge = ShareBadge(kind: entry.live ? "Focus in progress" : "Focus session",
                                               value: value, date: day)
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: entry.live ? "circle.fill" : "hourglass")
                                    .foregroundStyle(Style.mint).font(.subheadline).frame(width: 22)
                                Text(value).font(.title3.weight(.medium)).monospacedDigit()
                                if entry.live { Text("In progress").font(.caption).foregroundStyle(.secondary) }
                                Spacer()
                                Image(systemName: "square.and.arrow.up").foregroundStyle(.secondary)
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("Share session, \(value)")
                            .accessibilityIdentifier("share.session")
                        Divider()
                    }
                    if entries.count > limit {
                        Button("Show more (\(entries.count - limit))") { limit += 16 }
                            .foregroundStyle(Style.mint).frame(minHeight: 44)
                    }
                }.padding(.horizontal, 18).padding(.bottom, 28)
            }
            .sheet(isPresented: $friends) { FriendsView(streak: streak).sheetStyle() }
        }
        .sheet(item: $badge) { item in BadgeSheet(badge: item).sheetStyle() }
        .onChange(of: Friends.shared.present) { _, show in
            if show { friends = true; Friends.shared.present = false }
        }
        .onAppear {
            if Friends.shared.present { friends = true; Friends.shared.present = false }
        }
    }
}

private struct FocusGrid: View {
    let book: DayBook
    let today, day: Date
    let select: (Date) -> Void
    private let weeks = 13
    private var first: Date { min(book.totals.keys.min() ?? today, today) }
    private var start: Date {
        let week = book.calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let distance = max(0, book.calendar.dateComponents([.day], from: day, to: week).day ?? 0)
        let page = (distance + 6) / 7 / weeks
        return book.offset(week, by: -7 * (weeks - 1 + weeks * page))
    }

    var body: some View {
        let start = start
        let end = book.offset(start, by: weeks * 7 - 1)
        VStack(spacing: 8) {
            HStack(spacing: 5) {
                Button { select(max(first, book.offset(day, by: -91))) } label: {
                    Image(systemName: "chevron.left").frame(width: 34, height: 44)
                }.disabled(start <= first).accessibilityLabel("Earlier weeks")
                Text(start.formatted(.dateTime.month(.abbreviated)) + " – " +
                     min(end, today).formatted(.dateTime.month(.abbreviated).year()))
                    .font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
                Spacer()
                if day != today {
                    Button("Today") { select(today) }.foregroundStyle(Style.mint).font(.caption.bold())
                }
                Button { select(min(today, book.offset(day, by: 91))) } label: {
                    Image(systemName: "chevron.right").frame(width: 34, height: 44)
                }.disabled(end >= today).accessibilityLabel("Later weeks")
            }.buttonStyle(.plain)
            HStack(spacing: 4) {
                VStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { row in
                        let date = book.offset(start, by: row)
                        Text(row.isMultiple(of: 2) ? date.formatted(.dateTime.weekday(.narrow)) : "")
                            .font(.caption2).foregroundStyle(.secondary)
                            .frame(width: 13).frame(maxHeight: .infinity)
                    }
                }
                ForEach(0..<weeks, id: \.self) { column in
                    VStack(spacing: 4) {
                        ForEach(0..<7, id: \.self) { row in
                            square(book.offset(start, by: 7 * column + row))
                        }
                    }
                }
            }.aspectRatio(2, contentMode: .fit)
            HStack(spacing: 5) {
                Text("Less")
                ForEach([0, 1, 900, 1800, 3600, 7200], id: \.self) { seconds in
                    RoundedRectangle(cornerRadius: 3).fill(color(Double(seconds))).frame(width: 11, height: 11)
                }
                Text("More")
                Spacer()
                Text("\(book.totals.count) active " + (book.totals.count == 1 ? "day" : "days"))
            }.font(.caption2).foregroundStyle(.secondary).padding(.top, 6)
        }
    }

    func color(_ seconds: Double) -> Color {
        if seconds <= 0 { return .white.opacity(0.07) }
        let step = [900,1800,3600,7200].filter { seconds >= Double($0) }.count
        return Style.mint.opacity(0.28 + Double(step) * 0.18)
    }

    func square(_ date: Date) -> some View {
        let amount = book.totals[date] ?? 0
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        return Button { select(date) } label: {
            shape.fill(color(amount))
                .overlay(shape.strokeBorder(date == day ? .white : .clear, lineWidth: 1.5))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).opacity(date > today ? 0 : 1).disabled(date > today)
            .accessibilityHidden(date > today)
            .accessibilityLabel(date.formatted(date: .long, time: .omitted))
            .accessibilityValue(amount > 0 ? DayBook.duration(amount) : "No sessions")
            .accessibilityAddTraits(date == day ? .isSelected : [])
    }
}

private struct ShareBadge: Identifiable {
    let id = UUID()
    let kind, value: String
    let date: Date
    var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Block").font(.system(size: 22, weight: .semibold, design: .serif))
                Spacer()
                Text(date.formatted(.dateTime.month(.abbreviated).day().year())).font(.subheadline)
            }
            Spacer()
            Text(kind.uppercased()).tracking(1.5).font(.caption.weight(.semibold)).foregroundStyle(Style.mint)
            Text(value).font(.system(size: 62, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.5).lineLimit(1)
            Spacer()
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<34, id: \.self) { i in
                    Capsule().fill(Style.mint.opacity(0.3 + 0.7 * Double(i)/33))
                        .frame(height: CGFloat(8 + 20 * pow(sin(Double(i) * 0.27), 2)))
                }
            }
        }.foregroundStyle(.white).padding(26).frame(width: 300, height: 300)
            .background(LinearGradient(colors: [Color(red: 0.12, green: 0.28, blue: 0.26), Style.ink],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

private struct BadgeSheet: View {
    let badge: ShareBadge
    @Environment(\.dismiss) private var dismiss
    @State private var rendered: Image?
    var body: some View {
        VStack(spacing: 22) {
            badge.card.clipShape(RoundedRectangle(cornerRadius: 28))
            if let rendered {
                ShareLink(item: rendered, preview: SharePreview("Block", image: rendered)) {
                    Label("Share badge", systemImage: "square.and.arrow.up")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(.black).background(.white, in: Capsule())
                }.buttonStyle(.plain)
            } else { Text("Couldn’t render badge.").foregroundStyle(.secondary) }
            Button("Done") { dismiss() }.foregroundStyle(.secondary)
        }.padding(20).presentationDetents([.height(515), .large])
            .onAppear {
                let renderer = ImageRenderer(content: badge.card)
                renderer.scale = 4
                rendered = renderer.uiImage.map { Image(uiImage: $0) }
            }
    }
}
