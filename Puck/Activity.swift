import SwiftUI

struct Activity: View {
    @Environment(Model.self) private var model
    @State private var selection: Date?
    @State private var limit = 8
    @State private var badge: ShareBadge?
    @State private var highlights = false
    #if DEBUG
    @AppStorage("previewActivity20") private var preview = ActivitySample.defaultPreview
    #endif
    @State private var sample: ActivitySample?
    @Environment(\.calendar) private var calendar

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 15)) { tick in
            let book = sample?.book ?? model.book.including(model.data.started, now: tick.date)
            let today = calendar.startOfDay(for: tick.date)
            let day = selection.map { min(today, calendar.startOfDay(for: $0)) } ?? today
            let streak = book.streak(now: tick.date)
            let entries = book.sessions[day] ?? []
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    Heading("Metrics")
                    VStack(spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Label { Text("Current streak") } icon: { Text("🔥") }
                                    .font(.subheadline.weight(.medium)).foregroundStyle(Color(red:1,green:0.79,blue:0.55))
                                Text("\(streak) " + (streak == 1 ? "day" : "days"))
                                    .font(Style.heading(40)).foregroundStyle(.white).lineLimit(1)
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
                        }.id(sample != nil)
                        Divider().padding(.top, 6)
                        Button { highlights = true } label: {
                            HighlightsRow(week: FocusWeek(book: book, containing: today))
                        }.buttonStyle(.plain).accessibilityLabel("Highlights")
                            .accessibilityHint("Weekly recaps, personal records and milestones")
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
        #if DEBUG
        .onChange(of: preview, initial: true) { _, active in
            selection = nil
            limit = 8
            sample = active ? ActivitySample(now: Date(), calendar: calendar) : nil
        }
        #endif
        .sheet(isPresented: $highlights) {
            Highlights(sample: sample).sheetStyle()
        }
        .sheet(item: $badge) { item in BadgeSheet(badge: item, sample: sample != nil).sheetStyle() }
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
        return -max(0, (days + span - 1) / span)
    }

    private func move(to index: Int) {
        withAnimation(reduced ? nil : .snappy) { page = index }
        if index == 0 { select(today) }
    }

    var body: some View {
        let index = page ?? 0
        let start = book.offset(latestStart, by: index * span)
        let end = book.offset(start, by: span - 1)
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                Text(range(start, min(end, today))).font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                if day != today || index != 0 {
                    Button("Today") { move(to: 0) }.foregroundStyle(Style.mint).font(.footnote.weight(.semibold))
                        .frame(minHeight: 44)
                }
                if oldest < 0 {
                    Button { move(to: index - 1) } label: {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    }.disabled(index <= oldest).accessibilityLabel("Earlier weeks")
                    Button { move(to: index + 1) } label: {
                        Image(systemName: "chevron.right").frame(width: 44, height: 44)
                    }.disabled(index >= 0).accessibilityLabel("Later weeks")
                }
            }.font(.footnote.bold()).buttonStyle(.plain).frame(minHeight: 44)
                .padding(.trailing, oldest < 0 ? -12 : 0)
            Color.clear.aspectRatio(2, contentMode: .fit).overlay {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(oldest...0, id: \.self) { number in
                            grid(start: book.offset(latestStart, by: number * span))
                                .containerRelativeFrame(.horizontal).id(number)
                        }
                    }.scrollTargetLayout()
                }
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
            }
        }
    }

    private func range(_ start: Date, _ end: Date) -> String {
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        if book.calendar.isDate(start, equalTo: end, toGranularity: .year) {
            return start.formatted(style) + " – " + end.formatted(style.year())
        }
        return start.formatted(style.year()) + " – " + end.formatted(style.year())
    }

    private func grid(start: Date) -> some View {
        ActivityMatrix(columns: weeks) { offset in
            square(book.offset(start, by: offset))
        }
    }

    func square(_ date: Date) -> some View {
        let amount = book.totals[date] ?? 0
        return Button { select(date) } label: {
            DayTile(seconds: amount, selected: date == day)
        }.buttonStyle(.plain).opacity(date > today ? 0 : 1).disabled(date > today)
            .accessibilityHidden(date > today)
            .accessibilityLabel(date.formatted(date: .long, time: .omitted))
            .accessibilityValue(amount > 0 ? DayBook.duration(amount) : "No sessions")
            .accessibilityAddTraits(date == day ? .isSelected : [])
    }
}

// Both profiles and Activity use the same weekly rhythm and intensity scale.
struct ActivityMatrix<Cell: View>: View {
    let columns: Int
    @ViewBuilder var cell: (Int) -> Cell

    var body: some View {
        HStack(spacing: 4) {
            VStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { row in
                    Text(["S","M","T","W","T","F","S"][row])
                        .accessibilityLabel(Calendar.current.weekdaySymbols[row])
                        .font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }.frame(maxWidth: .infinity)
            ForEach(0..<columns, id: \.self) { column in
                VStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { row in
                        cell(column * 7 + row)
                    }
                }.frame(maxWidth: .infinity)
            }
        }
    }
}

struct DayTile: View {
    let seconds: TimeInterval
    let selected: Bool
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4.5, style: .continuous)
        shape.fill(focusColor(seconds))
            .overlay {
                if selected {
                    shape.strokeBorder(Style.ink, lineWidth: 3)
                    shape.strokeBorder(.white, lineWidth: 1.5)
                }
            }.contentShape(Rectangle())
    }
}

struct ShareBadge: Identifiable {
    let id = UUID()
    let kind, value: String
    let date: Date
    var week: FocusWeek?
    var medal: MedalTrack?
    var medalTier: Int = 0

    @ViewBuilder var card: some View {
        if let week {
            WeeklyCard(week: week, today: date)
        } else if let medal {
            MedalCard(track: medal, tier: medalTier, value: value, date: date)
        } else {
            original
        }
    }

    private var original: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Puck").font(.system(size: 22, weight: .semibold, design: .serif))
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
    var sample = false
    @Environment(\.dismiss) private var dismiss
    @State private var rendered: UIImage?
    @State private var failed = false
    private var artwork: some View {
        VStack(spacing: 0) {
            badge.card.dynamicTypeSize(.large)
            if sample {
                Text("Sample preview").font(.caption.weight(.medium)).foregroundStyle(Style.mint)
                    .frame(width: 300, height: 28).background(Style.ink)
            }
        }.environment(\.colorScheme, .dark)
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                artwork.clipShape(RoundedRectangle(cornerRadius: 28))
                if let rendered {
                    ShareActions(text: (sample ? "Sample · " : "") + "Puck · \(badge.kind) · \(badge.value)", image: rendered)
                } else if failed {
                    Text("Couldn’t render badge.").foregroundStyle(.secondary)
                } else { ProgressView() }
                Button("Done") { dismiss() }.foregroundStyle(.secondary)
            }.padding(18)
        }.presentationDetents([.height(535), .large])
            .onAppear {
                let renderer = ImageRenderer(content: artwork)
                renderer.scale = 4
                rendered = renderer.uiImage
                failed = rendered == nil
            }
    }
}

func focusColor(_ seconds: Double) -> Color {
    switch seconds {
    case ...0: return .white.opacity(0.065)
    case ..<900: return Color(red: 0.18, green: 0.32, blue: 0.31)
    case ..<1800: return Color(red: 0.18, green: 0.45, blue: 0.41)
    case ..<3600: return Color(red: 0.23, green: 0.61, blue: 0.53)
    case ..<7200: return Color(red: 0.39, green: 0.78, blue: 0.66)
    default: return Style.mint
    }
}
