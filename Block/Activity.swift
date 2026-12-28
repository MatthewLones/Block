import SwiftUI

struct Activity: View {
    @Environment(Model.self) private var model
    @State private var selection: Date?
    @State private var limit = 8
    @State private var badge: ShareBadge?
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
                        ProfileButton()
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
        }
        .sheet(item: $badge) { item in BadgeSheet(badge: item).sheetStyle() }
    }
}

private struct FocusGrid: View {
    let book: DayBook
    let today, day: Date
    let select: (Date) -> Void
    private let weeks = 13
    @State private var page: Int? = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var span: Int { weeks * 7 }
    // Always align the first row with Sunday regardless of the region's first weekday.
    private var latestStart: Date {
        book.offset(today, by: 1 - book.calendar.component(.weekday, from: today) - 7 * (weeks - 1))
    }
    private var oldest: Int {
        let first = book.totals.keys.min() ?? today
        let days = book.calendar.dateComponents([.day], from: first, to: latestStart).day ?? 0
        return -max(3, (days + span - 1) / span)
    }

    private func move(to index: Int) {
        withAnimation(reduced ? nil : .snappy) { page = index }
        if index == 0 { select(today) }
    }

    var body: some View {
        let index = page ?? 0
        let start = book.offset(latestStart, by: index * span)
        let end = book.offset(start, by: span - 1)
        VStack(spacing: 8) {
            HStack(spacing: 5) {
                Button { move(to: index - 1) } label: {
                    Image(systemName: "chevron.left").frame(width: 34, height: 44)
                }.disabled(index <= oldest).accessibilityLabel("Earlier weeks")
                Text(start.formatted(.dateTime.month(.abbreviated).day()) + " – " +
                     min(end, today).formatted(.dateTime.month(.abbreviated).day().year()))
                    .font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.72)
                Spacer(minLength: 0)
                if day != today || index != 0 {
                    Button("Today") { move(to: 0) }.foregroundStyle(Style.mint).font(.caption.bold())
                }
                Button { move(to: index + 1) } label: {
                    Image(systemName: "chevron.right").frame(width: 34, height: 44)
                }.disabled(index >= 0).accessibilityLabel("Later weeks")
            }.buttonStyle(.plain)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(oldest...0, id: \.self) { number in
                        grid(start: book.offset(latestStart, by: number * span))
                            .containerRelativeFrame(.horizontal).id(number)
                    }
                }.scrollTargetLayout()
            }
            .frame(height: 150)
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
            .defaultScrollAnchor(.trailing)
            .scrollPosition(id: $page, anchor: .center)
            .onChange(of: page) { _, value in
                guard let value else { return }
                let first = book.offset(latestStart, by: value * span)
                let last = book.offset(first, by: span - 1)
                let recent = book.totals.keys.filter { $0 >= first && $0 <= last }.max()
                select(value == 0 ? today : recent ?? last)
            }
            .onChange(of: latestStart) { _, _ in move(to: 0) }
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

    private func grid(start: Date) -> some View {
        HStack(spacing: 3) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(0..<7, id: \.self) { row in
                    Text(["S","M","T","W","T","F","S"][row])
                        .accessibilityLabel(book.offset(start, by: row).formatted(.dateTime.weekday(.wide)))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxHeight: .infinity)
                }
            }.frame(width: 15, alignment: .leading)
            ForEach(0..<weeks, id: \.self) { column in
                VStack(spacing: 3) {
                    ForEach(0..<7, id: \.self) { row in
                        square(book.offset(start, by: 7 * column + row))
                    }
                }
            }
        }.frame(height: 150)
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

struct ShareBadge: Identifiable {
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

struct BadgeSheet: View {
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
