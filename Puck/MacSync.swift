import SwiftUI
import VisionKit
import AVFoundation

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

    // Listen only while Puck is visible during a session. On resume, check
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
        model.end(emergency:true)
    }
    init() {
        #if DEBUG && targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-uiTest") && args.contains("-macLinked") { linked = true; return }
        #endif
        if let raw = try? Data(contentsOf: location) { link = try? JSONDecoder().decode(Link.self, from: raw) }
    }

    private func write(_ item: Link) throws {
        try JSONEncoder().encode(item).write(to: location, options: [.atomic,.completeFileProtection])
        link = item
    }

    func scan(_ code: String, model: Model) async {
        guard !model.active, !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            if link == nil { try write(Link(key: CompanionTransport.credential(), revision: 0)) }
            guard let key = link?.key else { return }
            let reply = try await CompanionTransport.call("scan", token: key, body: .init(code: code, nearby: true))
            guard reply.linked == true, var current = link, current.key == key else { return }
            current.nearbyKey = reply.nearbyKey
            current.verifiedAt = Date()
            try write(current)
            offer = nil
            expires = nil
            linked = true
            await publish(model)
        } catch { message = error.localizedDescription }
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
        guard !disconnecting, var current = link else { return }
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
                let phones = model.active ? model.data.recoveryContacts?.map(\.phone) : nil
                let delivered = await NearbySend.send(state,key:key,recoveryPhones:phones)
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

    private var disconnecting = false
    func disconnect() async -> Bool {
        guard let current = link else { return true }
        guard !busy else { return false }
        disconnecting = true
        defer { disconnecting = false }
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

private struct PairingDevices: View {
    let linked: Bool
    let width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduced

    private let rim = LinearGradient(
        colors: [Color(white: 0.76), Color(white: 0.32), Color(white: 0.55)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    private func display(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return shape.fill(LinearGradient(
            colors: [Color(red: 0.16, green: 0.26, blue: 0.27), Color(red: 0.07, green: 0.10, blue: 0.12)],
            startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.strokeBorder(.black.opacity(0.85), lineWidth: 5))
            .overlay(shape.strokeBorder(rim, lineWidth: 1.6))
    }

    private var laptop: some View {
        VStack(spacing: -3) {
            ZStack {
                display(radius: 13)
                TurningPuck(locked: false, progress: 1)
                    .frame(width: 208, height: 208).scaleEffect(0.49)
                    .frame(width: 106, height: 106)
                    .shadow(color: .black.opacity(0.38), radius: 8, y: 7)
                Capsule().fill(.black).frame(width: 29, height: 6)
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, 3)
            }.frame(width: 220, height: 143)
            Capsule().fill(LinearGradient(colors: [.white.opacity(0.9), Color(white: 0.46), Color(white: 0.26)],
                                          startPoint: .top, endPoint: .bottom))
                .frame(width: 254, height: 9)
                .overlay(alignment: .top) {
                    Capsule().fill(.black.opacity(0.38)).frame(width: 39, height: 4)
                }
        }
    }

    var body: some View {
        ZStack {
            // Fade to transparent inside the circle, even on a narrow screen.
            Circle().fill(RadialGradient(colors: [Style.mint.opacity(0.22), Style.mint.opacity(0)],
                                         center: .center, startRadius: 12, endRadius: 158))
                .frame(width: 320, height: 320)
            Ellipse().fill(.black.opacity(0.45)).frame(width: 246, height: 14)
                .blur(radius: 11).offset(y: 78)
            laptop.offset(x: -13, y: -7)
            ZStack {
                display(radius: 14)
                Capsule().fill(.black).frame(width: 16, height: 4)
                    .frame(maxHeight: .infinity, alignment: .top).padding(.top, 8)
                Image(systemName: linked ? "checkmark.circle.fill" : "qrcode.viewfinder")
                    .font(.system(size: 27, weight: .semibold)).foregroundStyle(Style.mint)
                    .id(linked).transition(reduced ? .opacity : .scale.combined(with: .opacity))
                    .animation(reduced ? nil : .spring(response: 0.38, dampingFraction: 0.7), value: linked)
                Capsule().fill(.white.opacity(0.6)).frame(width: 19, height: 2)
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 8)
            }.frame(width: 61, height: 119)
                .shadow(color: .black.opacity(0.55), radius: 10, x: -6, y: 6)
                .offset(x: 103, y: 28)
        }
        .frame(width: 320, height: 204)
        .scaleEffect(width / 320)
        .frame(width: width, height: width * 204 / 320)
        .accessibilityHidden(true)
    }
}

struct MacPanel: View {
    var onboarding = false
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var sync = MacSync.shared
    @State private var copied = false
    private var download: URL? { URL(string:"https://puck.mattlones.ca/") }
    @State private var scanning = false
    @State private var replacing = false
    @State private var disconnect = false
    @AppStorage("haptics") private var haptics = true

    var body: some View {
        VStack(spacing: 18) {
            if !onboarding { PanelHeader(title: "Connect Mac") { dismiss() } }
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 16) {
                        Spacer(minLength: 0)
                        PairingDevices(linked: sync.linked, width: min(geo.size.width, max(184, geo.size.height * 0.57), 320))
                        VStack(spacing: 12) {
                            Text(sync.linked ? "Mac connected" : "Pair your Mac")
                                .font(Style.heading(onboarding ? 42 : 36)).tracking(-1)
                                .accessibilityAddTraits(.isHeader)
                            Text(sync.linked ? "Scan your Puck to start or end focus on both devices." : "Open Puck on your Mac, then scan its QR code here.")
                                .font(.title3).foregroundStyle(.secondary).lineSpacing(3)
                                .frame(maxWidth: 324).fixedSize(horizontal: false, vertical: true)
                        }
                        if let code = sync.offer, let deadline = sync.expires, deadline > Date() {
                            VStack(spacing: 10) {
                                Text(code).tracking(2).font(.system(size: 27, weight: .semibold, design: .monospaced))
                                    .lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Style.mint)
                                Text(timerInterval: min(Date(),deadline)...deadline, countsDown: true)
                                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                            }.plate()
                            Text("Choose Enter a code on your Mac. Pairing replaces your previous Mac.").font(.footnote)
                        }
                        if let error = sync.message { Text(error).font(.footnote).foregroundStyle(Style.mint) }
                        if sync.busy && !sync.linked { ProgressView() }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                    .multilineTextAlignment(.center)
                }.scrollBounceBehavior(.basedOnSize)
            }
            if onboarding && sync.linked {
                Action("Continue", "arrow.right") { dismiss() }
            } else if !model.active {
                if !sync.linked, let download {
                    HStack(spacing:12) {
                        Link(destination:download) {
                            Label("Get Puck for Mac",systemImage:"macbook")
                                .frame(maxWidth:.infinity,minHeight:48).charcoalButton()
                        }
                        ShareLink(item:download) {
                            Image(systemName:"square.and.arrow.up").frame(width:48,height:48).charcoalButton()
                        }.accessibilityLabel("Share download link")
                        Button {
                            UIPasteboard.general.url = download
                            copied = true
                        } label: {
                            Image(systemName:copied ? "checkmark" : "doc.on.doc").frame(width:48,height:48).charcoalButton()
                        }.accessibilityLabel(copied ? "Link copied" : "Copy download link")
                            .task(id:copied) {
                                guard copied else { return }
                                try? await Task.sleep(for:.seconds(2))
                                copied = false
                            }
                    }.font(.headline).foregroundStyle(Style.mint).buttonStyle(PuckPress())
                }
                Action(sync.linked ? "Pair another Mac" : "Scan Mac QR code", "qrcode.viewfinder") {
                    if sync.linked { replacing = true } else { scanning = true }
                }.disabled(sync.busy)
                Button(sync.offer == nil ? "Use a pairing code" : "New pairing code") {
                    Task { await sync.begin(model) }
                }.font(.headline).tint(Style.mint).frame(minHeight: 44).disabled(sync.busy)
                if sync.enabled {
                    Button("Disconnect Mac") { disconnect = true }.foregroundStyle(.secondary).disabled(sync.busy)
                }
                if onboarding {
                    Button("Not now") { dismiss() }.frame(minHeight: 44).foregroundStyle(.secondary)
                }
            } else if onboarding { Button("Done") { dismiss() } }
        }.padding(.horizontal, 20).padding(.bottom, 20)
            .background((onboarding ? Style.ink : Style.sheet).ignoresSafeArea())
            .alert("Replace your connected Mac?", isPresented: $replacing) {
                Button("Cancel", role: .cancel) {}
                Button("Scan QR code") { scanning = true }
            }
            .alert("Disconnect this Mac?", isPresented: $disconnect) {
                Button("Cancel", role: .cancel) {}
                Button("Disconnect", role: .destructive) { Task { _ = await sync.disconnect() } }
            }
            .fullScreenCover(isPresented: $scanning) {
                MacCamera { code in
                    scanning = false
                    Task { await sync.scan(code, model: model) }
                }
            }
            .sensoryFeedback(.success, trigger: sync.linked) { _, linked in haptics && linked }
            .task {
                while !Task.isCancelled {
                    if sync.enabled && !sync.busy && !scanning { await sync.publish(model) }
                    do { try await Task.sleep(for: .seconds(7)) } catch { break }
                }
            }
    }
}

private struct MacCamera: View {
    @Environment(\.dismiss) private var dismiss
    let scanned: (String) -> Void
    @State private var ready = false
    @State private var handled = false
    @State private var issue: String?
    var body: some View {
        ZStack {
            Style.ink.ignoresSafeArea()
            if ready {
                Scanner { value in
                    guard !handled else { return }
                    guard let code = DesktopInvite.code(value) else {
                        issue = "Point at the QR code in Puck for Mac."
                        return
                    }
                    handled = true
                    scanned(code)
                } failed: { ready = false; issue = "Camera unavailable. Use a pairing code instead." }
                    .ignoresSafeArea()
            }
            VStack {
                PanelHeader(title: "Scan Mac QR code", simple: true) { dismiss() }
                    .padding(.horizontal, 18).background(.black.opacity(0.65))
                Spacer()
                Text(issue ?? "Point your camera at the QR code on your Mac.")
                    .font(.subheadline).padding(16).background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 18))
            }.padding(.bottom, 24)
        }.preferredColorScheme(.dark)
        .task {
            guard DataScannerViewController.isSupported,
                  await AVCaptureDevice.requestAccess(for: .video), DataScannerViewController.isAvailable else {
                issue = "Allow camera access in Settings or use a pairing code instead."
                return
            }
            ready = true
        }
    }
}
