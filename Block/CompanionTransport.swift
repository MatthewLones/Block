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
