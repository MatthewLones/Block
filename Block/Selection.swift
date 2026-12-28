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
    @State private var name = ""
    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !empty && (!creating || model.data.permits(cleanName)) }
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
                Text(creating ? "New mode" : "Choose apps").font(.headline)
                Spacer()
                Button("Save") {
                    dismiss()
                    model.select(draft, groups: groups, examples: examples, creating: creating ? cleanName : nil)
                }.buttonStyle(.plain).foregroundStyle(Style.mint).disabled(!canSave).opacity(!canSave ? 0.36 : 1)
            }.padding(.horizontal, 20).padding(.top, 24).frame(minHeight: 62)
            if creating {
                TextField("Mode name", text: $name).textFieldStyle(.roundedBorder)
                    .onChange(of: name) { _, value in name = String(value.prefix(24)) }
                    .padding(.horizontal, 20)
                if !cleanName.isEmpty && !model.data.permits(cleanName) {
                    Text("That name is in use.").font(.footnote).foregroundStyle(Style.mint)
                } else if cleanName.isEmpty {
                    HStack {
                        ForEach(["Work", "Play", "Study", "Sleep"].filter { model.data.permits($0) }, id: \.self) { item in
                            Button(item) { name = item }.font(.subheadline).padding(.horizontal, 12)
                                .frame(minHeight: 36).charcoalButton()
                        }
                    }.buttonStyle(.plain)
                }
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
                groups = CategoryGroup.updated(groups, from: draft, to: updated)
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
                    ModeMenu()
                    Spacer()
                    if model.canEditModes {
                        Button { model.creatingMode = true } label: {
                            Label("New mode", systemImage: "plus").font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14).frame(height: 44).charcoalButton()
                        }.buttonStyle(.plain)
                    }
                }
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
    @Environment(Model.self) private var model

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
                    ForEach(Array(group.apps), id: \.self) { app in
                        Label(app).contextMenu {
                            Button("Show separately") { model.showSeparately(app: app) }
                        }
                    }
                    ForEach(Array(group.sites), id: \.self) { site in
                        Label(site).contextMenu {
                            Button("Show separately") { model.showSeparately(site: site) }
                        }
                    }
                } else {
                    Text("Entire category").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        if unassigned {
            if !choices.categoryTokens.isEmpty {
                Divider()
                Text("Other selections").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            entries(looseApps, looseSites)
        }
    }
}

struct ModeMenu: View {
    @Environment(Model.self) private var model
    @State private var renaming = false
    @State private var deleting = false
    @State private var draft = ""
    private var clean: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var icon: String {
        switch model.data.mode.lowercased() {
        case "home": "house.fill"
        case "work": "briefcase.fill"
        case "play": "gamecontroller.fill"
        case "study": "book.fill"
        case "sleep": "moon.fill"
        default: "scope"
        }
    }
    var body: some View {
        Menu {
            ForEach(model.data.modeNames, id: \.self) { option in
                Button { model.switchMode(option) } label: {
                    if model.data.mode == option { Label(option, systemImage: "checkmark") }
                    else { Text(option) }
                }
            }
            Divider()
            Button("New mode", systemImage: "plus") { model.creatingMode = true }
            Button("Rename mode", systemImage: "pencil") { draft = model.data.mode; renaming = true }
            if model.data.modeNames.count > 1 {
                Button("Delete mode", systemImage: "trash", role: .destructive) { deleting = true }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundStyle(Style.mint)
                Text(model.data.mode).lineLimit(1).truncationMode(.tail)
                Image(systemName: model.active ? "lock.fill" : "chevron.down")
                    .font(.caption.bold()).foregroundStyle(.secondary)
            }.font(.subheadline.weight(.semibold)).padding(.horizontal, 16)
                .frame(minHeight: 52).charcoalButton()
        }.buttonStyle(.plain).disabled(!model.canEditModes)
            .accessibilityLabel("Focus mode, " + model.data.mode)
            .accessibilityIdentifier("mode.menu")
            .alert("Rename mode", isPresented: $renaming) {
                TextField("Mode name", text: $draft)
                Button("Cancel", role: .cancel) {}
                Button("Save") { model.renameMode(clean) }.disabled(!model.data.permits(clean, renaming: true))
            }
            .alert("Delete \(model.data.mode)?", isPresented: $deleting) {
                Button("Cancel", role: .cancel) {}
                Button("Delete mode", role: .destructive) {
                    if let first = model.data.modeNames.first(where: { $0 != model.data.mode }) {
                        model.switchMode(first, discard: true)
                    }
                }
            } message: { Text("This removes its app list. Past sessions stay in Activity.") }
    }
}
