import SwiftUI
import UIKit

// The recognizer stays on the fixed layout rectangle. Only its contents rotate,
// so transforming the surface cannot move the finger's reference frame.
private struct HoldAndMove: UIGestureRecognizerRepresentable {
    let point: (CGPoint) -> Void
    let finish: (Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = 0.22
        press.allowableMovement = 11
        press.cancelsTouchesInView = true
        return press
    }

    func handleUIGestureRecognizerAction(_ press: UILongPressGestureRecognizer, context: Context) {
        switch press.state {
        case .began, .changed: point(context.converter.localLocation)
        case .ended: finish(true)
        case .failed, .cancelled: finish(false)
        default: break
        }
    }
}

struct TiltPosition: Equatable {
    var x: Double = 0
    var y: Double = 0

    static func at(_ point: CGPoint, in size: CGSize) -> Self {
        guard size.width > 0, size.height > 0 else { return Self() }
        return Self(x: min(1, max(-1, 2 * point.x / size.width - 1)),
                    y: min(1, max(-1, 2 * point.y / size.height - 1)))
    }
}

struct CardMotion: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("haptics") private var haptics = true
    @State private var tilt = TiltPosition()
    @State private var size = CGSize.zero
    @State private var holding = false
    var radius: CGFloat = 26
    var onHold: ((Bool) -> Void)?

    func body(content: Content) -> some View {
        let x = reduced ? 0 : tilt.x
        let y = reduced ? 0 : tilt.y
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            content
                .overlay {
                    shape.fill(RadialGradient(colors: [.white.opacity(holding ? 0.21 : 0), .clear],
                        center: UnitPoint(x: 0.5 + x * 0.48, y: 0.5 + y * 0.48),
                        startRadius: 0, endRadius: max(size.width, 1) * 0.73))
                        .allowsHitTesting(false)
                }
                .scaleEffect(holding && !reduced ? 0.968 : 1)
                .rotation3DEffect(.degrees(-y * 12), axis: (x: 1, y: 0, z: 0), perspective: 0.48)
                .rotation3DEffect(.degrees(x * 14), axis: (x: 0, y: 1, z: 0), perspective: 0.48)
                .shadow(color: .black.opacity(holding ? 0.35 : 0), radius: holding ? 12 : 0,
                        x: -x * 7, y: 5 - y * 6)
        }
        .contentShape(shape)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .gesture(HoldAndMove(point: { location in
            if !holding {
                holding = true
                onHold?(true)
            }
            tilt = .at(location, in: size)
        }, finish: finish))
        .onDisappear { finish(false) }
    }

    private func finish(_ released: Bool) {
        guard holding else { return }
        onHold?(false)
        withAnimation(reduced ? .easeOut(duration: 0.12) : .interpolatingSpring(stiffness: 295, damping: 15)) {
            holding = false
            tilt = TiltPosition()
        }
        if released && haptics { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.76) }
    }
}
