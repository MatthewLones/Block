import SwiftUI
import FamilyControls
import ManagedSettings

extension PuckData {
    var summary: String {
        #if targetEnvironment(simulator) && DEBUG
        if examples.contains("Social") { return "\(count + 1) apps · 1 category" }
        return count == 1 ? "1 app selected" : "\(count) apps selected"
        #else
        let a = selection.applicationTokens.count
        let w = selection.webDomainTokens.count
        let c = selection.categoryTokens.count
        let parts = [a > 0 ? "\(a) app\(a == 1 ? "" : "s")" : nil,
                     c > 0 ? "\(c) categor\(c == 1 ? "y" : "ies")" : nil,
                     w > 0 ? "\(w) site\(w == 1 ? "" : "s")" : nil].compactMap { $0 }
        return parts.joined(separator: " · ") + (parts.count <= 1 ? " selected" : "")
        #endif
    }
}

struct PickerSheet: View {
    var creating = false
    var name = ""
    var emoji = ""
    var back: (() -> Void)?
    var previewDone: (() -> Void)?
    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !empty && (!creating || model.data.permits(cleanName)) }
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft = FamilyActivitySelection(includeEntireCategory: true)
    @State private var groups: [CategoryGroup] = []
    @State private var changes = PickerChanges()
    @State private var loaded = false
    @State private var examples = Set<String>()
    private var empty: Bool {
        #if targetEnvironment(simulator) && DEBUG
        return examples.isEmpty
        #else
        return draft.applicationTokens.isEmpty && draft.categoryTokens.isEmpty && draft.webDomainTokens.isEmpty
        #endif
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    if let back { back() } else { dismiss() }
                } label: {
                    Image(systemName: back == nil ? "xmark" : "chevron.left")
                        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel(back == nil ? "Cancel" : "Back")
                Spacer()
                Button(previewDone == nil ? "Save" : "Done") {
                    if let previewDone {
                        dismiss()
                        previewDone()
                        return
                    }
                    model.select(draft, groups: groups, examples: examples, creating: creating ? cleanName : nil,
                                 emoji: creating ? emoji : nil)
                    dismiss()
                }.font(.headline).foregroundStyle(Style.mint).frame(minWidth: 50, minHeight: 44)
                    .disabled(!canSave).opacity(canSave ? 1 : 0.45)
            }.buttonStyle(.plain).padding(.horizontal, 14).padding(.top, back == nil ? 4 : 18)
                .overlay {
                    Text(creating ? emoji + "  " + name : "Choose apps")
                        .font(.headline).lineLimit(1).padding(.horizontal, 76).padding(.top, back == nil ? 4 : 18)
                        .allowsHitTesting(false)
                }
            #if targetEnvironment(simulator) && DEBUG
            List(["Social", "Videos", "Games"], id: \.self) { example in
                Button {
                    if !examples.insert(example).inserted { examples.remove(example) }
                } label: {
                    Label(example, systemImage: examples.contains(example) ? "checkmark.circle.fill" : "circle")
                }.tint(Style.mint)
            }
            #else
            FamilyActivityPicker(selection: Binding(get: { draft }, set: { updated in
                groups = changes.apply(groups, from: draft, to: updated)
                draft = updated
            }))
            #endif
        }.background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .onAppear {
            guard !creating && !loaded else { return }
            loaded = true
            groups = model.data.groups ?? []
            // Older selections may have been saved without category expansion.
            // Keep the new draft's includeEntireCategory flag when restoring.
            let saved = model.data.selection
            var restored = FamilyActivitySelection(includeEntireCategory: true)
            restored.applicationTokens = saved.applicationTokens
            restored.categoryTokens = saved.categoryTokens
            restored.webDomainTokens = saved.webDomainTokens
            draft = restored
            #if targetEnvironment(simulator) && DEBUG
            examples = model.data.examples
            #endif
        }
    }
}

struct Apps: View {
    @Environment(Model.self) var model
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Heading("Apps")
                ModeButton()
                VStack(alignment: .leading, spacing: 16) {
                    #if targetEnvironment(simulator) && DEBUG
                    ForEach(model.data.examples.sorted(), id: \.self) { item in
                        if item == "Social" {
                            CategorySection {
                                HStack { Text("💬"); Text("Social") }.accessibilityElement(children: .combine).accessibilityLabel("Social")
                            } items: {
                                Label("Messages", systemImage: "bubble.fill")
                                Label("Community", systemImage: "person.3.fill")
                            }
                        } else { Label(item, systemImage: "app.fill") }
                    }
                    #else
                    SelectionTree(data: model.data)
                    #endif
                }.id(model.data.mode).plate()
                Action("Edit selection", model.active ? "lock.fill" : "slider.horizontal.3", light: false) {
                    model.picking = true
                }.disabled(!model.canEditModes)
            }.padding(.horizontal, 18).padding(.bottom, 30)
        }
    }
}

struct CategorySection<Title: View, Items: View>: View {
    @ViewBuilder let title: () -> Title
    @ViewBuilder let items: () -> Items
    @State private var expanded = true
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(reduced ? nil : .snappy(duration: 0.18)) { expanded.toggle() }
            } label: {
                HStack {
                    title().font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold())
                        .foregroundStyle(.secondary).rotationEffect(.degrees(expanded ? 90 : 0))
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityValue(expanded ? "Expanded" : "Collapsed")
            if expanded {
                VStack(alignment: .leading, spacing: 15) {
                    items()
                }.padding(.vertical, 5).padding(.leading, 22)
                    .overlay(alignment: .leading) {
                        Capsule().fill(Style.mint.opacity(0.26)).frame(width: 2)
                    }.padding(.leading, 14)
            }
        }
    }
}

struct SelectionTree: View {
    let data: PuckData
    private var choices: FamilyActivitySelection { data.selection }
    @Environment(Model.self) private var model
    @State private var organizing: CategoryGroup?

    private var folders: [CategoryGroup] {
        var result = data.groups ?? []
        for token in choices.categoryTokens where !result.contains(where: { $0.category == token }) {
            result.append(CategoryGroup(category: token, apps: [], sites: []))
        }
        return result
    }

    var body: some View {
        let folders = self.folders
        let looseApps = choices.applicationTokens.subtracting(folders.flatMap(\.apps))
        VStack(alignment: .leading, spacing: 12) {
            ForEach(folders) { group in
                CategoryRow(group: group, whole: choices.categoryTokens.contains(group.category), editable: model.canEditModes) { organizing = group }
                if group.id != folders.last?.id || !looseApps.isEmpty { Divider() }
            }
            if !looseApps.isEmpty {
                ForEach(Array(looseApps), id: \.self) { Label($0) }
            }
            if !choices.webDomainTokens.isEmpty {
                if !folders.isEmpty || !looseApps.isEmpty { Divider() }
                CategorySection {
                    HStack(spacing: 10) {
                        Text("🌐").font(.title3).frame(width: 32)
                        Text("Websites")
                    }
                } items: {
                    ForEach(Array(choices.webDomainTokens), id: \.self) { token in
                        WebsiteRow(token: token, icon: data.websiteIcons?[token])
                    }
                }
            }
        }
        .sheet(item: $organizing) { group in
            OrganizeCategory(group: group, choices: choices).sheetStyle()
        }
    }
}

private struct WebsiteRow: View {
    let token: WebDomainToken
    let icon: String?
    @Environment(Model.self) private var model
    @State private var editing = false
    private static let brands = [
        ("instagram","Instagram"), ("facebook","Facebook"), ("youtube","YouTube"),
        ("x","X"), ("reddit","Reddit"), ("linkedin","LinkedIn"), ("netflix","Netflix")
    ]

    @ViewBuilder private func thumbnail(_ choice:String?) -> some View {
        if let choice, Self.brands.contains(where: { $0.0 == choice }) {
            Image("Site-" + choice).renderingMode(.original).resizable().scaledToFit()
                .frame(width:32,height:32).clipShape(RoundedRectangle(cornerRadius:8))
        } else {
            Label(token).labelStyle(.iconOnly).frame(width:32,height:32)
        }
    }
    var body: some View {
        Button { editing = true } label: {
            HStack(spacing:11) {
                thumbnail(icon)
                Label(token).labelStyle(.titleOnly)
                Spacer(minLength:4)
                if model.canEditModes {
                    Image(systemName:"photo").font(.footnote).foregroundStyle(.secondary)
                }
            }.frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!model.canEditModes)
            .accessibilityHint("Choose website icon")
            .sheet(isPresented:$editing) {
                VStack(spacing:16) {
                    PanelHeader(title:"Website icon",simple:true) { editing = false }
                    Label(token).labelStyle(.titleOnly).font(.headline)
                    ScrollView {
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:96))],spacing:12) {
                            ForEach(Self.brands,id:\.0) { key,name in
                                Button {
                                    model.setWebsiteIcon(key,token:token)
                                    editing = false
                                } label: {
                                    VStack(spacing:8) {
                                        thumbnail(key)
                                        Text(name).font(.footnote.weight(.medium))
                                    }.frame(maxWidth:.infinity,minHeight:82)
                                        .background((key == icon ? Style.mint : Color.white).opacity(key == icon ? 0.15 : 0.06),in:RoundedRectangle(cornerRadius:18))
                                }.buttonStyle(PuckPress()).accessibilityAddTraits(key == icon ? .isSelected : [])
                            }
                        }
                    }
                    Button("Use Screen Time icon") {
                        model.setWebsiteIcon(nil,token:token)
                        editing = false
                    }.font(.headline).foregroundStyle(Style.mint).frame(minHeight:44)
                }.padding(.horizontal,18).padding(.bottom,12).sheetStyle()
                    .presentationDetents([.height(488),.large])
            }
    }
}

private struct FolderItems<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content() }
            .padding(.leading, 25).padding(.vertical, 4)
            .overlay(alignment: .leading) { Capsule().fill(Style.mint.opacity(0.25)).frame(width: 2) }
            .padding(.leading, 15)
    }
}

extension CategoryGroup: Identifiable {
    var id: ActivityCategoryToken { category }
    var symbol: String {
        if let emoji { return emoji }
        switch ActivityCategory(token: category).localizedDisplayName?.lowercased() {
        case "social": return "💬"
        case "games": return "🎮"
        case "entertainment": return "🍿"
        case "education": return "📚"
        case "creativity": return "🎨"
        case "travel": return "✈️"
        case "health & fitness": return "🚴"
        case "productivity & finance": return "💼"
        case "information & reading": return "📰"
        case "shopping & food": return "🛍️"
        default: return "🗂️"
        }
    }
}

private struct CategoryRow: View {
    let group: CategoryGroup
    let whole: Bool
    let editable: Bool
    let edit: () -> Void
    @State private var expanded = true
    private var hasItems: Bool { !group.apps.isEmpty }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    if hasItems { withAnimation(.snappy) { expanded.toggle() } }
                    else if editable { edit() }
                } label: {
                    HStack(spacing: 10) {
                        if let emoji = group.emoji { Text(emoji).font(.title3).frame(width: 32) }
                        else { Label(group.category).labelStyle(.iconOnly).frame(width: 32) }
                        Label(group.category).labelStyle(.titleOnly).font(.headline)
                        if whole {
                            Text("All").font(.caption.weight(.semibold)).foregroundStyle(Style.mint)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Style.mint.opacity(0.10), in: Capsule())
                        }
                        Spacer(minLength: 0)
                        if hasItems {
                            Image(systemName: "chevron.right").font(.caption.bold())
                                .rotationEffect(.degrees(expanded ? 90 : 0)).foregroundStyle(.secondary)
                        }
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!hasItems && !editable)
                if editable {
                    Button(action: edit) {
                        Image(systemName: "ellipsis").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.buttonStyle(PuckPress()).accessibilityLabel("Organize category")
                }
            }
            if expanded && hasItems {
                FolderItems {
                    ForEach(Array(group.apps), id: \.self) { Label($0) }
                }
            }
        }
    }
}

private struct OrganizeCategory: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var group: CategoryGroup
    let choices: FamilyActivitySelection

    var body: some View {
        VStack(spacing: 16) {
            PanelHeader(title: "Organize") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        EmojiControl(chosen: Binding(get: { group.symbol }, set: { group.emoji = $0 }))
                        Label(group.category).labelStyle(.titleOnly).font(.headline)
                        if choices.categoryTokens.contains(group.category) {
                            Text("All").font(.caption.weight(.semibold)).foregroundStyle(Style.mint)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Style.mint.opacity(0.10), in: Capsule())
                        }
                    }
                    if !choices.applicationTokens.isEmpty {
                        Text("Move apps into this folder").font(Style.heading(25))
                        Text("Your block list stays the same.").foregroundStyle(.secondary).font(.footnote)
                        ForEach(Array(choices.applicationTokens), id: \.self) { token in
                            row(group.apps.contains(token)) { Label(token) } toggle: {
                                if !group.apps.insert(token).inserted { group.apps.remove(token) }
                            }
                        }
                    }
                }
            }
            Action("Save", "checkmark") { model.organize([group]); dismiss() }
        }.padding(.horizontal, 20).padding(.bottom, 18)
    }

    private func row<Content: View>(_ selected: Bool, @ViewBuilder content: () -> Content, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack {
                content()
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(selected ? Style.mint : Color.secondary)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}
