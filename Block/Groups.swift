import FamilyControls
import ManagedSettings

/// Apple's picker vends independent sets of opaque tokens. Record which items
/// appeared in the same edit as a newly selected category. Never inspect labels
/// or use these presentation groups to decide what gets shielded.
struct CategoryGroup: Codable {
    var category: ActivityCategoryToken
    var apps: Set<ApplicationToken>
    var sites: Set<WebDomainToken>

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
