import Foundation

struct CompanionState: Codable {
    var code: String?
    var mode: String?
    var started: Int?
    var updated: Int?
    var version: Int?
    var linked: Bool?
    var ok: Bool?
    var error: String?
    var nearby: Bool?
    var nearbyKey: String?
    var firstVersion: Int?

    // Local-only session boundary. A re-open may publish a newer revision
    // of the same session. Never let a request cross a stop/start boundary.
    func releases(start:Date?, first:Int?, latest:Int) -> Bool {
        guard let start, let first, let version, started == Int(start.timeIntervalSince1970) else { return false }
        return first > 0 && first <= version && version <= latest
    }
    func matchesRelease(_ request: CompanionState?) -> Bool {
        guard let request, let started, request.started == started,
              let marker = request.version, let version else { return false }
        return marker <= version && (firstVersion ?? marker) <= marker
    }


    func supersedes(_ other: CompanionState?) -> Bool {
        guard let version else { return false }
        return version > (other?.version ?? -1)
    }
}

enum CompanionTransport {
    struct Issue: LocalizedError {
        let status: Int
        let reason: String
        var errorDescription: String? { reason }
    }

    static func credential() -> String {
        (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
    }

    static func call(_ path: String, token: String, body: CompanionState = CompanionState()) async throws -> CompanionState {
        guard let base = Bundle.main.object(forInfoDictionaryKey: "FriendsService") as? String,
              base.hasPrefix("https://"), let url = URL(string: base + "/v1/" + path) else {
            throw Issue(status: 0, reason: "Set a sync service for this build.")
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              let reply = try? JSONDecoder().decode(CompanionState.self, from: data) else {
            throw Issue(status: 0, reason: "Service unavailable. Try again shortly.")
        }
        if http.statusCode != 200 {
            throw Issue(status: http.statusCode, reason: reply.error ?? "Connection failed.")
        }
        return reply
    }
}

enum DesktopInvite {
    static let prefix = "PUCK-DESKTOP-1:"
    static func code(_ raw: String) -> String? {
        guard raw.hasPrefix(prefix) else { return nil }
        let code = String(raw.dropFirst(prefix.count))
        guard code.utf8.count == 32, code.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        return code
    }
}
