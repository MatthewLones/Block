import SwiftUI
import UIKit

struct PanelHeader: View {
    let title: String
    var simple = false
    let close: () -> Void

    var body: some View {
        HStack {
            Text(title).font(Style.heading(36)).tracking(-1).lineLimit(1).minimumScaleFactor(0.65)
            Spacer(minLength: 0)
            Button(action: close) {
                if simple {
                    Image(systemName: "xmark").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                } else {
                    Image(systemName: "xmark").font(.subheadline.bold()).frame(width: 42, height: 42).charcoalButton()
                }
            }.buttonStyle(PuckPress()).accessibilityLabel("Close")
        }.padding(.top, 26).padding(.bottom, 8)
    }
}

struct PuckField: View {
    let placeholder: String
    @Binding var value: String
    @FocusState private var focused: Bool
    var body: some View {
        HStack {
            TextField(placeholder, text: $value)
                .textFieldStyle(.plain).focused($focused).submitLabel(.done)
                .autocorrectionDisabled().tint(Style.mint).font(.headline)
                .onChange(of: value) { _, next in value = String(next.prefix(24)) }
            if !value.isEmpty {
                Button { value = ""; focused = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 32, height: 44)
                }.buttonStyle(.plain).accessibilityLabel("Clear")
            }
        }.padding(.leading, 18).padding(.trailing, 10).frame(minHeight: 58)
            .background(.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 19))
            .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(focused ? Style.mint : .white.opacity(0.12)))
            .contentShape(Rectangle()).onTapGesture { focused = true }
    }
}

// Keep each composed character intact, including flags, skin tones and families.
enum ModeSymbol {
    static func first(in input: String) -> String? {
        guard let character = input.first(where: { char in
            let scalars = char.unicodeScalars
            guard let base = scalars.first, base.properties.isEmoji else { return false }
            return base.properties.isEmojiPresentation || scalars.contains("\u{FE0F}")
                || scalars.contains("\u{20E3}") || base.value > 127
        }) else { return nil }
        return String(character)
    }
}

private final class EmojiInput: UITextField {
    override var textInputContextIdentifier: String? { "puck.mode.emoji" }
    override var textInputMode: UITextInputMode? {
        UITextInputMode.activeInputModes.first { $0.primaryLanguage == "emoji" } ?? super.textInputMode
    }
}

private struct EmojiKeyboard: UIViewRepresentable {
    @Binding var chosen: String
    @Binding var active: Bool
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: EmojiKeyboard
        init(_ parent: EmojiKeyboard) { self.parent = parent }
        func textFieldDidBeginEditing(_ field: UITextField) { parent.active = true }
        func textFieldDidEndEditing(_ field: UITextField) { parent.active = false }
        func textFieldShouldReturn(_ field: UITextField) -> Bool { field.resignFirstResponder() }
        @objc func changed(_ field: UITextField) {
            guard field.markedTextRange == nil else { return }
            let symbol = ModeSymbol.first(in: field.text ?? "")
            field.text = ""
            if let symbol { parent.chosen = symbol; field.resignFirstResponder() }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextField {
        let field = EmojiInput()
        field.delegate = context.coordinator
        field.tintColor = .clear
        field.textColor = .clear
        field.autocorrectionType = .no
        field.accessibilityLabel = "Choose emoji"
        field.accessibilityIdentifier = "mode.emoji"
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return field
    }
    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        field.accessibilityValue = chosen
    }
}

struct EmojiControl: View {
    @Binding var chosen: String
    @State private var active = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        ZStack {
            Text(chosen).font(.system(size: 40)).id(chosen)
                .transition(reduced ? .opacity : .scale(scale: 0.58).combined(with: .opacity))
        }.frame(width: 88, height: 88)
            .animation(reduced ? nil : .spring(response: 0.3, dampingFraction: 0.66), value: chosen)
            .accessibilityHidden(true)
            .background(Style.mint.opacity(0.09), in: Circle())
            .overlay(Circle().strokeBorder(Style.mint.opacity(active ? 1 : 0.22)))
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "pencil").font(.caption.bold()).foregroundStyle(.black)
                    .frame(width: 24, height: 24).background(Style.mint, in: Circle())
            }
            .overlay { EmojiKeyboard(chosen: $chosen, active: $active) }
    }
}

struct ModeButton: View {
    @Environment(Model.self) private var model
    var summary = false
    var body: some View {
        let name = model.data.mode
        Button {
            if model.active { model.page = .apps }
            else { model.choosingMode = true }
        } label: {
            HStack(spacing: 10) {
                Text(model.data.symbol(for: name)).font(.title3)
                Text(name).font(.headline).lineLimit(1).truncationMode(.tail)
            }.padding(.horizontal, 42)
                .frame(maxWidth: .infinity, minHeight: 56)
                .overlay(alignment: .trailing) {
                    Image(systemName: model.active ? "lock.fill" : "chevron.down")
                        .font(.caption.bold()).foregroundStyle(.secondary).padding(.trailing, 20)
                }.charcoalButton()
        }.buttonStyle(PuckPress()).disabled(!model.canEditModes && !(summary && model.active))
            .accessibilityLabel("Focus mode, " + name)
            .accessibilityIdentifier("mode.menu")
    }
}

struct ModeSwitcher: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var editing: String?
    @State private var creating = false
    @State private var pending: String?
    @State private var options: String?
    @State private var deleting = false

    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("haptics") private var haptics = true
    private var editorOpen: Bool { creating || editing != nil }

    var body: some View {
        ZStack {
            if editorOpen {
                ModeEditor(original: editing, back: { editing = nil; creating = false })
                    .transition(reduced ? .opacity : .offset(x: 54).combined(with: .opacity))
            } else {
                choices.transition(reduced ? .opacity : .offset(x: -32).combined(with: .opacity))
            }
        }
        .animation(reduced ? nil : .spring(response: 0.32, dampingFraction: 0.87), value: editorOpen)
        .sensoryFeedback(.impact(weight: .light), trigger: creating) { _, open in haptics && open }
        .presentationDetents(editorOpen ? [.large] : [.fraction(0.65), .large])
    }

    private var choices: some View {
        VStack(spacing: 14) {
            PanelHeader(title: "Focus modes", simple: true) { dismiss() }
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(model.data.modeNames, id: \.self) { mode in
                        choice(mode)
                    }
                    Button {
                        options = nil
                        deleting = false
                        creating = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "plus").font(.headline)
                                .frame(width: 28, height: 28)
                                .background(Style.mint.opacity(0.14), in: Circle())
                            Text("New mode").font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.bold()).opacity(0.65)
                        }.foregroundStyle(Style.mint).padding(.horizontal, 18)
                            .frame(maxWidth: .infinity, minHeight: 64)
                            .background(Style.mint.opacity(0.055), in: RoundedRectangle(cornerRadius: 21))
                            .overlay(RoundedRectangle(cornerRadius: 21).strokeBorder(Style.mint.opacity(0.18)))
                            .contentShape(Rectangle())
                    }.buttonStyle(PuckPress()).accessibilityLabel("New mode")
                }
            }
            Action("Select", "checkmark") {
                if let pending, pending != model.data.mode { model.switchMode(pending) }
                dismiss()
            }.disabled(!model.canEditModes)
        }.padding(.horizontal, 20).padding(.bottom, 18)
    }

    private func choice(_ mode: String) -> some View {
        let current = (pending ?? model.data.mode) == mode
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button {
                    pending = mode
                    options = nil
                    deleting = false
                } label: {
                    HStack(spacing: 12) {
                        Text(model.data.symbol(for: mode)).font(.title2)
                        Text(mode).font(.headline).lineLimit(1)
                        Spacer()
                        Image(systemName: current ? "checkmark.circle.fill" : "circle")
                            .font(.title3).foregroundStyle(current ? Style.mint : .white.opacity(0.22))
                    }.padding(.leading, 18).frame(minHeight: 64).contentShape(Rectangle())
                }.buttonStyle(PuckPress()).accessibilityLabel(mode)
                    .accessibilityIdentifier("mode.choice." + mode)
                    .accessibilityAddTraits(current ? .isSelected : [])
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        options = options == mode ? nil : mode
                        deleting = false
                    }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(.secondary)
                        .frame(width: 50, height: 48).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Options for " + mode)
            }
            if options == mode {
                Divider()
                if deleting {
                    Text("Delete " + mode + " and its app list?").font(.subheadline).padding(.top, 14)
                }
                HStack {
                    if deleting {
                        Button("Cancel") { deleting = false }
                        Spacer()
                        Button("Delete mode", role: .destructive) {
                            model.deleteMode(mode)
                            if pending == mode { pending = nil }
                            options = nil
                            deleting = false
                        }
                    } else {
                        Button("Name and emoji") { editing = mode; options = nil }.foregroundStyle(Style.mint)
                        Spacer()
                        if model.data.modeNames.count > 1 {
                            Button("Delete", role: .destructive) { deleting = true }
                        }
                    }
                }.font(.subheadline.weight(.medium)).padding(.horizontal, 18).frame(minHeight: 50)
            }
        }.background(current ? Style.mint.opacity(0.1) : .white.opacity(0.045), in: RoundedRectangle(cornerRadius: 21))
            .overlay(RoundedRectangle(cornerRadius: 21).strokeBorder(current ? Style.mint.opacity(0.5) : .clear))
    }
}

struct ModeEditor: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    var original: String?
    private var editing: Bool { original != nil }
    var back: (() -> Void)?
    @State private var name = ""
    @State private var emoji = "🎯"
    @State private var picking = false
    @State private var initialized = false
    @State private var suggestionTap = 0
    @AppStorage("haptics") private var haptics = true
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool { model.data.permits(clean, renaming: editing, original: original) }
    var body: some View {
        if picking {
            PickerSheet(creating: true, name: clean, emoji: emoji, back: { picking = false })
        } else {
            VStack(spacing: 18) {
                PanelHeader(title: editing ? "Edit mode" : "New mode", simple: true) {
                    if let back { back() } else { dismiss() }
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        EmojiControl(chosen: $emoji).frame(maxWidth: .infinity).padding(.vertical, 12)
                        PuckField(placeholder: "Mode name", value: $name)
                            .accessibilityIdentifier("mode.name")
                        if !clean.isEmpty && !valid {
                            Text("That name is taken.").font(.footnote).foregroundStyle(Style.mint)
                        }
                        if !editing {
                            let suggestions = ["Home", "Work", "Play", "Study", "Sleep"].filter { model.data.permits($0) }
                            if !suggestions.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text("Suggestions").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                                    let column = GridItem(.flexible(), spacing: 10)
                                    LazyVGrid(columns: typeSize.isAccessibilitySize ? [column] : [column, column], spacing: 10) {
                                        ForEach(suggestions, id: \.self) { item in
                                            suggestion(item)
                                        }
                                    }
                                }
                                .sensoryFeedback(.selection, trigger: suggestionTap) { _, _ in haptics }
                            }
                        }
                    }.padding(.bottom, 12)
                }.scrollDismissesKeyboard(.interactively)
                Action(editing ? "Save changes" : "Choose apps", editing ? "checkmark" : "arrow.right") {
                    if let original { model.renameMode(clean, emoji: emoji, original: original); dismiss() }
                    else { picking = true }
                }.disabled(!valid)
            }.padding(.horizontal, 20).padding(.bottom, 18)
                .onAppear {
                    guard let original, !initialized else { return }
                    initialized = true
                    name = original
                    emoji = model.data.symbol(for: name)
                }
        }
    }

    private func suggestion(_ item: String) -> some View {
        let symbol = model.data.symbol(for: item)
        let chosen = clean == item && emoji == symbol
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button {
            name = item
            emoji = symbol
            suggestionTap += 1
        } label: {
            HStack(spacing: 9) {
                Text(symbol).font(.title3)
                Text(item).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if chosen {
                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Style.mint)
                }
            }
            .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 54)
            .background(chosen ? Style.mint.opacity(0.12) : Color.white.opacity(0.05), in: shape)
            .overlay(shape.strokeBorder(chosen ? Style.mint.opacity(0.55) : .white.opacity(0.08)))
            .contentShape(shape)
            .animation(reduced ? nil : .snappy(duration: 0.18), value: chosen)
        }.buttonStyle(PuckPress()).accessibilityLabel(item)
            .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
