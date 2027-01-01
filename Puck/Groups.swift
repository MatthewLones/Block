import Foundation
import FamilyControls
import ManagedSettings

/// Apple's picker vends independent sets of opaque tokens. Record which items
/// appeared in the same edit as a newly selected category. Never inspect labels
/// or use these presentation groups to decide what gets shielded.
struct CategoryGroup: Codable, Equatable {
    var category: ActivityCategoryToken
    var apps: Set<ApplicationToken>
    var sites: Set<WebDomainToken>

    var emoji: String?
    var custom: Bool?

    // Moving an item only changes how the selection is displayed.
    static func assign(_ group: Self, in groups: [Self], selection: FamilyActivitySelection) -> [Self] {
        var target = group
        target.custom = true
        target.apps.formIntersection(selection.applicationTokens)
        target.sites.formIntersection(selection.webDomainTokens)
        var rest = groups.filter { $0.category != target.category }
        for i in rest.indices {
            rest[i].apps.subtract(target.apps)
            rest[i].sites.subtract(target.sites)
        }
        return rest + [target]
    }

    static func updated(_ existing: [Self], from old: FamilyActivitySelection,
                        to new: FamilyActivitySelection) -> [Self] {
        var result = existing.filter {
            new.categoryTokens.contains($0.category) || !$0.apps.isDisjoint(with: new.applicationTokens)
        }
        for i in result.indices {
            result[i].apps.formIntersection(new.applicationTokens)
            result[i].sites.formIntersection(new.webDomainTokens)
        }
        let added = new.categoryTokens.subtracting(old.categoryTokens)
        if added.count == 1, let category = added.first,
           old.categoryTokens.isSubset(of: new.categoryTokens) {
            let apps = new.applicationTokens.subtracting(old.applicationTokens)
            let sites = new.webDomainTokens.subtracting(old.webDomainTokens)
            if let index = result.firstIndex(where: { $0.category == category }) {
                result[index].apps.formUnion(apps)
                result[index].sites.formUnion(sites)
            } else {
                result.append(Self(category: category, apps: apps, sites: sites))
            }
        }
        return result
    }
}

// The picker can send member and category changes separately in either
// order. An intervening edit breaks the association. Never use these
// presentation hints to infer additional apps to block.
struct PickerChanges {
    private var pendingCategory: ActivityCategoryToken?
    private var pendingMembers: FamilyActivitySelection?
    private var removed = [CategoryGroup]()
    private var pendingRemoval: ActivityCategoryToken?
    private var pendingRemovedMembers: Set<ApplicationToken> = []

    mutating func apply(_ groups: [CategoryGroup], from old: FamilyActivitySelection,
                        to next: FamilyActivitySelection) -> [CategoryGroup] {
        let added = next.categoryTokens.subtracting(old.categoryTokens)
        let apps = next.applicationTokens.subtracting(old.applicationTokens)
        let sites = next.webDomainTokens.subtracting(old.webDomainTokens)
        let removedCategories = old.categoryTokens.subtracting(next.categoryTokens)
        let removing = !removedCategories.isEmpty || !old.applicationTokens.isSubset(of: next.applicationTokens)
            || !old.webDomainTokens.isSubset(of: next.webDomainTokens)
        if !removing && added.isEmpty && apps.isEmpty && sites.isEmpty { return groups }

        let lastCategory = pendingCategory
        let lastMembers = pendingMembers
        let lastRemoval = pendingRemoval
        let lastRemovedMembers = pendingRemovedMembers
        pendingRemoval = nil
        pendingRemovedMembers = []
        pendingCategory = nil
        pendingMembers = nil
        var result = CategoryGroup.updated(groups, from: old, to: next)
        if removing {
            // A deselection can reveal the membership of an old folder that
            // predates grouping. Also learn it when the picker splits the edit.
            let gone = old.applicationTokens.subtracting(next.applicationTokens)
            if added.isEmpty && apps.isEmpty && sites.isEmpty {
                if removedCategories.count == 1, let category = removedCategories.first {
                    let members = gone.isEmpty ? lastRemovedMembers : gone
                    if members.isEmpty { pendingRemoval = category }
                    removed.append(CategoryGroup(category: category, apps: members,
                        sites: old.webDomainTokens.subtracting(next.webDomainTokens),
                        emoji: groups.first(where: { $0.category == category })?.emoji))
                } else if removedCategories.isEmpty && gone.count > 1 {
                    if let lastRemoval, let index = removed.lastIndex(where: { $0.category == lastRemoval }) {
                        removed[index].apps.formUnion(gone)
                    } else {
                        pendingRemovedMembers = gone
                    }
                }
            }
        } else if added.count == 1, let category = added.first, apps.isEmpty {
            if let before = lastMembers {
                result = CategoryGroup.updated(groups, from: before, to: next)
            } else {
                pendingCategory = category
            }
        } else if added.isEmpty, apps.count > 1 {
            if let category = lastCategory, let index = result.firstIndex(where: { $0.category == category }) {
                result[index].apps.formUnion(apps)
                result[index].sites.formUnion(sites)
            } else {
                pendingMembers = old
            }
        } else if added.isEmpty && apps.isEmpty && !sites.isEmpty {
            pendingCategory = lastCategory
            pendingMembers = lastMembers
        }
        return removed.isEmpty ? result : CategoryGroup.resolved(result, selection: next, known: removed)
    }
}

extension CategoryGroup {
    static func resolved(_ groups: [Self], selection: FamilyActivitySelection, known: [Self]) -> [Self] {
        // A folder can also represent just a subset of a category. Never add a shield here.
        var result = updated(groups, from: selection, to: selection)
        var remainingApps = selection.applicationTokens.subtracting(result.flatMap(\.apps))
        var remainingSites = selection.webDomainTokens.subtracting(result.flatMap(\.sites))
        var seen = Set<ActivityCategoryToken>()
        for category in known.map(\.category) where seen.insert(category).inserted {
            let matches = known.filter { $0.category == category }
            guard !matches.isEmpty, !result.contains(where: { $0.category == category && $0.custom == true }) else { continue }
            let apps = remainingApps.intersection(matches.flatMap(\.apps)).subtracting(known.filter { $0.category != category }.flatMap(\.apps))
            let sites = remainingSites.intersection(matches.flatMap(\.sites)).subtracting(known.filter { $0.category != category }.flatMap(\.sites))
            if let i = result.firstIndex(where: { $0.category == category }) {
                result[i].apps.formUnion(apps)
                result[i].sites.formUnion(sites)
            } else if !apps.isEmpty || (selection.categoryTokens.contains(category) && !sites.isEmpty) {
                result.append(Self(category: category, apps: apps, sites: sites, emoji: matches.first?.emoji))
            }
            remainingApps.subtract(apps)
            remainingSites.subtract(sites)
        }
        return result
    }
}

extension PuckData {
    // Take one snapshot before walking the modes so the order doesn't influence
    // the result. Only display metadata changes, never any Screen Time selections.
    mutating func refreshFolders(previous: [CategoryGroup] = []) {
        var modes = otherModes ?? []
        let evidence = (groups ?? []) + modes.flatMap { $0.groups ?? [] } + previous
        guard !evidence.isEmpty else { return }
        groups = CategoryGroup.resolved(groups ?? [], selection: selection, known: evidence)
        for index in modes.indices {
            let mode = modes[index]
            modes[index].groups = CategoryGroup.resolved(mode.groups ?? [], selection: mode.selection, known: evidence)
        }
        if !modes.isEmpty { otherModes = modes }
    }
}
