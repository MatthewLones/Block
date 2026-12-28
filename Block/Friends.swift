import Foundation
import UIKit

struct Friend: Codable, Identifiable, Equatable {
    let code, name, status: String
    let days: Int
    let photo: Data?
    let canSend, allows, notice: Int?
    var id: String { code }
    var image: UIImage? {
        guard let photo, photo.count <= 33000, let image = UIImage(data: photo),
              image.size.width <= 512, image.size.height <= 512 else { return nil }
        return image
    }
}

struct Streak: Codable, Equatable {
    let name: String
    let days, expires: Int
    let photo: Data?

    init(name: String, book: DayBook, now: Date, photo: Data?) {
        self.name = name
        self.photo = photo
        let today = book.calendar.startOfDay(for: now)
        days = book.streak(now: now)
        // A streak through yesterday remains current until the end of today.
        expires = Int(book.offset(today, by: book.totals[today] == nil ? 1 : 2).timeIntervalSince1970)
    }
}

@MainActor @Observable final class Friends {
    static let shared = Friends()
    private struct Account: Codable {
        var token: String
        var code: String?
    }
    private struct ResultBody: Decodable {
        var code: String?
        var people: [Friend]?
        var error: String?
        var ok: Bool?
        var photo: Data?
    }
    private struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
    private let session = URLSession(configuration: .ephemeral)
    private let url = URL.applicationSupportDirectory.appending(path: "friend-account.json")
    private var account: Account?
    private var lastSent: Streak?
    private var updating = false
    private var needsUpdate = false
    private var deleting = false
    private(set) var busy = false
    private(set) var people: [Friend] = []
    var message: String?
    var code: String? { account?.code }
    var enrolled: Bool { account != nil }

    private init() {
        if let raw = try? Data(contentsOf: url) { account = try? JSONDecoder().decode(Account.self, from: raw) }
    }

    private func store(_ value: Account) throws {
        try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtection])
        account = value
    }

    private func send(_ path: String, body: Data = Data("{}".utf8)) async throws -> ResultBody {
        guard let root = Bundle.main.object(forInfoDictionaryKey: "FriendsService") as? String,
              root.hasPrefix("https://"), let endpoint = URL(string: root + "/v1/" + path),
              let token = account?.token else { throw Problem("Friends is unavailable in this build.") }
        var request = URLRequest(url: endpoint, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard token == account?.token else { throw CancellationError() }
        guard let http = response as? HTTPURLResponse,
              let result = try? JSONDecoder().decode(ResultBody.self, from: data) else {
            throw Problem("Friends is temporarily unavailable.")
        }
        if path == "delete" && http.statusCode == 401 { return ResultBody(ok: true) }
        guard http.statusCode == 200 else { throw Problem(result.error ?? "Please try again.") }
        return result
    }

    private func payload(_ model: Model) -> Streak {
        let now = Date()
        return Streak(name: UserDefaults.standard.string(forKey: "profileName") ?? "",
                      book: model.book.including(model.data.started, now: now), now: now,
                      photo: LocalProfile.shared.thumbnail)
    }

    func join(_ model: Model) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        message = nil
        do {
            let value = payload(model)
            guard !value.name.isEmpty else { throw Problem("Choose a name first.") }
            if account == nil {
                let token = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
                try store(Account(token: token))
            }
            let result = try await send("join", body: JSONEncoder().encode(value))
            guard var owner = account, let code = result.code else { throw Problem("Couldn’t create a friend code.") }
            owner.code = code
            try store(owner)
            lastSent = value
            try await fetch()
        } catch { report(error) }
    }

    func update(_ model: Model) async {
        guard code != nil, !deleting else { return }
        if updating { needsUpdate = true; return }
        updating = true
        defer { updating = false }
        repeat {
            needsUpdate = false
            let value = payload(model)
            guard value != lastSent, !value.name.isEmpty, !deleting else { return }
            do {
                _ = try await send("sync", body: JSONEncoder().encode(value))
                lastSent = value
            } catch {
                report(error)
                if needsUpdate { Task { await self.update(model) } }
                return
            }
        } while needsUpdate
    }

    private func report(_ error: Error) {
        if !Task.isCancelled && !(error is CancellationError) {
            message = (error as? Problem)?.errorDescription ?? "Couldn’t connect. Try again."
        }
    }

    private func fetch() async throws {
        let result = try await send("list")
        if let list = result.people { people = list }
    }

    func refresh(_ model: Model) async {
        guard code != nil, !busy, !deleting else { return }
        message = nil
        await update(model)
        do { try await fetch() } catch { report(error) }
    }

    @discardableResult
    func change(_ action: String, code: String) async -> Bool {
        guard !busy, !deleting else { return false }
        busy = true
        defer { busy = false }
        message = nil
        do {
            let body = try JSONEncoder().encode(["code": code])
            guard try await send(action, body: body).ok == true else { return false }
            try await fetch()
            return true
        } catch { report(error); return false }
    }

    func allowRecovery(from friend: Friend) async {
        guard !busy else { return }
        struct Permission: Encodable { let code: String; let allow: Bool }
        busy = true
        defer { busy = false }
        message = nil
        do {
            _ = try await send("consent",body:JSONEncoder().encode(Permission(code:friend.code,allow:friend.allows != 1)))
            try await fetch()
        } catch { report(error) }
    }

    func sendRecovery(_ image: Data, to codes: [String]) async -> Bool {
        struct Notice: Encodable { let photo: Data; let codes: [String] }
        guard !codes.isEmpty, codes.count <= 10, !busy else { return false }
        busy = true
        defer { busy = false }
        message = nil
        do {
            let reply = try await send("notice", body: JSONEncoder().encode(Notice(photo:image, codes:codes)))
            return reply.ok == true
        } catch { report(error); return false }
    }

    func readNotice(_ code: String) async -> UIImage? {
        do {
            let reply = try await send("read-notice", body:JSONEncoder().encode(["code":code]))
            guard let data = reply.photo, data.count <= 33000, let image = UIImage(data:data),
                  image.size.width <= 512, image.size.height <= 512 else { return nil }
            return image
        } catch { report(error); return nil }
    }

    func erase() async -> Bool {
        guard account != nil else { return true }
        guard !busy, !deleting else { return false }
        deleting = true
        defer { deleting = false }
        do {
            guard try await send("delete").ok == true else { return false }
            try FileManager.default.removeItem(at: url)
            account = nil
            people = []
            lastSent = nil
            message = nil
            return true
        } catch { report(error); return false }
    }
}
