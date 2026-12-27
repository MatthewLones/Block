import SwiftUI

#if DEBUG
enum RingPreview {
    static let key = "previewRingsBuild4"
    static let enabledByDefault = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String == "6"
}
#endif

struct HourDial: View {
    let elapsed: TimeInterval
    var period: TimeInterval = 3600
    var body: some View {
        let laps = max(0, elapsed) / period
        let complete = min(4, Int(laps))
        let fraction = laps - floor(laps)
        let angle = Angle.degrees(360 * fraction)
        ZStack {
            ForEach(0..<complete, id: \.self) { i in
                let diameter = CGFloat(232 - i * 8)
                Circle().stroke(Style.mint.opacity(0.5 - 0.08 * Double(i)), lineWidth: 2)
                    .frame(width: diameter, height: diameter)
            }
            Circle().stroke(Style.mint.opacity(0.12), lineWidth: 4)
            Circle().trim(from: 0, to: fraction)
                .stroke(Style.mint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Circle().fill(.white).frame(width: 7, height: 7)
                .shadow(color: Style.mint, radius: 5)
                .offset(y: -123).rotationEffect(angle)
        }.frame(width: 246, height: 246)
    }
}

struct BlockFace: View {
    var start: Date? = nil
    var home = false
    var size: CGFloat
    var symbol: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @AppStorage("haptics") private var haptics = true
    @Environment(Model.self) private var model
    #if DEBUG
    @AppStorage(RingPreview.key) private var fastRings = RingPreview.enabledByDefault
    #else
    private let fastRings = false
    #endif
    private var playable: UUID? {
        guard home, phase != .background, model.page == .home else { return nil }
        return model.turn
    }
    @State private var motionStart: Date?
    @State private var contact = 0
    @State private var click = 0
    private let duration: TimeInterval = 0.96
    private var active: Bool { start != nil }

    var body: some View {
        ZStack {
            RadialGradient(colors: [Style.mint.opacity(active ? 0.21 : 0.115), .clear],
                           center: .center, startRadius: 0, endRadius: 154)
            ZStack {
                ForEach(0..<60, id: \.self) { index in
                    Capsule().fill(Style.mint.opacity(index % 5 == 0 ? 0.58 : 0.22))
                        .frame(width: index % 5 == 0 ? 1.5 : 1, height: index % 5 == 0 ? 9 : 4)
                        .offset(y: -135).rotationEffect(.degrees(Double(index) * 6))
                }
            }
            .compositingGroup()
            .blur(radius: active ? 0 : 1.8)
            .opacity(active ? 1 : 0.55)
            .animation(reduced ? nil : .easeInOut(duration: 0.32), value: active)
            if let start {
                TimelineView(.periodic(from: start, by: fastRings && !reduced ? 1.0 / 30 : 1)) { tick in
                    HourDial(elapsed: tick.date.timeIntervalSince(start), period: fastRings ? 10 : 3600)
                }
            }
            if let symbol {
                Image(systemName: symbol).font(.system(size: 70, weight: .medium))
                    .foregroundStyle(LinearGradient(colors: [.white, Style.mint], startPoint: .top, endPoint: .bottom))
            } else {
                Group {
                    if let motionStart, !reduced {
                        TimelineView(.animation) { tick in
                            TurningBlock(locked: active, progress: tick.date.timeIntervalSince(motionStart) / duration)
                        }
                    } else {
                        TurningBlock(locked: active, progress: 1)
                    }
                }
                    .frame(width: 208, height: 208)
                    .shadow(color: .black.opacity(0.42), radius: 16, y: 16)
            }
        }.frame(width: 320, height: 320)
            .scaleEffect(size / 320).frame(width: size, height: size)
            .accessibilityHidden(true)
            // Begin on the accepted scan, even while the system sheet is
            // finishing. Replaying changes only the dial, never the session.
            .task(id: playable) { [event = playable] in
                guard let event else { motionStart = nil; return }
                motionStart = Date()
                let hit = reduced ? 120 : (active ? 720 : 72)
                do {
                    if hit > 0 { try await Task.sleep(for: .milliseconds(hit)) }
                    guard !Task.isCancelled, model.turn == event else { return }
                    contact += 1
                    try await Task.sleep(for: .milliseconds(120))
                    guard !Task.isCancelled, model.turn == event else { return }
                    click += 1
                    if !reduced { try await Task.sleep(for: .milliseconds(960 - hit - 120)) }
                    guard !Task.isCancelled, model.turn == event else { return }
                    motionStart = nil
                    model.consume(event)
                } catch { return }
            }
            .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: contact) { _, _ in haptics }
            .sensoryFeedback(.impact(flexibility: .rigid, intensity: 0.58), trigger: click) { _, _ in haptics }
    }
}

/// Orthographic projection. Both halves roll about the horizontal axis
/// through their centres. The inset and the base travel with each solid.
private struct TurningBlock: View {
    let locked: Bool
    let progress: Double

    var body: some View {
        Canvas { context, _ in
            let t = min(1, max(0, progress))
            let u = min(1, max(0, locked ? t / 0.72 : (t - 0.09) / 0.89))
            let spin = u * u * (3 - 2 * u)
            let rotation = (locked ? -1.0 : 1.0) * 2 * .pi * spin
            let c = cos(rotation), s = sin(rotation)
            let lift = sin(.pi * u)
            let close = min(1, max(0, (t - 0.55) / 0.20))
            let release = min(1, max(0, (t - 0.075) / 0.19))
            let gap = locked ? 1 - close * close : 1 - pow(1 - release, 3)
            let bounce = sin(.pi * max(0, t - 0.75) * 4)
            let separation = 15 + 12 * gap + 5 * lift
            let scale = 1 - 0.08 * lift - 0.03 * bounce
            let center = 106 - 8 * lift + 3 * bounce
            for sign in [-1.0, 1.0] {
                func point(_ a: Double, _ b: Double, _ h: Double) -> CGPoint {
                    let lateral = a + sign * separation
                    let depth = c * b - s * h
                    let height = s * b + c * h
                    return CGPoint(x: 104 + scale * (lateral - depth),
                                   y: center + scale * (0.55 * (lateral + depth) - height))
                }
                let a = 15.0
                let b = c + 1.1 * s > 0 ? 34.0 : -34.0
                let h = 1.1 * c - s > 0 ? 32.0 : -32.0
                let near = point(a,b,h), far = point(-a,-b,h)
                let p = point(-a,b,h), q = point(a,-b,h)
                let bottom = point(a,b,-h), left = point(-a,b,-h), right = point(a,-b,-h)
                let outline = Self.rounded([far,p,left,bottom,right,q], radius: 15 * scale)
                var layer = context
                layer.clip(to: outline)
                let bounds = outline.boundingRect
                let mid = bounds.midX
                let edge = min(0.82, max(0.18, (near.x - bounds.minX) / bounds.width))
                let leftColor = Color(red: 0.64, green: 0.95, blue: 0.84)
                let rightColor = sign < 0 ? Color(red: 0.1, green: 0.30, blue: 0.31) :
                    Color(red: 0.19, green: 0.58, blue: 0.53)
                let wall = Gradient(stops: [
                    .init(color: leftColor, location: edge - 0.12),
                    .init(color: rightColor, location: edge + 0.14)
                ])
                layer.fill(outline, with: .linearGradient(wall,
                    startPoint: CGPoint(x: bounds.minX, y: center),
                    endPoint: CGPoint(x: bounds.maxX, y: center)))
                let shade = Gradient(colors: [
                    Color(red: 0.91, green: 1, blue: 0.97).opacity(0.52),
                    Color(red: 0.91, green: 1, blue: 0.97).opacity(0.12),
                    Color(red: 0, green: 0.24, blue: 0.24).opacity(0.25)
                ])
                layer.fill(outline, with: .linearGradient(shade,
                    startPoint: CGPoint(x: mid, y: bounds.minY),
                    endPoint: CGPoint(x: mid, y: bounds.maxY)))
                func highlight(_ corners: [CGPoint], strength: Double, lid: Bool) {
                    guard strength > 0.001 else { return }
                    let cap = Self.rounded(corners, radius: 15 * scale)
                    var face = layer
                    face.opacity = strength
                    if lid {
                        let lip = corners.map { CGPoint(x: $0.x, y: $0.y + 2.6 * scale) }
                        face.fill(Self.rounded(lip, radius: 15 * scale), with: .color(Style.mint))
                    }
                    let colors: [Color] = lid ? [.white, Color(red: 0.86, green: 1, blue: 0.93), Style.mint] :
                        [Style.mint, Color(red: 0.53, green: 0.89, blue: 0.79)]
                    face.fill(cap, with: .linearGradient(Gradient(colors: colors),
                        startPoint: CGPoint(x: bounds.minX, y: cap.boundingRect.minY),
                        endPoint: CGPoint(x: bounds.maxX, y: cap.boundingRect.maxY)))
                    face.stroke(cap, with: .color(.white.opacity(0.45)), lineWidth: 0.65)
                }
                highlight([far,p,near,q], strength: max(0, h*c/32), lid: h > 0)
                highlight([p,near,bottom,left], strength: max(0, b*s/34), lid: false)
            }
        }
    }

    private static func rounded(_ points: [CGPoint], radius: CGFloat) -> Path {
        var path = Path()
        for i in points.indices {
            let here = points[i]
            func toward(_ index: Int) -> CGPoint {
                let pt = points[(index + points.count) % points.count]
                let dx = pt.x - here.x, dy = pt.y - here.y
                let k = min(0.49, radius / max(0.001, hypot(dx,dy)))
                return CGPoint(x: here.x + k * dx, y: here.y + k * dy)
            }
            if i == 0 { path.move(to: toward(i-1)) } else { path.addLine(to: toward(i-1)) }
            path.addQuadCurve(to: toward(i+1), control: here)
        }
        path.closeSubpath()
        return path
    }
}
