import SwiftUI
import FamilyControls
import ManagedSettings

extension BlockData {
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
    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !empty && (!creating || model.data.permits(cleanName)) }
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft = FamilyActivitySelection(includeEntireCategory: true)
    @State private var groups: [CategoryGroup] = []
    @State private var changes = PickerChanges()
    @State private var examples = Set<String>()
    private var empty: Bool {
        #if targetEnvironment(simulator) && DEBUG
        return examples.isEmpty
        #else
        return draft.applicationTokens.isEmpty && draft.categoryTokens.isEmpty && draft.webDomainTokens.isEmpty
        #endif
    }
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button {
                    if let back { back() } else { dismiss() }
                } label: {
                    Image(systemName: back == nil ? "xmark" : "chevron.left")
                        .font(.subheadline.bold()).frame(width: 44, height: 44).charcoalButton()
                }.buttonStyle(BlockPress()).accessibilityLabel(back == nil ? "Cancel" : "Back")
                Text(creating ? emoji + "  " + name : "Choose apps")
                    .font(.headline).lineLimit(1).padding(.leading, 6)
                Spacer()
                Button {
                    dismiss()
                    model.select(draft, groups: groups, examples: examples, creating: creating ? cleanName : nil,
                                 emoji: creating ? emoji : nil)
                } label: {
                    Text("Save").font(.headline).padding(.horizontal, 18).frame(height: 44)
                        .foregroundStyle(.black).background(Style.mint, in: Capsule())
                }.buttonStyle(BlockPress()).disabled(!canSave).opacity(canSave ? 1 : 0.45)
            }.padding(.horizontal, 18).padding(.top, 24).padding(.bottom, 5)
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
                groups = changes.apply(groups, from: draft, to: updated, at: Date.timeIntervalSinceReferenceDate)
                draft = updated
            }))
            #endif
        }.onAppear {
            guard !creating else { return }
            groups = model.data.groups ?? []
            draft = model.data.selection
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
                HStack {
                    ModeButton()
                    Spacer()
                    if model.canEditModes {
                        Button { model.creatingMode = true } label: {
                            Label("New mode", systemImage: "plus").font(.subheadline.weight(.medium))
                                .padding(.horizontal, 17).frame(height: 50).charcoalButton()
                        }.buttonStyle(.plain)
                    }
                }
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
                if model.active {
                    Action("Back to session", "arrow.left", light: false) { model.page = .home }
                } else {
                    Action("Edit selection", "slider.horizontal.3", light: false) { model.picking = true }
                }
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
    let data: BlockData
    private var choices: FamilyActivitySelection { data.selection }
    private var groups: [CategoryGroup] {
        CategoryGroup.resolved(data.groups ?? [], selection: choices, known: (data.otherModes ?? []).flatMap { $0.groups ?? [] })
    }
    private var looseApps: Set<ApplicationToken> {
        choices.applicationTokens.subtracting(groups.flatMap(\.apps))
    }
    private var looseSites: Set<WebDomainToken> {
        choices.webDomainTokens.subtracting(groups.flatMap(\.sites))
    }
    @Environment(Model.self) private var model

    @ViewBuilder private func entries(_ apps: Set<ApplicationToken>, _ sites: Set<WebDomainToken>) -> some View {
        ForEach(Array(apps), id: \.self) { Label($0) }
        ForEach(Array(sites), id: \.self) { Label($0) }
    }
    @State private var organizing: CategoryGroup?
    @State private var matching = false
    private func section(_ title: String, count: Int) -> some View {
        HStack {
            Text(title).font(Style.heading(26))
            Spacer()
            Text(String(count)).font(.subheadline.weight(.semibold)).foregroundStyle(Style.mint)
                .padding(.horizontal, 10).frame(height: 28).background(Style.mint.opacity(0.10), in: Capsule())
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !choices.categoryTokens.isEmpty {
                HStack {
                    Text("Categories").font(Style.heading(26))
                    Spacer()
                    if model.canEditModes && (!looseApps.isEmpty || !looseSites.isEmpty) {
                        Button("Match apps") { matching = true }
                            .foregroundStyle(Style.mint).font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    }
                }
                ForEach(Array(choices.categoryTokens), id: \.self) { token in
                    let group = groups.first(where: { $0.category == token }) ?? CategoryGroup(category: token, apps: [], sites: [])
                    CategoryRow(group: group, editable: model.canEditModes) { organizing = group }
                }
            }
            if !looseApps.isEmpty {
                if !choices.categoryTokens.isEmpty { Divider() }
                section("Apps", count: looseApps.count)
                entries(looseApps, [])
            }
            if !looseSites.isEmpty {
                if !choices.categoryTokens.isEmpty || !looseApps.isEmpty { Divider() }
                section("Websites", count: looseSites.count)
                entries([], looseSites)
            }
        }
        .sheet(isPresented: $matching) { MatchApps(choices: choices, groups: groups).sheetStyle() }
        .sheet(item: $organizing) { group in
            OrganizeCategory(group: group, choices: choices).sheetStyle()
        }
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
    let editable: Bool
    let edit: () -> Void
    @State private var expanded = true
    private var hasItems: Bool { !group.apps.isEmpty || !group.sites.isEmpty }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    if hasItems { withAnimation(.snappy) { expanded.toggle() } }
                    else if editable { edit() }
                } label: {
                    HStack(spacing: 10) {
                        Text(group.symbol).font(.title3).frame(width: 32)
                        Label(group.category).labelStyle(.titleOnly).font(.headline)
                        Spacer(minLength: 0)
                        if hasItems {
                            Image(systemName: "chevron.right").font(.caption.bold())
                                .rotationEffect(.degrees(expanded ? 90 : 0)).foregroundStyle(.secondary)
                        }
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!hasItems && !editable)
                if editable {
                    Button(action: edit) {
                        Image(systemName: "pencil").font(.subheadline.weight(.medium))
                            .frame(width: 40, height: 40).charcoalButton()
                    }.buttonStyle(BlockPress()).accessibilityLabel("Organize category")
                }
            }
            if expanded && hasItems {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(group.apps), id: \.self) { Label($0) }
                    ForEach(Array(group.sites), id: \.self) { Label($0) }
                }.padding(.leading, 25).padding(.vertical, 4)
                    .overlay(alignment: .leading) { Capsule().fill(Style.mint.opacity(0.25)).frame(width: 2) }
                    .padding(.leading, 15)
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
                        Text(group.symbol).font(.title2)
                        Label(group.category).labelStyle(.titleOnly).font(.headline)
                    }
                    EmojiGrid(chosen: Binding(get: { group.symbol }, set: { group.emoji = $0 }),
                              icons: ["💬","🎮","🍿","🎨","📚","🚴","📰","💼","🛍️","✈️","🎧","🗂️"])
                    if !choices.applicationTokens.isEmpty || !choices.webDomainTokens.isEmpty {
                        Text("Group under this category").font(Style.heading(25))
                        Text("Only changes how this list looks.").foregroundStyle(.secondary).font(.footnote)
                        ForEach(Array(choices.applicationTokens), id: \.self) { token in
                            row(group.apps.contains(token)) { Label(token) } toggle: {
                                if !group.apps.insert(token).inserted { group.apps.remove(token) }
                            }
                        }
                        ForEach(Array(choices.webDomainTokens), id: \.self) { token in
                            row(group.sites.contains(token)) { Label(token) } toggle: {
                                if !group.sites.insert(token).inserted { group.sites.remove(token) }
                            }
                        }
                    }
                }
            }
            Action("Save", "checkmark") { model.organize(group); dismiss() }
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

// Rebuild a legacy selection's missing membership by comparing one isolated
// whole category at a time. Never replace or broaden the saved shields.
private struct MatchApps: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    let choices: FamilyActivitySelection
    let groups: [CategoryGroup]
    @State private var sample = FamilyActivitySelection(includeEntireCategory: true)
    @State private var matched = Set<ActivityCategoryToken>()
    private var candidate: CategoryGroup? {
        guard sample.categoryTokens.count == 1, let category = sample.categoryTokens.first,
              choices.categoryTokens.contains(category) else { return nil }
        let apps = choices.applicationTokens.intersection(sample.applicationTokens)
        let sites = choices.webDomainTokens.intersection(sample.webDomainTokens)
        guard !apps.isEmpty || !sites.isEmpty else { return nil }
        return CategoryGroup(category: category, apps: apps, sites: sites,
                             emoji: groups.first(where: { $0.category == category })?.emoji)
    }
    var body: some View {
        VStack(spacing: 14) {
            PanelHeader(title: "Match apps") { dismiss() }.padding(.horizontal, 20)
            VStack(alignment: .leading, spacing: 10) {
                Text("Select one whole category below to group its apps and sites. Your block list stays the same.")
                    .font(.subheadline).foregroundStyle(.secondary)
                ForEach(Array(choices.categoryTokens), id: \.self) { token in
                    HStack {
                        Label(token)
                        Spacer()
                        if matched.contains(token) { Image(systemName: "checkmark.circle.fill").foregroundStyle(Style.mint) }
                    }
                }
                if sample.categoryTokens.count > 1 {
                    Text("Choose one category at a time.").foregroundStyle(Style.mint).font(.footnote)
                }
            }.padding(.horizontal, 20).frame(maxWidth: .infinity, alignment: .leading)
            FamilyActivityPicker(selection: $sample).id(matched.count)
            Action("Group matching apps", "square.stack.3d.up") {
                guard let candidate else { return }
                model.organize(candidate)
                matched.insert(candidate.category)
                sample = FamilyActivitySelection(includeEntireCategory: true)
                if matched == choices.categoryTokens { dismiss() }
            }.disabled(candidate == nil).padding(.horizontal, 20).padding(.bottom, 16)
        }
    }
}
