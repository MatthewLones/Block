import Foundation

struct Rules: Codable, Equatable {
    var apps = Set<String>()
    var browsers = false
    var domains = Set<String>()
    var strict = false

    static func host(_ raw: String) -> String? {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let url = URL(string: input.contains("://") ? input : "https://" + input),
              ["http","https"].contains(url.scheme), url.user == nil, url.password == nil,
              var host = url.host?.lowercased(), host.contains("."), !host.contains("%") else { return nil }
        if host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        guard !host.split(separator: ".", omittingEmptySubsequences: false).contains(where: { $0.isEmpty }) else { return nil }
        return host
    }

    func matches(_ address: String?) -> Bool {
        guard !domains.isEmpty else { return false }
        guard let address, let host = Self.host(address) else { return strict }
        return domains.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}
