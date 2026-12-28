import SwiftUI

struct PanelHeader: View {
    let title: String
    let close: () -> Void

    var body: some View {
        HStack {
            Text(title).font(Style.heading(36)).tracking(-1).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            Button(action: close) {
                Image(systemName: "xmark").font(.subheadline.bold()).frame(width: 42, height: 42).charcoalButton()
            }.buttonStyle(BlockPress()).accessibilityLabel("Close")
        }.padding(.top, 26).padding(.bottom, 8)
    }
}

struct BlockField: View {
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

struct EmojiGrid: View {
    @Binding var chosen: String
    var icons = ["🏡","💼","🎮","📚","🌙","🎯","☕️","🧘","🏋️","🎨","🌿","🎧","🚀","💬","🍿","💻","🏖️","⚡️"]
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 8) {
            ForEach(icons, id: \.self) { icon in
                Button { chosen = icon } label: {
                    let selected = chosen == icon
                    Text(icon).font(.system(size: 25)).frame(maxWidth: .infinity, minHeight: 46)
                        .background(selected ? Style.mint.opacity(0.16) : .white.opacity(0.045), in: RoundedRectangle(cornerRadius: 15))
                        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(selected ? Style.mint : .clear))
                }.buttonStyle(BlockPress()).accessibilityAddTraits(icon == chosen ? .isSelected : [])
            }
        }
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
                if !summary { Text(model.data.symbol(for: name)).font(.title3) }
                Text(name).font(.headline).lineLimit(1).truncationMode(.tail)
                if !summary {
                    Image(systemName: model.active ? "lock.fill" : "chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, summary ? 42 : 17)
                .frame(maxWidth: summary ? .infinity : nil, minHeight: summary ? 56 : 50)
                .overlay(alignment: .trailing) {
                    if summary {
                        Image(systemName: model.active ? "lock.fill" : "chevron.down")
                            .font(.caption.bold()).foregroundStyle(.secondary).padding(.trailing, 20)
                    }
                }.charcoalButton()
        }.buttonStyle(BlockPress()).disabled(!model.canEditModes && !(summary && model.active))
            .accessibilityLabel("Focus mode, " + name)
            .accessibilityIdentifier("mode.menu")
    }
}

struct ModeSwitcher: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var editor: Bool?
    @State private var deleting = false

    var body: some View {
        if let editing = editor {
            ModeEditor(editing: editing, back: { editor = nil })
        } else {
            VStack(spacing: 16) {
                PanelHeader(title: "Focus modes") { dismiss() }
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(model.data.modeNames, id: \.self) { mode in
                            let current = model.data.mode == mode
                            Button {
                                if !current { model.switchMode(mode) }
                                dismiss()
                            } label: {
                                HStack(spacing: 14) {
                                    Text(model.data.symbol(for: mode)).font(.title2)
                                    Text(mode).font(.headline).lineLimit(1)
                                    Spacer()
                                    Image(systemName: current ? "checkmark.circle.fill" : "circle")
                                        .font(.title3).foregroundStyle(current ? Style.mint : .white.opacity(0.22))
                                }.padding(.horizontal, 18).frame(height: 66)
                                    .background(current ? Style.mint.opacity(0.1) : .white.opacity(0.045), in: RoundedRectangle(cornerRadius: 21))
                                    .overlay(RoundedRectangle(cornerRadius: 21).strokeBorder(current ? Style.mint.opacity(0.55) : .clear))
                                .contentShape(Rectangle())
                            }.buttonStyle(BlockPress()).accessibilityLabel(mode)
                                .accessibilityIdentifier("mode.choice." + mode)
                                .accessibilityAddTraits(current ? .isSelected : [])
                        }
                        if deleting {
                            Text("Delete " + model.data.mode + " and its app list?").font(.headline).padding(.top, 12)
                            HStack {
                                Button("Cancel") { deleting = false }.frame(maxWidth: .infinity)
                                Button("Delete mode", role: .destructive) {
                                    if let next = model.data.modeNames.first(where: { $0 != model.data.mode }) {
                                        model.switchMode(next, discard: true)
                                        dismiss()
                                    }
                                }.frame(maxWidth: .infinity)
                            }.frame(minHeight: 48)
                        } else {
                            HStack {
                                Button { editor = true } label: {
                                    Label("Edit " + model.data.mode, systemImage: "pencil").lineLimit(1).frame(minHeight: 46)
                                }.foregroundStyle(Style.mint)
                                Spacer()
                                if model.data.modeNames.count > 1 {
                                    Button { deleting = true } label: {
                                        Image(systemName: "trash").frame(width: 46, height: 46)
                                    }.foregroundStyle(.secondary).accessibilityLabel("Delete mode")
                                }
                            }.padding(.horizontal, 6).buttonStyle(BlockPress())
                        }
                    }
                }
                Action("New mode", "plus") { editor = false }
            }.padding(.horizontal, 20).padding(.bottom, 18)
                .presentationDetents([.fraction(0.65), .large])
        }
    }
}

struct ModeEditor: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    var editing = false
    var back: (() -> Void)?
    @State private var name = ""
    @State private var emoji = "🎯"
    @State private var picking = false
    @State private var initialized = false
    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool { model.data.permits(clean, renaming: editing) }
    var body: some View {
        if picking {
            PickerSheet(creating: true, name: clean, emoji: emoji, back: { picking = false })
        } else {
            VStack(spacing: 18) {
                PanelHeader(title: editing ? "Edit mode" : "New mode") {
                    if let back { back() } else { dismiss() }
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        HStack(spacing: 12) {
                            Text(emoji).font(.title).frame(width: 58, height: 58).charcoalButton(radius: 19)
                            BlockField(placeholder: "Mode name", value: $name)
                        }
                        if !clean.isEmpty && !valid {
                            Text("That name is taken.").font(.footnote).foregroundStyle(Style.mint)
                        }
                        if !editing {
                            let suggestions = ["Home", "Work", "Play", "Study", "Sleep"].filter { model.data.permits($0) }
                            if !suggestions.isEmpty {
                                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                                    ForEach(suggestions, id: \.self) { item in
                                        Button {
                                            name = item
                                            emoji = model.data.symbol(for: item)
                                        } label: {
                                            HStack(spacing: 10) {
                                                Text(model.data.symbol(for: item))
                                                Text(item).font(.subheadline.weight(.semibold))
                                                Spacer(minLength: 0)
                                            }.padding(.horizontal, 16).frame(minHeight: 47).charcoalButton(radius: 17)
                                        }.buttonStyle(BlockPress()).accessibilityLabel(item)
                                    }
                                }
                            }
                        }
                        Text("Choose an emoji").font(Style.heading(26)).padding(.top, 4)
                        EmojiGrid(chosen: $emoji)
                    }.padding(.bottom, 12)
                }.scrollDismissesKeyboard(.interactively)
                Action(editing ? "Save changes" : "Choose apps", editing ? "checkmark" : "arrow.right") {
                    if editing { model.renameMode(clean, emoji: emoji); dismiss() }
                    else { picking = true }
                }.disabled(!valid)
            }.padding(.horizontal, 20).padding(.bottom, 18)
                .onAppear {
                    guard editing && !initialized else { return }
                    initialized = true
                    name = model.data.mode
                    emoji = model.data.symbol(for: name)
                }
        }
    }
}
