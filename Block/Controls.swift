import SwiftUI

struct BlockPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: configuration.isPressed)
    }
}

extension View {
    func charcoalButton(prominent: Bool = false, radius: CGFloat = 100) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        let shade = Color(white: prominent ? 0.207 : 0.18)
        return self.background(shade.gradient, in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.1)))
            .contentShape(shape)
    }

    func primarySurface() -> some View {
        background(Color(white: 0.96).gradient, in: Capsule())
            .contentShape(Capsule())
            .shadow(color: .black.opacity(0.24), radius: 4, y: 2)
    }
}

enum Page: Int, CaseIterable {
    case home, apps, activity, settings

    var title: String { ["Home", "Apps", "Activity", "Settings"][rawValue] }
    var icon: String { ["house.fill", "square.grid.2x2.fill", "chart.bar.fill", "gearshape.fill"][rawValue] }
}

struct BlockBar: View {
    @Binding var selected: Page
    @AppStorage("haptics") private var haptics = true
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Page.allCases, id: \.self) { page in
                Button { selected = page } label: {
                    Image(systemName: page.icon)
                        .font(.headline)
                        .foregroundStyle(page == selected ? Color.black : Color.white.opacity(0.78))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if selected == page {
                                Capsule().fill(.white).matchedGeometryEffect(id: "selection", in: pill)
                            }
                        }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(page.title)
                .accessibilityIdentifier("tab.\(page)")
                .accessibilityAddTraits(page == selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
        .frame(maxWidth: 430)
        .padding(.horizontal)
        .animation(reduced ? nil : .snappy(duration: 0.2), value: selected)
        .sensoryFeedback(.selection, trigger: selected) { _, _ in haptics }
    }
}
