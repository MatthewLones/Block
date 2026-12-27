import SwiftUI

#if DEBUG
enum RingPreview {
    static let key = "previewRingsBuild4"
    static let enabledByDefault = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String == "4"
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
    private var playable: Model.Turn? {
        guard home, phase == .active, model.page == .home else { return nil }
        return model.readyTurn
    }
    @State private var progress = 1.0
    @State private var catchTick = 0
    @State private var detent = 0
    @State private var landing = 0
    @State private var release = 0
    private var active: Bool { start != nil }

    var body: some View {
        ZStack {
            RadialGradient(colors: [Style.mint.opacity(active ? 0.21 : 0.115), .clear],
                           center: .center, startRadius: 0, endRadius: 154)
            ForEach(0..<60, id: \.self) { index in
                Capsule().fill(Style.mint.opacity(index % 5 == 0 ? 0.58 : 0.22))
                    .frame(width: index % 5 == 0 ? 1.5 : 1, height: index % 5 == 0 ? 9 : 4)
                    .offset(y: -135).rotationEffect(.degrees(Double(index) * 6))
            }
            if let start {
                TimelineView(.periodic(from: start, by: fastRings && !reduced ? 1.0 / 30 : 1)) { tick in
                    HourDial(elapsed: tick.date.timeIntervalSince(start), period: fastRings ? 10 : 3600)
                }
            }
            if let symbol {
                Image(systemName: symbol).font(.system(size: 70, weight: .medium))
                    .foregroundStyle(LinearGradient(colors: [.white, Style.mint], startPoint: .top, endPoint: .bottom))
            } else {
                TurningBlock(locked: active, progress: progress)
                    .frame(width: 208, height: 208)
                    .shadow(color: .black.opacity(0.42), radius: 16, y: 16)
            }
        }.frame(width: 320, height: 320)
            .scaleEffect(size / 320).frame(width: size, height: size)
            .accessibilityHidden(true)
            // If the NFC sheet makes the scene inactive, keep the event in
            // the model. Returning to the foreground restarts this task.
            .task(id: playable) { [event = playable] in
                guard let event else { progress = 1; return }
                do {
                    progress = reduced ? 1 : 0
                    if event.replay {
                        try await Task.sleep(for: .milliseconds(50))
                    } else {
                        #if targetEnvironment(simulator)
                        try await Task.sleep(for: .milliseconds(280))
                        #else
                        // Invalidation is not a dismissal callback. Allow the
                        // success checkmark to clear even if iOS stays active.
                        let earliest = event.requested.advanced(by: .milliseconds(2000))
                        try await Task.sleep(until: max(earliest, .now.advanced(by: .milliseconds(250))),
                                             clock: .continuous)
                        #endif
                    }
                    guard !Task.isCancelled, playable == event else { return }
                    let locking = active
                    if !reduced {
                        let duration = locking ? 1250 : 1150
                        withAnimation(.linear(duration: Double(duration) / 1000)) { progress = 1 }
                        catchTick += 1
                        try await Task.sleep(for: .milliseconds(duration * 2 / 5))
                        if locking { detent += 1 }
                        try await Task.sleep(for: .milliseconds(duration * 2 / 5))
                    }
                    guard !Task.isCancelled, playable == event else { return }
                    if locking { landing += 1 } else { release += 1 }
                    model.consume(event)
                } catch { return }
            }
            .sensoryFeedback(.impact(flexibility: .rigid, intensity: 0.72), trigger: catchTick) { _, _ in haptics }
            .sensoryFeedback(.selection, trigger: detent) { _, _ in haptics }
            .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: landing) { _, _ in haptics }
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 1), trigger: release) { _, _ in haptics }
    }
}

/// Orthographic projection of two solid bars. Depth order, lighting and
/// exposed faces change throughout the turn, including the edges at 90°.
private struct TurningBlock: View, Animatable {
    let locked: Bool
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            let t = min(1, max(0, progress))
            let u = min(1, t / 0.8)
            let spin = u * u * (3 - 2 * u)
            let rotation = (locked ? 1.0 : -1.0) * 2 * .pi * spin
            let angle = Double.pi / 4 + rotation
            // A single moving reflection makes a full revolution legible
            // even though the two bars are symmetric every half turn.
            if u > 0 && u < 1 {
                for i in 0..<18 {
                    let step = Double(i)
                    let theta = rotation - (locked ? 1 : -1) * step * 0.027
                    let r = 3.6 - 0.15 * step
                    let rect = CGRect(x: 104 + 98 * sin(theta) - r,
                                      y: 104 - 98 * cos(theta) - r, width: 2*r, height: 2*r)
                    let opacity = min(1, 9 * min(u, 1 - u)) * (1 - step / 18)
                    context.fill(Path(ellipseIn: rect), with: .color(Style.mint.opacity(opacity)))
                }
            }
            let lift = sin(.pi * u)
            let bounce = sin(.pi * max(0, t - 0.8) * 5)
            let open = locked ? min(1, (1 - u) * 3) : min(1, u * 4)
            let separation = 20 + 7 * open + 5 * lift
            let scale = 1 - 0.13 * lift - 0.035 * bounce
            let x = cos(angle) * sqrt(2.0) * scale
            let y = sin(angle) * sqrt(2.0) * scale
            let center = 106 - 9 * lift + 3 * bounce
            for sign in y > 0 ? [-1.0, 1.0] : [1.0, -1.0] {
                let offset = sign * separation
                func point(_ a: Double, _ b: Double, _ h: Double) -> CGPoint {
                    CGPoint(x: 104 + x * (offset + a) - y * b,
                            y: center + 0.55 * (y * (offset + a) + x * b) - scale * h)
                }
                let a = y > 0 ? 15.0 : -15.0
                let b = x > 0 ? 34.0 : -34.0
                let near = point(a,b,32), far = point(-a,-b,32)
                let p = point(-a,b,32), q = point(a,-b,32)
                let bottom = point(a,b,-32), left = point(-a,b,-32), right = point(a,-b,-32)
                let outline = Self.rounded([far,p,left,bottom,right,q], radius: 15 * scale)
                var layer = context
                layer.clip(to: outline)
                let bounds = outline.boundingRect
                let mid = bounds.midX
                let edge = min(0.82, max(0.18, (near.x - bounds.minX) / bounds.width))
                // Wrap the light across the curved vertical edge. As the block
                // turns face-on, blend out the seam before the next side appears.
                let side = min(1, abs(x * y) * 1.6)
                let back = min(1, max(0, -sign * y))
                let leftColor = Color(red: 0.33 + 0.31 * side, green: 0.79 + 0.16 * side, blue: 0.7 + 0.14 * side)
                let rightColor = Color(red: 0.33 - 0.14 * side - 0.09 * back,
                                       green: 0.79 - 0.21 * side - 0.28 * back,
                                       blue: 0.7 - 0.17 * side - 0.22 * back)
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
                let lid = [far,p,near,q]
                let lip = lid.map { CGPoint(x: $0.x, y: $0.y + 2.6 * scale) }
                let cap = Self.rounded(lid, radius: 15 * scale)
                layer.fill(Self.rounded(lip, radius: 15 * scale),
                           with: .color(Color(red: 0.51, green: 0.86, blue: 0.76)))
                layer.fill(cap, with: .linearGradient(
                    Gradient(colors: [.white, Color(red: 0.86, green: 1, blue: 0.93), Style.mint]),
                    startPoint: CGPoint(x: bounds.minX, y: cap.boundingRect.minY),
                    endPoint: CGPoint(x: bounds.maxX, y: cap.boundingRect.maxY)))
                layer.stroke(cap, with: .color(.white.opacity(0.45)), lineWidth: 0.65)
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
