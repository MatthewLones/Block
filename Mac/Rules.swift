import Foundation

struct Rules: Codable, Equatable {
    var apps = Set<String>()
    var browsers = false
    var domains = Set<String>()

    static let suggestions = ["instagram.com", "x.com", "youtube.com"]
    static let aliases = ["youtube.com":["youtu.be","youtube-nocookie.com"], "x.com":["twitter.com"]]
    var effectiveDomains: Set<String> {
        Set(domains.flatMap { [$0] + (Self.aliases[$0] ?? []) })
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
