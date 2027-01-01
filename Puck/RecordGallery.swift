import SwiftUI

struct RecordGallery: View {
    var report: FocusReport?
    var totals: FriendStats?
    private var hasRecords: Bool { report?.longest != nil || (totals?.sessions ?? 0) > 0 }
    @State private var page = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @AppStorage("haptics") private var haptics = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Personal records").font(Style.heading(27)).minimumScaleFactor(0.78)
                Spacer(minLength: 0)
                if hasRecords {
                    HStack(spacing: 0) {
                        arrow(-1, "Previous record")
                        arrow(1, "Next record")
                    }.padding(.trailing, -10)
                }
            }
            if hasRecords {
                TabView(selection: $page) {
                    if let totals {
                        face(.hours, "Longest session", DayBook.duration(Double(totals.longest)), "All time").tag(0)
                        face(.sessions, "Best week", DayBook.duration(Double(totals.bestWeek)), "All time").tag(1)
                        face(.streak, "Longest streak", totals.streak == 1 ? "1 day" : "\(totals.streak) days", "All time").tag(2)
                    } else if let report, let session = report.longest, let week = report.bestWeek, let end = report.runEnd {
                    face(.hours, "Longest session", DayBook.duration(session.end.timeIntervalSince(session.start)),
                         session.start.formatted(.dateTime.month(.wide).day().year())).tag(0)
                    face(.sessions, "Best week", DayBook.duration(week.total), week.datesForRecord).tag(1)
                    face(.streak, "Longest streak", report.longestRun == 1 ? "1 day" : "\(report.longestRun) days",
                         "Reached " + end.formatted(.dateTime.month(.abbreviated).day().year())).tag(2)
                    }
                }.tabViewStyle(.page(indexDisplayMode: .never))
                    .frame(height: type.isAccessibilitySize ? 235 : 160)
                    .sensoryFeedback(.selection, trigger: page) { _, _ in haptics }
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule().fill(.white.opacity(i == page ? 0.85 : 0.2))
                            .frame(width: i == page ? 15 : 5, height: 5)
                    }
                }.frame(maxWidth: .infinity).accessibilityHidden(true)
                    .animation(reduced ? nil : .snappy, value: page)
            } else {
                Text("Finish a session to set your first record.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func arrow(_ step: Int, _ label: String) -> some View {
        Button {
            withAnimation(reduced ? nil : .snappy) { page = (page + step + 3) % 3 }
        } label: {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                .font(.footnote.bold()).frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(label)
    }

    private func face(_ kind: MedalTrack, _ title: String, _ value: String, _ date: String) -> some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 9) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(kind.tint)
                Text(value).font(Style.heading(44)).minimumScaleFactor(0.52).lineLimit(1)
                Text(date).font(.footnote).foregroundStyle(.secondary)
            }.lineLimit(1).minimumScaleFactor(0.68)
            Spacer(minLength: 0)
            if !type.isAccessibilitySize {
                RecordEmblem(kind: kind).frame(width: 90, height: 90)
            }
        }.padding(.horizontal, 20).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinearGradient(colors: [Style.ink, kind.tint.opacity(0.13)],
                                       startPoint: .leading, endPoint: .trailing))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(kind.tint.opacity(0.12)))
            .modifier(CardMotion(radius: 24))
            .accessibilityElement(children: .combine)
    }

    private struct RecordEmblem: View {
        let kind: MedalTrack
        var body: some View {
            ZStack {
                ForEach(0..<36, id: \.self) { i in
                    Capsule().fill(kind.tint.opacity(i.isMultiple(of: 3) ? 0.72 : 0.3))
                        .frame(width: 1.5, height: i.isMultiple(of: 3) ? 8 : 4)
                        .offset(y: -40).rotationEffect(.degrees(Double(i * 10)))
                }
                Image(systemName: kind == .sessions ? "chart.bar.fill" : kind.icon)
                    .font(.system(size: 33, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: [.white, kind.tint, kind.tint.opacity(0.72)],
                                                     startPoint: .top, endPoint: .bottom))
                    .shadow(color: kind.tint.opacity(0.28), radius: 9)
            }.accessibilityHidden(true)
        }
    }
}

private extension FocusWeek {
    var datesForRecord: String {
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return start.formatted(style) + " – " + days[6].formatted(style.year())
    }
}
