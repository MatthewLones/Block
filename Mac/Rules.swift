import Foundation

struct Rules: Codable, Equatable {
    var apps = Set<String>()
    var savedSites: Set<String>?
    var strictBrowsers: Set<String>?
    var domains = Set<String>()

    static let suggestions = ["instagram.com", "x.com", "youtube.com"]
    static let presets = suggestions + ["reddit.com", "facebook.com", "netflix.com", "linkedin.com"]
    static let aliases = ["youtube.com":["youtu.be","youtube-nocookie.com"], "x.com":["twitter.com"]]
    var effectiveDomains: Set<String> {
        Set(domains.flatMap { [$0] + (Self.aliases[$0] ?? []) })
    }

    // Preserve catalog order within both groups. Filtering never changes the rules.
    static func ordered<T>(_ items: [T], chosen: Set<String>, only: Bool,
                           recent: String?, id: (T) -> String) -> [T] {
        let selected = items.filter { chosen.contains(id($0)) }
        var result = selected
        if let recent, let i = selected.firstIndex(where: { id($0) == recent }) {
            result.insert(result.remove(at:i), at:0)
        }
        if !only { result += items.filter { !chosen.contains(id($0)) } }
        return result
    }

    static func host(_ raw: String) -> String? {
        let input = raw.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        guard input.utf8.count <= 2048,
              let url = URL(string: input.contains("://") ? input : "https://" + input),
              ["http","https"].contains(url.scheme), url.user == nil, url.password == nil,
              var host = url.host?.lowercased() else { return nil }
        if host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return valid(host) ? host : nil
    }

    static func valid(_ domain: String) -> Bool {
        let labels = domain.split(separator:".",omittingEmptySubsequences:false)
        guard domain.utf8.count <= 253, labels.count >= 2, let last = labels.last,
              last.count >= 2, last.contains(where: { $0.isLetter }),
              !["local","localhost","arpa","internal","lan","home"].contains(String(last)) else { return false }
        return labels.allSatisfy { part in
            (1...63).contains(part.utf8.count) && part.first != "-" && part.last != "-" &&
            part.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
        }
    }

    func matches(_ address: String?) -> Bool {
        guard let address, let host = Self.host(address) else { return false }
        return effectiveDomains.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

// Deadlines belong to a focus session, independent of browser PID and tab state.
struct BrowserGuard {
    private(set) var session: Int?
    private(set) var used = Set<String>()
    private(set) var hidden = Set<String>()
    private(set) var repairs = [String:Date]()
    private var deadlines = [String:Date]()
    var next: Date? { deadlines.filter { !hidden.contains($0.key) }.values.min() }

    mutating func update(session start:Int?, watched:Set<String>, connected:Set<String>,
                         now:Date, previouslyUsed:Set<String> = []) {
        if start != session {
            self = BrowserGuard()
            session = start
            used = previouslyUsed
        }
        let missing = start == nil ? [] : watched.subtracting(connected)
        deadlines = deadlines.filter { missing.contains($0.key) }
        repairs = repairs.filter { missing.contains($0.key) && $0.value > now }
        for id in missing where deadlines[id] == nil { deadlines[id] = now.addingTimeInterval(3) }
        hidden = Set(deadlines.filter { $0.value <= now }.keys)
    }

    mutating func repair(_ id:String, now:Date) -> Bool {
        guard hidden.contains(id), used.insert(id).inserted else { return false }
        let until = now.addingTimeInterval(20)
        repairs[id] = until
        deadlines[id] = until
        hidden.remove(id)
        return true
    }
}
