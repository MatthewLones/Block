import Foundation
import FamilyControls
import ManagedSettings

/// Apple's picker vends independent sets of opaque tokens. Record which items
/// appeared in the same edit as a newly selected category. Never inspect labels
/// or use these presentation groups to decide what gets shielded.
struct CategoryGroup: Codable {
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
        var result = existing.filter { new.categoryTokens.contains($0.category) }
        for i in result.indices {
            result[i].apps.formIntersection(new.applicationTokens)
            result[i].sites.formIntersection(new.webDomainTokens)
        }
        let added = new.categoryTokens.subtracting(old.categoryTokens)
        if added.count == 1, let category = added.first,
           old.categoryTokens.isSubset(of: new.categoryTokens) {
            result.append(Self(category: category,
                               apps: new.applicationTokens.subtracting(old.applicationTokens),
                               sites: new.webDomainTokens.subtracting(old.webDomainTokens)))
        }
        return result
    }
}

// The picker can publish the category and its members through separate binding
// writes. Coalesce the short burst belonging to one tap, never two categories.
struct PickerChanges {
    private var before: FamilyActivitySelection?
    private var began: TimeInterval = 0
    private var previousGroups = [CategoryGroup]()

    mutating func apply(_ groups: [CategoryGroup], from old: FamilyActivitySelection,
                        to next: FamilyActivitySelection, at now: TimeInterval) -> [CategoryGroup] {
        let anotherCategory = before.map {
            !next.categoryTokens.subtracting(old.categoryTokens).isEmpty && old.categoryTokens != $0.categoryTokens
        } ?? false
        let removing = !old.categoryTokens.isSubset(of: next.categoryTokens)
            || !old.applicationTokens.isSubset(of: next.applicationTokens)
            || !old.webDomainTokens.isSubset(of: next.webDomainTokens)
        let newTap = before == nil || now - began > 0.12 || anotherCategory || removing
        if newTap {
            before = old
            previousGroups = groups
            began = now
        }
        let result = CategoryGroup.updated(previousGroups, from: before ?? old, to: next)
        if removing { before = nil }
        return result
    }
}

extension CategoryGroup {
    static func resolved(_ groups: [Self], selection: FamilyActivitySelection, known: [Self]) -> [Self] {
        var result = groups.filter { selection.categoryTokens.contains($0.category) }
        var remainingApps = selection.applicationTokens.subtracting(result.flatMap(\.apps))
        var remainingSites = selection.webDomainTokens.subtracting(result.flatMap(\.sites))
        for category in selection.categoryTokens {
            let matches = known.filter { $0.category == category }
            guard !matches.isEmpty, !result.contains(where: { $0.category == category && $0.custom == true }) else { continue }
            let apps = remainingApps.intersection(matches.flatMap(\.apps)).subtracting(known.filter { $0.category != category }.flatMap(\.apps))
            let sites = remainingSites.intersection(matches.flatMap(\.sites)).subtracting(known.filter { $0.category != category }.flatMap(\.sites))
            if let i = result.firstIndex(where: { $0.category == category }) {
                result[i].apps.formUnion(apps)
                result[i].sites.formUnion(sites)
            } else if !apps.isEmpty || !sites.isEmpty {
                result.append(Self(category: category, apps: apps, sites: sites, emoji: matches.first?.emoji))
            }
            remainingApps.subtract(apps)
            remainingSites.subtract(sites)
        }
        return result
    }
}
