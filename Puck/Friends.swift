import Foundation
import UIKit

struct Friend: Codable, Identifiable, Equatable {
    let code, name, status: String
    let days: Int
    let photo: Data?
    var username: String?
    var activity: FocusActivity?
    var stats: FriendStats?
    var liveSeconds: Int?
    var liveUntil: Date?
    var id: String { code }
    var image: UIImage? {
        guard let photo, photo.count <= 33000, let image = UIImage(data: photo),
              image.size.width <= 512, image.size.height <= 512 else { return nil }
        return image
    }
}

// Eight base-32 characters represent the full existing 40-bit invite code.
// Keep codes distinct from usernames with a leading # when copied.
enum FriendID {
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static func short(_ code: String) -> String {
        guard code.count == 10, let number = UInt64(code, radix: 16) else { return code }
        return String((0..<8).reversed().map { alphabet[Int((number >> ($0 * 5)) & 31)] })
    }
    static func legacy(_ raw: String) -> String? {
        let upper = raw.uppercased()
        if upper.count == 10, upper.allSatisfy({ "0123456789ABCDEF".contains($0) }) { return upper }
        guard upper.hasPrefix("#"), upper.count == 9 else { return nil }
        var n: UInt64 = 0
        for char in upper.dropFirst() {
            guard let index = alphabet.firstIndex(of: char) else { return nil }
            n = n * 32 + UInt64(index)
        }
        return String(format: "%010llX", n)
    }
    static func handle(_ raw: String) -> String? {
        let name = raw.hasPrefix("@") ? String(raw.dropFirst()) : raw
        guard name.range(of: #"^[A-Za-z][A-Za-z0-9_]{2,19}$"#, options: .regularExpression) != nil,
              name.utf8.allSatisfy({ $0 < 128 && $0 > 32 }) else { return nil }
        return name.lowercased()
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
        var username: String?
        var sharing: Bool?
        var shareStats: Bool?
        var shareLive: Bool?
    }
    private struct ActivityWrite: Encodable {
        var enabled: Bool?
        var endDay: Int?
        var minutes: [Int]?
        var stats: FriendStats?
    }
    private struct ResultBody: Decodable {
        var code: String?
        var username: String?
        var people: [Friend]?
        var error: String?
        var ok: Bool?
    }
    private struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
    private let session = URLSession(configuration: .ephemeral)
    private let url = URL.applicationSupportDirectory.appending(path: "friend-account.json")
    private var account: Account?
    private var lastSent: Streak?
    private var lastActivity: FocusActivity?
    var sharing: Bool { account?.sharing == true }
    var sharingStats: Bool { sharing && account?.shareStats == true }
    private var sentStats: FriendStats?
    private var cachedStats: (count: Int, calendar: Calendar, value: FriendStats)?

    private func stats(_ model: Model) -> FriendStats {
        let count = model.data.history.count
        if let cachedStats, cachedStats.count == count, cachedStats.calendar == model.book.calendar {
            return cachedStats.value
        }
        let report = FocusReport(book: model.book, history: model.data.history, now: Date(), started: nil)
        let value = FriendStats.summary(report, activeDays: model.book.totals.count)
        cachedStats = (count, model.book.calendar, value)
        return value
    }
    var sharingLive: Bool { account?.shareLive == true }
    private var lastLive: Bool?
    private var refreshLive = Date.distantPast
    private var publishingLive = false
    private var changingLive = false

    func setLive(_ enabled: Bool, model: Model) async -> Bool {
        guard !changingLive, !deleting, account != nil else { return false }
        changingLive = true
        defer { changingLive = false }
        do {
            while publishingLive { try await Task.sleep(for: .milliseconds(50)) }
            // Revoke on the server before confirming an opt-out.
            if !enabled { try await writeLive(false) }
            guard var updated = account else { return false }
            updated.shareLive = enabled
            try store(updated)
            if enabled { lastLive = nil; Task { await self.publishLive(model) } }
            return true
        } catch { report(error); return false }
    }

    private func writeLive(_ active: Bool) async throws {
        let body = try JSONEncoder().encode(["active":active])
        guard try await send("presence", body:body).ok == true else { throw Problem("Couldn’t update live status.") }
        lastLive = active
        refreshLive = Date().addingTimeInterval(60)
    }

    func publishLive(_ model: Model) async {
        guard sharingLive, !deleting, !changingLive, !publishingLive else { return }
        publishingLive = true
        defer { publishingLive = false }
        while sharingLive && !changingLive && !deleting &&
            (lastLive != model.active || (model.active && refreshLive <= Date())) {
            do { try await writeLive(model.active) }
            catch { lastLive = nil; return }
        }
    }

    private var updating = false
    private var needsUpdate = false
    private var deleting = false
    private(set) var busy = false
    private var remote: [Friend] = []
    #if DEBUG
    private static let demo = [
        Friend(code: "sample-1", name: "Alex", status: "received", days: 4, photo: nil, username: "alex_runs"),
        Friend(code: "sample-2", name: "Alex", status: "received", days: 12, photo: nil, username: "alex_reads"),
        Friend(code: "sample-3", name: "Sam", status: "received", days: 7, photo: nil, username: "sam_studies")
    ]
    private var samples: [Friend] = []
    func resetSamples(show: Bool) {
        samples = show ? Self.demo : []
        UserDefaults.standard.set(!show, forKey: "hidePuckSamples")
    }
    #endif
    var people: [Friend] {
        #if DEBUG
        return remote + samples
        #else
        return remote
        #endif
    }
    var username: String? { account?.username }
    var message: String?
    var code: String? { account?.code }
    var enrolled: Bool { account != nil }

    private init() {
        #if DEBUG
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-uiTest") { samples = Self.demo }
        #endif
        #endif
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

    func join(_ model: Model, username: String) async {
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
            let claim = try await send("username", body: JSONEncoder().encode(["username": username]))
            guard claim.username == username else { throw Problem("Couldn’t save your username.") }
            owner.username = username
            try store(owner)
            try await fetch()
        } catch { report(error) }
    }

    private func activity(_ model: Model) -> FocusActivity {
        let now = Date()
        return .snapshot(model.book.including(model.data.started, now: now), now: now)
    }

    func setSharing(_ enabled: Bool, highlights: Bool, model: Model) async -> Bool {
        guard !busy, !deleting, code != nil else { return false }
        busy = true
        message = nil
        defer { busy = false }
        do {
            let snapshot = enabled ? activity(model) : nil
            let totals = enabled && highlights ? stats(model) : nil
            let value = ActivityWrite(enabled: enabled, endDay: snapshot?.endDay, minutes: snapshot?.minutes, stats: totals)
            let result = try await send("activity", body: JSONEncoder().encode(value))
            guard result.ok == true, var owner = account else { return false }
            owner.sharing = enabled
            owner.shareStats = totals != nil
            sentStats = totals
            try store(owner)
            lastActivity = snapshot
            return true
        } catch { report(error); return false }
    }

    func update(_ model: Model) async {
        guard code != nil, !deleting else { return }
        if updating { needsUpdate = true; return }
        updating = true
        defer { updating = false }
        repeat {
            needsUpdate = false
            let value = payload(model)
            guard !value.name.isEmpty, !deleting else { return }
            do {
                if value != lastSent {
                    _ = try await send("sync", body: JSONEncoder().encode(value))
                    lastSent = value
                }
                if sharing && !deleting {
                    let snapshot = activity(model)
                    let totals = sharingStats ? stats(model) : nil
                    if snapshot != lastActivity || totals != sentStats {
                        let write = ActivityWrite(endDay: snapshot.endDay, minutes: snapshot.minutes, stats: totals)
                        _ = try await send("activity", body: JSONEncoder().encode(write))
                        if sharing { lastActivity = snapshot; sentStats = totals }
                    }
                }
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
        if let list = result.people {
            remote = list.map { person in
                var row = person
                row.liveUntil = nil
                if row.status == "friend", let seconds = row.liveSeconds, (1...180).contains(seconds) {
                    row.liveUntil = Date().addingTimeInterval(Double(seconds))
                }
                return row
            }
        }
        if let handle = result.username, var owner = account, owner.username != handle {
            owner.username = handle
            try store(owner)
        }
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
        #if DEBUG
        if code.hasPrefix("sample-") {
            guard let index = samples.firstIndex(where: { $0.code == code }) else { return false }
            let person = samples[index]
            if ["remove","block","report"].contains(action) { samples.remove(at: index) }
            else if action == "accept" {
                let activity = FocusActivity.sample(days: person.days)
                let recent = activity.minutes.reduce(0, +) * 60
                let stats = FriendStats(seconds: recent + 180000, days: activity.activeDays + 44,
                                        sessions: 155 + person.days * 3, longest: 7100 + person.days * 60,
                                        bestWeek: 69300 + person.days * 600, streak: 15 + person.days)
                samples[index] = Friend(code: code, name: person.name, status: "friend", days: person.days,
                                        photo: nil, username: person.username, activity: activity, stats: stats, liveUntil: .distantFuture)
            } else { return false }
            return true
        }
        #endif
        busy = true
        defer { busy = false }
        message = nil
        do {
            var target = ["code": code]
            if action == "request" {
                if let old = FriendID.legacy(code) { target = ["code": old] }
                else if let handle = FriendID.handle(code) { target = ["username": handle] }
                else { throw Problem("Check the username or code.") }
            }
            let body = try JSONEncoder().encode(target)
            guard try await send(action, body: body).ok == true else { return false }
            try await fetch()
            return true
        } catch { report(error); return false }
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
            remote = []
            lastLive = nil
            lastSent = nil
            lastActivity = nil
            sentStats = nil
            cachedStats = nil
            message = nil
            return true
        } catch { report(error); return false }
    }
}
