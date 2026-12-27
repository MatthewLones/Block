import SwiftUI

struct HourDial: View {
    let elapsed: TimeInterval
    var body: some View {
        let hours = max(0, elapsed) / 3600
        let complete = min(4, Int(hours))
        let fraction = hours - floor(hours)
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
    var turn: Int = 0
    var size: CGFloat
    var symbol: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @AppStorage("haptics") private var haptics = true
    @State private var pending = 0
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
                TimelineView(.periodic(from: start, by: 1)) { tick in
                    HourDial(elapsed: tick.date.timeIntervalSince(start))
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
            // Only a new accepted NFC transition can start a turn. Restoring an
            // active session, changing tabs and failed scans all stay silent.
            .onChange(of: turn) { _, value in
                progress = reduced ? 1 : 0
                pending = value
            }
            .onChange(of: reduced) { _, on in if on { reset() } }
            .onChange(of: phase) { _, next in if next == .background { reset() } }
            .onDisappear { reset() }
            .task(id: pending) {
                guard pending != 0 else { return }
                do {
                    // iOS holds its success sheet over the app after the read.
                    // Enforcement already changed synchronously in Model.finish.
                    #if targetEnvironment(simulator)
                    try await Task.sleep(for: .milliseconds(230))
                    #else
                    try await Task.sleep(for: .milliseconds(1050))
                    #endif
                    guard !Task.isCancelled, phase == .active else { reset(); return }
                    let locking = active
                    if !reduced {
                        let duration = locking ? 900 : 800
                        withAnimation(.linear(duration: Double(duration) / 1000)) { progress = 1 }
                        catchTick += 1
                        try await Task.sleep(for: .milliseconds(duration * 2 / 5))
                        if locking { detent += 1 }
                        try await Task.sleep(for: .milliseconds(duration * 2 / 5))
                    }
                    if locking { landing += 1 } else { release += 1 }
                } catch { return }
            }
            .sensoryFeedback(.impact(flexibility: .rigid, intensity: 0.72), trigger: catchTick) { _, _ in haptics }
            .sensoryFeedback(.selection, trigger: detent) { _, _ in haptics }
            .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: landing) { _, _ in haptics }
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 1), trigger: release) { _, _ in haptics }
    }

    private func reset() {
        pending = 0
        progress = 1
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
            let angle = Double.pi / 4 + (locked ? 1 : -1) * 2 * .pi * spin
            let lift = sin(.pi * u)
            let bounce = sin(.pi * max(0, t - 0.8) * 5)
            let open = locked ? min(1, (1 - u) * 3) : min(1, u * 4)
            let separation = 18.5 + 8.5 * open + 5 * lift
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
                let a = y > 0 ? 13.5 : -13.5
                let b = x > 0 ? 34.0 : -34.0
                let near = point(a,b,35), far = point(-a,-b,35)
                let p = point(-a,b,35), q = point(a,-b,35)
                let bottom = point(a,b,-35), left = point(-a,b,-35), right = point(a,-b,-35)
                var layer = context
                let outline = [far,p,left,bottom,right,q]
                var path = Path()
                for i in outline.indices {
                    let here = outline[i], next = outline[(i+1) % 6], prev = outline[(i+5) % 6]
                    func toward(_ pt: CGPoint) -> CGPoint {
                        let dx = pt.x - here.x, dy = pt.y - here.y
                        let k = min(0.48, 5 / max(0.001, hypot(dx,dy)))
                        return CGPoint(x: here.x + k * dx, y: here.y + k * dy)
                    }
                    if i == 0 { path.move(to: toward(prev)) } else { path.addLine(to: toward(prev)) }
                    path.addQuadCurve(to: toward(next), control: here)
                }
                path.closeSubpath()
                layer.clip(to: path)
                func shade(_ points: [CGPoint], _ colors: [Color]) {
                    var polygon = Path()
                    polygon.addLines(points)
                    polygon.closeSubpath()
                    let bounds = polygon.boundingRect
                    let ink = GraphicsContext.Shading.linearGradient(Gradient(colors: colors),
                        startPoint: CGPoint(x: bounds.midX, y: bounds.minY),
                        endPoint: CGPoint(x: bounds.maxX, y: bounds.maxY))
                    layer.fill(polygon, with: ink)
                    layer.stroke(polygon, with: ink, lineWidth: 0.8)
                }
                // Keep the light fixed on the left as each face turns past the viewer.
                func surface(_ normal: Double) -> [Color] {
                    let k = min(1, max(0, 0.5 - normal * 0.5))
                    return [Color(red: 0.32 + 0.44*k, green: 0.74 + 0.25*k, blue: 0.64 + 0.26*k),
                            Color(red: 0.12 + 0.39*k, green: 0.51 + 0.36*k, blue: 0.46 + 0.32*k),
                            Color(red: 0.06 + 0.22*k, green: 0.34 + 0.34*k, blue: 0.33 + 0.25*k)]
                }
                let inner = [Color(red: 0.08, green: 0.42, blue: 0.39), Color(red: 0.03, green: 0.17, blue: 0.16)]
                shade([p,near,bottom,left], surface(b > 0 ? -y : y))
                shade([near,q,right,bottom], sign * a < 0 ? inner : surface(a > 0 ? x : -x))
                shade([p,near,q,far], [.white, Color(red: 0.82, green: 0.99, blue: 0.92), Style.mint])
                var edge = Path()
                edge.addLines([p,near,q])
                layer.stroke(edge, with: .color(.white.opacity(0.64)), lineWidth: 0.85)
            }
        }
    }
}
