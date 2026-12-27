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
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft = FamilyActivitySelection(includeEntireCategory: true)
    @State private var groups: [CategoryGroup] = []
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
                Button("Cancel") { dismiss() }.buttonStyle(.plain)
                Spacer()
                Text("Choose apps").font(.headline)
                Spacer()
                Button("Save") {
                    dismiss()
                    model.select(draft, groups: groups, examples: examples)
                }.buttonStyle(.plain).foregroundStyle(Style.mint).disabled(empty).opacity(empty ? 0.36 : 1)
            }.padding(.horizontal, 20).padding(.top, 24).frame(minHeight: 62)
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
                groups = CategoryGroup.updated(groups, from: draft, to: updated)
                draft = updated
            }))
            #endif
        }.onAppear {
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
                Text(model.active ? "These are paused. End your session before changing the list." :
                        "Only your selections will pause when you scan your Block.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 16) {
                    Text(model.data.summary).font(.subheadline.weight(.medium)).foregroundStyle(Style.mint)
                    Divider()
                    #if targetEnvironment(simulator) && DEBUG
                    ForEach(model.data.examples.sorted(), id: \.self) { item in
                        if item == "Social" {
                            CategorySection {
                                Label("Social", systemImage: "person.2.fill")
                            } items: {
                                Label("Messages", systemImage: "bubble.fill")
                                Label("Community", systemImage: "person.3.fill")
                            }
                        } else { Label(item, systemImage: "app.fill") }
                    }
                    #else
                    SelectionTree(data: model.data)
                    #endif
                }.plate()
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
    private var groups: [CategoryGroup] { data.groups ?? [] }
    private var looseApps: Set<ApplicationToken> {
        choices.applicationTokens.subtracting(groups.flatMap(\.apps))
    }
    private var looseSites: Set<WebDomainToken> {
        choices.webDomainTokens.subtracting(groups.flatMap(\.sites))
    }
    private var unassigned: Bool { !looseApps.isEmpty || !looseSites.isEmpty }
    private var legacy: Bool { choices.categoryTokens.count == 1 && groups.isEmpty && unassigned }

    @ViewBuilder private func entries(_ apps: Set<ApplicationToken>, _ sites: Set<WebDomainToken>) -> some View {
        ForEach(Array(apps), id: \.self) { Label($0) }
        ForEach(Array(sites), id: \.self) { Label($0) }
    }
    var body: some View {
        ForEach(Array(choices.categoryTokens), id: \.self) { category in
            CategorySection {
                Label(category)
            } items: {
                if let group = groups.first(where: { $0.category == category }),
                   !group.apps.isEmpty || !group.sites.isEmpty {
                    entries(group.apps, group.sites)
                } else if legacy {
                    Text("Saved with this selection").font(.caption).foregroundStyle(.secondary)
                    entries(looseApps, looseSites)
                } else {
                    Text("Entire category").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        if !legacy && unassigned {
            if !choices.categoryTokens.isEmpty {
                Divider()
                Text("Other selections").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            entries(looseApps, looseSites)
        }
        if unassigned && choices.categoryTokens.contains(where: { c in !groups.contains { $0.category == c } }) {
            Text("To update the groups in this older list, uncheck and reselect each category in Edit selection.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}
