import SwiftUI

@MainActor @Observable final class MacSync {
    static let shared = MacSync()
    private let location = URL.applicationSupportDirectory.appending(path: "mac-session.json")
    private struct Link: Codable {
        var key: String
        var revision: Int
        var nearbyKey: String?
        var verifiedAt: Date?
        var sessionStart: Date?
        var firstVersion: Int?
    }
    private var link: Link?
    var enabled: Bool { link != nil }
    private(set) var linked = false
    private(set) var offer: String?
    private(set) var expires: Date?
    private(set) var busy = false
    private(set) var message: String?
    private var lastSent: Date?
    private let incoming = LiveSession()
    private var watching:Date?
    private var lastCheck:Date?

    // Listen only while Block is visible during a session. On resume, check
    // the durable request as well, in case iOS suspended the socket.
    func watch(_ model:Model, visible:Bool) {
        incoming.stop()
        watching = nil
        guard visible, let start = model.data.started, let key = link?.key else { return }
        watching = start
        let origin = Bundle.main.object(forInfoDictionaryKey:"FriendsService") as? String ?? ""
        incoming.start(origin:origin,token:key) { [weak self, weak model] _ in
            guard let self, let model else { return }
            Task { await self.checkRelease(model) }
        }
        Task { await checkRelease(model) }
    }

    private func checkRelease(_ model:Model) async {
        guard let start = watching, start == model.data.started, let key = link?.key else { return }
        lastCheck = Date()
        guard let request = try? await CompanionTransport.call("pending-release", token:key),
              watching == start, model.data.started == start, let current = link, current.key == key,
              current.sessionStart == start,
              request.releases(start:start,first:current.firstVersion,latest:current.revision) else { return }
        incoming.stop()
        watching = nil
        model.recovery = false
        model.confirmUnlock = false
        model.end(emergency:true)
    }
    init() {
        if let raw = try? Data(contentsOf: location) { link = try? JSONDecoder().decode(Link.self, from: raw) }
    }

    private func write(_ item: Link) throws {
        try JSONEncoder().encode(item).write(to: location, options: [.atomic,.completeFileProtection])
        link = item
    }

    func begin(_ model: Model) async {
        guard !busy, !model.active else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            if link == nil { try write(Link(key: CompanionTransport.credential(), revision: 0)) }
            guard let link else { return }
            let response = try await CompanionTransport.call("offer", token: link.key)
            offer = response.code
            expires = Date().addingTimeInterval(300)
            await publish(model)
        } catch { message = error.localizedDescription }
    }

    func publish(_ model: Model, transition: Bool = false) async {
        guard var current = link else { return }
        current.revision += 1
        if current.sessionStart != model.data.started {
            current.sessionStart = model.data.started
            current.firstVersion = model.active ? current.revision : nil
        }
        do {
            try write(current)
            let state = CompanionState(mode: model.active ? model.data.mode : nil,
                                       started: model.data.started.map { Int($0.timeIntervalSince1970) },
                                       version: current.revision, firstVersion: current.firstVersion)
            // The first authenticated sync provisions the pair. Revalidate at
            // least every 12 hours and whenever a pairing offer is outstanding.
            if !busy, offer == nil,
               (transition || Date().timeIntervalSince(current.verifiedAt ?? .distantPast) < 43200),
               let key = NearbyWire.key(current.nearbyKey) {
                let delivered = await NearbySend.send(state,key:key)
                guard link?.revision == current.revision else { return }
                if delivered && Date().timeIntervalSince(current.verifiedAt ?? .distantPast) < 43200 {
                    linked = true
                    message = nil
                    lastSent = Date()
                    return
                }
            }
            var remote = state
            remote.nearby = true
            let reply = try await CompanionTransport.call("publish", token: current.key, body: remote)
            guard link?.revision == current.revision else { return }
            linked = reply.linked == true
            current.nearbyKey = linked && reply.code == nil ? reply.nearbyKey : nil
            current.verifiedAt = linked ? Date() : nil
            try write(current)
            if linked && reply.code == nil { offer = nil; expires = nil }
            if let deadline = expires, deadline <= Date() { offer = nil; expires = nil }
            lastSent = Date()
            message = nil
        } catch {
            guard link?.revision == current.revision, !Task.isCancelled else { return }
            if (error as? CompanionTransport.Issue)?.status == 401 {
                linked = false
                current.nearbyKey = nil
                current.verifiedAt = nil
                try? write(current)
                message = "Pair your Mac again."
            } else { message = "Mac sync paused. Check your connection." }
        }
    }

    func retry(_ model: Model) async {
        if watching != nil && (!incoming.connected || Date().timeIntervalSince(lastCheck ?? .distantPast) >= 120) {
            await checkRelease(model)
        }
        if message != nil || (model.active && Date().timeIntervalSince(lastSent ?? .distantPast) > 1800) {
            await publish(model)
        }
    }

    func disconnect() async -> Bool {
        guard let current = link else { return true }
        busy = true
        defer { busy = false }
        do {
            _ = try await CompanionTransport.call("unpair", token: current.key)
            try FileManager.default.removeItem(at: location)
            incoming.stop()
            watching = nil
            link = nil
            lastSent = nil
            linked = false
            message = nil
            offer = nil
            expires = nil
            return true
        } catch { message = "Connect to the internet to disconnect this Mac."; return false }
    }
}

struct MacPanel: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var sync = MacSync.shared
    var body: some View {
        VStack(spacing: 18) {
            PanelHeader(title: "Connect Mac") { dismiss() }
            ScrollView {
                VStack(spacing: 24) {
                    Image(systemName: "laptopcomputer.and.iphone").font(.system(size: 54)).foregroundStyle(Style.mint)
                        .padding(.top, 20)
                    if let code = sync.offer, let deadline = sync.expires, deadline > Date() {
                        VStack(spacing: 10) {
                            Text(code).tracking(2).font(.system(size: 27, weight: .semibold, design: .monospaced))
                                .lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Style.mint)
                            Text(timerInterval: min(Date(),deadline)...deadline, countsDown: true)
                                .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        }.plate()
                        Text("Enter this code in Block for Mac. Pairing another Mac replaces the previous one.")
                    } else if sync.linked {
                        Text("Mac connected").font(Style.heading(32))
                        Text("Allow Local Network on both devices for nearby sync. Block uses Cloudflare when your Mac is out of reach.")
                    } else {
                        Text("Sync directly nearby or through Cloudflare when away. App and website lists stay on each device.")
                    }
                    if sync.enabled {
                        Text("Your paired Mac can request an emergency unlock. If your iPhone is asleep, open Block to finish.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if let error = sync.message { Text(error).font(.footnote).foregroundStyle(Style.mint) }
                    if !model.active {
                        Action(sync.enabled ? "New pairing code" : "Get pairing code", "laptopcomputer") {
                            Task { await sync.begin(model) }
                        }.disabled(sync.busy)
                        if sync.enabled {
                            Button("Disconnect Mac") { Task { _ = await sync.disconnect() } }.foregroundStyle(.secondary)
                        }
                    }
                }.multilineTextAlignment(.center)
            }
        }.padding(.horizontal, 20).padding(.bottom, 20)
            .task {
                while !Task.isCancelled {
                    if sync.enabled && !sync.busy { await sync.publish(model) }
                    do { try await Task.sleep(for: .seconds(7)) } catch { break }
                }
            }
    }
}
