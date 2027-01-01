import SwiftUI

extension MedalTrack {
    var tint: Color {
        switch self {
        case .hours: Style.mint
        case .streak: Color(red: 1, green: 0.74, blue: 0.47)
        case .sessions: Color(red: 0.75, green: 0.74, blue: 1)
        }
    }
    var icon: String {
        switch self {
        case .hours: "hourglass"
        case .streak: "flame.fill"
        case .sessions: "square.stack.3d.up.fill"
        }
    }
}

private struct MedalEdge: Shape {
    let teeth: Int
    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        var path = Path()
        for step in 0..<240 {
            let angle = Double(step) * .pi / 120
            let r = radius * (0.97 + 0.03 * cos(angle * Double(teeth)))
            let point = CGPoint(x: rect.midX + r * cos(angle), y: rect.midY + r * sin(angle))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

struct Medal: View {
    let track: MedalTrack
    let tier: Int
    private var earned: Bool { tier > 0 }
    private var color: Color { earned ? track.tint : Color(white: 0.52) }
    var body: some View {
        GeometryReader { frame in
            let side = min(frame.size.width, frame.size.height)
            let finish = LinearGradient(colors: [color, .white.opacity(0.93), color, color.opacity(0.55), color],
                                        startPoint: .topLeading, endPoint: .bottomTrailing)
            ZStack {
                MedalEdge(teeth: 8 + tier * 2).fill(finish)
                    .overlay(MedalEdge(teeth: 8 + tier * 2).stroke(.white.opacity(0.36), lineWidth: side * 0.008))
                Circle().fill(Style.ink).padding(side * 0.09)
                Circle().fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0.03)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Circle().strokeBorder(finish, lineWidth: side * 0.012))
                    .padding(side * 0.115)
                Circle().strokeBorder(color.opacity(0.62), style: StrokeStyle(lineWidth: side * 0.036,
                    dash: [side * 0.009, side * 0.057])).padding(side * 0.16)
                if tier >= 4 {
                    ForEach(0..<12, id: \.self) { ray in
                        Capsule().fill(color.opacity(0.38))
                            .frame(width: side * 0.014, height: side * 0.065)
                            .offset(y: -side * 0.265)
                            .rotationEffect(.degrees(Double(ray) * 30))
                    }
                }
                VStack(spacing: side * 0.025) {
                    Image(systemName: track.icon).font(.system(size: side * (earned ? 0.25 : 0.31), weight: .semibold))
                    if earned {
                        HStack(spacing: side * 0.012) {
                            ForEach(0..<min(3, (tier + 2) / 3), id: \.self) { _ in
                                Image(systemName: "star.fill").font(.system(size: side * 0.082))
                            }
                        }
                    }
                }.foregroundStyle(finish).shadow(color: .black.opacity(0.32), radius: 1, y: 2)
                if tier >= 7 {
                    Circle().stroke(finish, lineWidth: side * 0.022).padding(side * 0.055)
                }
            }.opacity(earned ? 1 : 0.52)
        }.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}

struct MedalDetail: View {
    let progress: MedalProgress
    @Environment(\.dismiss) private var dismiss
    private var track: MedalTrack { progress.track }
    private var total: String {
        if track == .hours {
            return progress.value == 0 ? "0m" : DayBook.duration(progress.value * 3600)
        }
        if track == .streak && progress.value == 1 { return "1 day" }
        return track.title(Int(progress.value))
    }

    var body: some View {
        VStack(spacing: 12) {
            PanelHeader(title: track.rawValue, simple: true) { dismiss() }
            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    MedalOrbit(progress: progress).frame(width: 208, height: 208)
                        .modifier(CardMotion(radius: 104))
                    VStack(spacing: 6) {
                        Text(total).font(Style.heading(36))
                        Text(track == .streak ? "Longest streak" : "All time").font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let next = progress.next {
                        Label("Next at " + track.title(next), systemImage: "flag.fill")
                            .font(.subheadline.weight(.medium)).foregroundStyle(track.tint)
                            .padding(.horizontal, 15).padding(.vertical, 9)
                            .background(track.tint.opacity(0.09), in: Capsule())
                    } else {
                        Label("All milestones earned", systemImage: "checkmark.seal.fill").foregroundStyle(track.tint)
                    }
                    VStack(spacing: 0) {
                        ForEach(track.targets, id: \.self) { target in
                            if let date = progress.earned[target] {
                                HStack(spacing: 12) {
                                    Medal(track: track, tier: track.tier(for: target)).frame(width: 37, height: 37)
                                    Text(track.title(target)).font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text(date.formatted(.dateTime.month(.abbreviated).day().year())).font(.caption)
                                        .foregroundStyle(.secondary)
                                }.frame(minHeight: 52)
                            } else {
                                HStack(spacing: 12) {
                                    Image(systemName: "lock.fill").font(.footnote).frame(width: 37)
                                    Text(track.title(target)).font(.subheadline.weight(.medium))
                                    Spacer()
                                }.foregroundStyle(.secondary).frame(minHeight: 52)
                            }
                            if target != track.targets.last { Divider() }
                        }
                    }
                }.padding(.vertical, 10)
            }
        }.padding(.horizontal, 20).presentationDetents([.large])
    }
}

struct MedalCard: View {
    let track: MedalTrack
    let tier: Int
    let value: String
    let date: Date

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Puck").font(Style.heading(26))
                Spacer()
                Text(date.formatted(.dateTime.month(.abbreviated).day().year())).font(.caption)
            }
            Spacer()
            Medal(track: track, tier: tier).frame(width: 118, height: 118)
            Spacer()
            Text(track.rawValue.uppercased()).tracking(1.6).font(.caption2.bold()).foregroundStyle(track.tint)
            Text(value).font(Style.heading(38)).lineLimit(1).minimumScaleFactor(0.6)
        }.foregroundStyle(.white).padding(24).frame(width: 300, height: 300).background(
            RadialGradient(colors: [track.tint.opacity(0.21), .clear], center: .center, startRadius: 0, endRadius: 185)
                .background(Style.ink))
    }
}

// The dial shows the current total as a fraction of the next target.
// The coin inside keeps the highest level that has already been earned.
private struct MedalOrbit: View {
    let progress: MedalProgress
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var filled = false

    var body: some View {
        let track = progress.track
        let ratio = (filled || reduced) ? progress.fraction : 0
        ZStack {
            Circle().fill(RadialGradient(colors: [track.tint.opacity(0.22), .clear],
                                         center: .center, startRadius: 36, endRadius: 102))
            ForEach(0...60, id: \.self) { index in
                let major = index.isMultiple(of: 5)
                Capsule().fill(track.tint)
                    .frame(width: major ? 3 : 2, height: major ? 15 : 8)
                    .opacity(ratio > 0 && Double(index) <= ratio * 60 ? 1 : 0.16)
                    .offset(y: -94)
                    .rotationEffect(.degrees(-145 + Double(index) * 290 / 60))
                    .animation(reduced ? nil : .easeOut(duration: 0.16).delay(0.011 * Double(index)), value: filled)
            }
            Circle().fill(.white).frame(width: 8, height: 8)
                .shadow(color: track.tint, radius: 4).shadow(color: track.tint, radius: 8)
                .offset(y: -79).rotationEffect(.degrees(-145 + ratio * 290))
                .animation(reduced ? nil : .easeOut(duration: 0.75), value: filled)
            Medal(track: track, tier: progress.earned.count).frame(width: 132, height: 132)
            Text("\(Int(progress.fraction * 100))%").font(.caption.weight(.semibold)).monospacedDigit()
                .foregroundStyle(track.tint).offset(y: 89)
        }.onAppear { filled = true }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(track.rawValue + " milestone progress")
            .accessibilityValue("\(Int(progress.fraction * 100)) percent")
    }
}
