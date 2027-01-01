import Combine
import AppKit
import CoreServices
import CoreImage.CIFilterBuiltins
import ServiceManagement
import SwiftUI

private let mint = Color(red: 0.66, green: 0.92, blue: 0.82)
private let dark = Color(red: 0.105, green: 0.111, blue: 0.123)

private struct MacApp: Identifiable {
    let id: String
    let name: String
    let url: URL
}

@MainActor private final class Companion: ObservableObject {
    @Published var session: CompanionState?
    @Published var paired = false
    @Published var busy = false
    @Published var status = "Ready to pair"
    @Published var blocked: String?
    @Published var rules: Rules = .init() {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(rules), forKey: "rules")
            enforce()
        }
    }
    @Published var apps: [MacApp] = []
    let relay = TabRelay()
    let setup = BrowserSetup()
    private var activation:NSObjectProtocol?
    private var wake:NSObjectProtocol?
    private var sync:Task<Void,Never>?
    private let live = LiveSession()
    private let nearby = NearbyReceiver()
    @Published private(set) var receivingNearby = false
    @Published private(set) var liveConnected = false
    @Published private(set) var lastRoute:String?
    private var nearbyKey:String?
    private var suspended = false
    private var sessionObservers:[NSObjectProtocol] = []
    private var browsers: Set<String> = [
        "app.zen-browser.zen","org.mozilla.firefox","com.google.Chrome","com.apple.Safari",
        "com.microsoft.edgemac","com.brave.Browser","company.thebrowser.Browser","com.vivaldi.Vivaldi","com.operasoftware.Opera"
    ]
    private var token: String?
    private let location = URL.applicationSupportDirectory.appending(path: "BlockCompanion/device")
    private var checking = false
    @Published private(set) var release:CompanionState?
    @Published private(set) var releaseStatus:String?
    @Published var showEmergency = false
    @Published private(set) var recoveryPhones:[String] = []
    private var submitting = false
    var active: Bool { session?.started != nil && session?.matchesRelease(release) != true }

    func endFromMac(_ expected:CompanionState) {
        guard active, let session, session.started == expected.started,
              session.matchesRelease(expected), let version = session.version else { return }
        let request = CompanionState(started:session.started,version:version)
        recoveryPhones = []
        release = request
        UserDefaults.standard.set(try? JSONEncoder().encode(request),forKey:"pendingMacRelease")
        blocked = nil
        showEmergency = false
        enforce()
        Task { await self.sendRelease() }
    }
    private func sendRelease() async {
        guard let key = token, let request = release, !submitting, !suspended,
              releaseStatus != "Open Puck on iPhone to finish." else { return }
        submitting = true
        defer { submitting = false }
        var result = "Mac unlocked. Waiting for internet…"
        do {
            let reply = try await CompanionTransport.call("release",token:key,body:request)
            if reply.ok == true { result = "Open Puck on iPhone to finish." }
        } catch let issue as CompanionTransport.Issue where issue.status == 409 {
            result = "Pairing changed. Check Puck on iPhone."
        } catch {}
        guard key == token, release?.version == request.version else { return }
        releaseStatus = result
    }
    private func resetRelease() {
        release = nil
        releaseStatus = nil
        showEmergency = false
        UserDefaults.standard.removeObject(forKey:"pendingMacRelease")
    }

    init() {
        if let saved = UserDefaults.standard.data(forKey: "rules"), let values = try? JSONDecoder().decode(Rules.self, from: saved) { rules = values }
        if let data = try? Data(contentsOf: location), let key = String(data:data, encoding:.utf8), key.count == 64 {
            token = key
            paired = true
            status = "Connecting…"
            if let raw = UserDefaults.standard.data(forKey:"pendingMacRelease") {
                release = try? JSONDecoder().decode(CompanionState.self,from:raw)
            }
            if let cache = UserDefaults.standard.data(forKey: "lastSession") { session = try? JSONDecoder().decode(CompanionState.self, from: cache) }
        }
        nearby.onReady = { [weak self] ready in self?.receivingNearby = ready }
        nearby.apply = { [weak self] state, phones in
            guard let self, self.paired, !self.suspended, state.supersedes(self.session) else { return false }
            self.accept(state,route:"Nearby",phones:phones)
            return true
        }
        relayObservation = relay.$browsers.dropFirst().sink { [weak self] _ in
            Task { @MainActor in self?.reconcile() }
        }
        indexApps()
        let center = NSWorkspace.shared.notificationCenter
        wake = center.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.paired else { return }
                self.nearby.stop()
                self.enforce()
                if !self.suspended { self.startSync(immediate:true) }
            }
        }
        for event in [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            sessionObservers.append(center.addObserver(forName:event,object:nil,queue:.main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.suspended = event == NSWorkspace.sessionDidResignActiveNotification
                    self.enforce()
                    if self.suspended { self.stopSync() }
                    else { self.startSync(immediate:true) }
                }
            })
        }
        if paired { startSync(immediate:true); enforce() }
    }

    private func stopSync() {
        sync?.cancel()
        sync = nil
        live.stop()
        liveConnected = false
        nearby.stop()
    }

    private func startSync(immediate:Bool) {
        guard let key = token else { return }
        sync?.cancel()
        nearby.configure(nearbyKey)
        let origin = Bundle.main.object(forInfoDictionaryKey:"FriendsService") as? String ?? ""
        live.start(origin:origin,token:key) { [weak self] change in
            guard let self, self.token == key, !self.suspended else { return }
            self.liveConnected = true
            if let change {
                self.accept(change,route:"Cloud")
            } else {
                Task { await self.poll() }
            }
        }
        // HTTP also recovers missed pushes, permission changes, and unlinks.
        // This watchdog never scans the browser tree.
        sync = Task(priority:.utility) { [weak self] in
            if immediate { await self?.poll() }
            await self?.sendRelease()
            var elapsed = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(15),tolerance:.seconds(1)) }
                catch { return }
                guard let self, self.token == key, !self.suspended else { return }
                if self.liveConnected != self.live.connected { self.liveConnected = self.live.connected }
                elapsed += 15
                if self.release != nil { await self.sendRelease() }
                if !self.live.connected || elapsed >= 180 {
                    await self.poll()
                    elapsed = 0
                }
            }
        }
    }

    func indexApps() {
        let ws = NSWorkspace.shared
        browsers.formUnion(BrowserOption.engines.keys)
        let handlers = ws.urlsForApplications(toOpen: URL(string:"https://example.com")!)
        let locations = [URL(fileURLWithPath:"/Applications"), URL(fileURLWithPath:"/System/Applications"), FileManager.default.homeDirectoryForCurrentUser.appending(path:"Applications")]
        var urls = locations.flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
        urls += handlers + rules.apps.compactMap { ws.urlForApplication(withBundleIdentifier: $0) }
        var records: [String:MacApp] = [:]
        for url in urls where url.pathExtension == "app" {
            guard let id = Bundle(url:url)?.bundleIdentifier,
                  ![Bundle.main.bundleIdentifier ?? "", "com.apple.finder","com.apple.systempreferences","com.apple.loginwindow"].contains(id) else { continue }
            if handlers.contains(url) { browsers.insert(id) }
            let name = url.deletingPathExtension().lastPathComponent
            if name == "Zen" { browsers.insert(id) }
            if browsers.contains(id) { continue }
            records[id] = MacApp(id:id,name:name,url:url)
        }
        apps = records.values.sorted { a,b in
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    private var pendingKey: URL { location.deletingLastPathComponent().appending(path: "pending-device") }
    private func prepareKey() throws -> String {
        if let key = try? String(contentsOf: pendingKey, encoding: .utf8), key.utf8.count == 64 { return key }
        let key = CompanionTransport.credential()
        try FileManager.default.createDirectory(at:location.deletingLastPathComponent(),withIntermediateDirectories:true,
                                                attributes:[.posixPermissions:0o700])
        try Data(key.utf8).write(to:pendingKey, options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600], ofItemAtPath:pendingKey.path)
        return key
    }

    private func connected(_ reply: CompanionState, key: String) throws {
        guard !paired else { return }
        try FileManager.default.moveItem(at:pendingKey, to:location)
        token = key
        paired = true
        receiveSnapshot(reply)
        startSync(immediate:false)
    }

    func pair(_ code: String) async {
        guard !busy, !paired else { return }
        busy = true
        defer { busy = false }
        do {
            let key = try prepareKey()
            let reply = try await CompanionTransport.call("claim", token:key, body:.init(code:code,nearby:true))
            try connected(reply,key:key)
        } catch { status = error.localizedDescription }
    }

    // A pending credential survives closing the window between scan and receipt.
    // The QR encodes only a single-use invitation. Renew before its five-minute
    // server deadline and recover a scan that raced renewal via the 409 path.
    func waitForPhone(show: (NSImage?) -> Void) async {
        var failures = 0
        while !Task.isCancelled && !paired {
            do {
                guard !busy else {
                    try await Task.sleep(for:.seconds(1))
                    continue
                }
                let key = try prepareKey()
                let issued = Date()
                let invite: CompanionState
                do {
                    invite = try await CompanionTransport.call("desktop", token:key)
                } catch let issue as CompanionTransport.Issue where issue.status == 409 {
                    let snapshot = try await CompanionTransport.call("state", token:key, body:.init(nearby:true))
                    guard !Task.isCancelled, !paired else { return }
                    try connected(snapshot,key:key)
                    return
                }
                guard !Task.isCancelled, !paired else { return }
                guard let code = invite.code, let image = DesktopQR.image(code) else {
                    throw CompanionTransport.Issue(status:0,reason:"Unable to create QR")
                }
                failures = 0
                status = "Ready to pair"
                show(image)
                while Date().timeIntervalSince(issued) < 275 && !paired {
                    try await Task.sleep(for:.seconds(4))
                    guard !Task.isCancelled, !paired else { return }
                    if Date().timeIntervalSince(issued) >= 275 { break }
                    do {
                        let snapshot = try await CompanionTransport.call("state", token:key, body:.init(nearby:true))
                        guard !Task.isCancelled, !paired else { return }
                        try connected(snapshot,key:key)
                        return
                    } catch let issue as CompanionTransport.Issue where issue.status == 401 { continue }
                }
                if !paired && !Task.isCancelled { show(nil) }
            } catch {
                guard !Task.isCancelled, !paired else { return }
                show(nil)
                failures = min(failures + 1, 4)
                status = "Reconnecting…"
                let delay = (error as? CompanionTransport.Issue)?.status == 429 ? 60 : (1 << failures)
                do { try await Task.sleep(for:.seconds(delay)) } catch { return }
            }
        }
    }

    func quitIfIdle() {
        guard !active else { return }
        NSApp.terminate(nil)
    }

    func disconnect() async {
        guard let key = token else { return }
        clear()
        _ = try? await CompanionTransport.call("unpair", token:key)
    }
    private func clear() {
        stopSync()
        nearbyKey = nil
        lastRoute = nil
        token = nil
        paired = false
        blocked = nil
        recoveryPhones = []
        session = nil
        resetRelease()
        enforce()
        status = "Ready to pair"
        UserDefaults.standard.removeObject(forKey:"lastSession")
        try? FileManager.default.removeItem(at:location)
    }
    private func receiveSnapshot(_ reply:CompanionState) {
        var data = reply
        nearbyKey = data.nearbyKey
        data.nearbyKey = nil
        if !suspended { nearby.configure(nearbyKey) }
        accept(data,route:"Cloud")
    }

    private func accept(_ data: CompanionState,route:String,phones:[String]? = nil) {
        if status != "Connected" { status = "Connected" }
        if lastRoute == nil { lastRoute = route }
        guard data.supersedes(session) else { return }
        lastRoute = route
        if session?.version != data.version || session?.started != data.started || session?.mode != data.mode || session == nil {
            let wasActive = active
            if !data.matchesRelease(session) {
                showEmergency = false
                recoveryPhones = []
            }
            if data.started != nil, !data.matchesRelease(release), let phones {
                recoveryPhones = NearbyWire.validRecipients(phones) ? phones : []
            }
            if release != nil && !data.matchesRelease(release) { resetRelease() }
            session = data
            if !active { blocked = nil }
            UserDefaults.standard.set(try? JSONEncoder().encode(data),forKey:"lastSession")
            if active != wasActive { enforce() }
        }
    }
    private var pollAgain = false
    func poll() async {
        guard let key = token, !suspended else { return }
        if checking { pollAgain = true; return }
        checking = true
        defer {
            checking = false
            if pollAgain { pollAgain = false; Task { await self.poll() } }
        }
        do {
            let data = try await CompanionTransport.call("state", token:key,body:.init(nearby:true))
            guard key == token else { return }
            receiveSnapshot(data)
        } catch let error as CompanionTransport.Issue where error.status == 401 {
            if key == token { clear() }
        } catch {
            if key == token && status != "Offline · retrying" { status = "Offline · retrying" }
        }
    }
    private var relayObservation:AnyCancellable?
    private var unhideObserver:NSObjectProtocol?
    private var guardTimer:Task<Void,Never>?
    private var guardState = BrowserGuard()
    private var concealed = [pid_t:NSRunningApplication]()
    @Published private(set) var pausedBrowsers = [String:String]()
    @Published private(set) var repairing = [String:Date]()
    private var watched:Set<String> {
        guard active, paired, !suspended, !rules.domains.isEmpty else { return [] }
        return (rules.strictBrowsers ?? []).intersection(BrowserOption.engines.keys)
    }

    func setStrict(_ id:String, _ value:Bool) {
        guard !active, BrowserOption.engines[id] != nil else { return }
        var selection = rules.strictBrowsers ?? []
        if value {
            guard relay.browsers.contains(id) else { return }
            selection.insert(id)
        } else { selection.remove(id) }
        rules.strictBrowsers = selection
    }

    func canRepair(_ id:String) -> Bool { !guardState.used.contains(id) }

    func repair(_ id:String) {
        guard watched.contains(id), !relay.browsers.contains(id),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier:id).first,
              guardState.repair(id,now:Date()) else { return }
        UserDefaults.standard.set(Array(guardState.used),forKey:"usedRepairs")
        reconcile()
        app.activate()
    }

    // Driven by native port changes, app activation and a single next deadline.
    // Safari uses a different connection protocol and has no persistent port.
    private func reconcile() {
        guardTimer?.cancel()
        guardTimer = nil
        let start = active ? session?.started : nil
        let prefs = UserDefaults.standard
        if guardState.session != start && prefs.object(forKey:"repairSession") as? Int != start {
            prefs.set(start,forKey:"repairSession")
            prefs.removeObject(forKey:"usedRepairs")
        }
        guardState.update(session:start, watched:watched, connected:relay.browsers, now:Date(),
                          previouslyUsed:Set(prefs.stringArray(forKey:"usedRepairs") ?? []))
        for (pid,app) in concealed {
            if app.isTerminated { concealed.removeValue(forKey:pid) }
            else if !guardState.hidden.contains(app.bundleIdentifier ?? "") {
                if app.isHidden { app.unhide() }
                concealed.removeValue(forKey:pid)
            }
        }
        var paused = [String:String]()
        for id in guardState.hidden {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier:id) where !app.isTerminated {
                paused[id] = app.localizedName ?? "Browser"
                if !app.isHidden && app.hide() { concealed[app.processIdentifier] = app }
            }
        }
        if pausedBrowsers != paused { pausedBrowsers = paused }
        if repairing != guardState.repairs { repairing = guardState.repairs }
        if let next = guardState.next {
            guardTimer = Task { [weak self] in
                do { try await Task.sleep(for:.seconds(max(0.01,next.timeIntervalSinceNow))) }
                catch { return }
                self?.reconcile()
            }
        }
    }

    private func enforce() {
        let center = NSWorkspace.shared.notificationCenter
        if let activation { center.removeObserver(activation); self.activation = nil }
        relay.update(active && !suspended ? rules.effectiveDomains : [], selected:paired ? rules.effectiveDomains : [])
        if let unhideObserver { center.removeObserver(unhideObserver); self.unhideObserver = nil }
        reconcile()
        guard active && !suspended && (!watched.isEmpty || !rules.apps.subtracting(browsers).isEmpty) else { return }
        if !watched.isEmpty {
            unhideObserver = center.addObserver(forName:NSWorkspace.didUnhideApplicationNotification,object:nil,queue:.main) { [weak self] _ in
                Task { @MainActor in self?.reconcile() }
            }
        }
        activation = center.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if !self.guardState.hidden.isEmpty { self.reconcile() }
                self.checkFrontApp()
            }
        }
        checkFrontApp()
    }

    private func checkFrontApp() {
        guard active && !suspended, let current = NSWorkspace.shared.frontmostApplication,
              let id = current.bundleIdentifier, id != Bundle.main.bundleIdentifier,
              !(showEmergency && id == "com.apple.MobileSMS"),
              rules.apps.contains(id), !browsers.contains(id) else { return }
        blocked = current.localizedName ?? "App"
        // Preserve unsaved documents. No force quits, settings changes or browser history.
        _ = current.hide()
        NSApp.activate(ignoringOtherApps:true)
        NSApp.windows.first(where: { $0.identifier?.rawValue.contains("main") == true })?.makeKeyAndOrderFront(nil)
    }
}

private final class LaunchDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification:Notification) {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == AEEventID(kAEOpenApplication),
              event.paramDescriptor(forKeyword:AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        else { return }
        DispatchQueue.main.async { NSApp.hide(nil) }
    }
}

@main struct PuckMac: App {
    @NSApplicationDelegateAdaptor(LaunchDelegate.self) private var launchDelegate
    @StateObject private var state = Companion()
    var body: some Scene {
        Window("Puck for Mac", id:"main") {
            MainScreen(state:state, relay:state.relay, setup:state.setup)
                .frame(minWidth:530,idealWidth:548,maxWidth:1120,minHeight:560,idealHeight:650,maxHeight:940)
                .preferredColorScheme(.dark)
        }.windowStyle(.hiddenTitleBar).windowResizability(.contentSize).defaultPosition(.center)
        .commands {
            CommandGroup(replacing: .appTermination) {
                Button("Quit Puck") { state.quitIfIdle() }
                    .keyboardShortcut("q", modifiers: .command)
                    .disabled(state.active)
            }
        }
        MenuBarExtra {
            QuickPanel(state:state,relay:state.relay).preferredColorScheme(.dark)
        } label: {
            Image(nsImage:MenuIcon.icon).accessibilityLabel(state.active ? "Puck · Focusing" : "Puck")
            if state.active { Image(systemName:"lock.fill") }
        }.menuBarExtraStyle(.window)
    }
}

private enum MenuIcon {
    static let icon:NSImage = {
        let image = NSImage(size:NSSize(width:22,height:18),flipped:false) { _ in
            NSColor.black.setFill()
            for x in [1,11] {
                let pill = NSBezierPath(roundedRect:NSRect(x:x,y:2,width:8,height:14),xRadius:3,yRadius:3)
                var transform = AffineTransform.identity
                transform.translate(x:CGFloat(x)+4,y:9)
                transform.rotate(byDegrees:-19)
                transform.translate(x:-CGFloat(x)-4,y:-9)
                pill.transform(using:transform)
                pill.fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }()
}

private struct TapStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.brightness(configuration.isPressed ? -0.06 : 0)
            .scaleEffect(configuration.isPressed && !reduced ? 0.96 : 1)
            .animation(reduced ? nil : .spring(response:0.2,dampingFraction:0.75),value:configuration.isPressed)
    }
}
private struct CapsuleAction: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.system(size:13,weight:.semibold,design:.rounded))
            .foregroundStyle(primary ? dark : Color.white)
            .padding(.horizontal,17).frame(minHeight:38).contentShape(Capsule())
            .puckGlass(primary:primary)
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.65)
            .scaleEffect(configuration.isPressed && !reduced ? 0.955 : 1)
            .animation(reduced ? nil : .spring(response:0.19,dampingFraction:0.73),value:configuration.isPressed)
    }
}
private extension View {
    @ViewBuilder func puckGlass(primary:Bool = false) -> some View {
        if primary {
            background(LinearGradient(colors:[.white,Color(white:0.90)],startPoint:.top,endPoint:.bottom),in:Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.7))).shadow(color:.black.opacity(0.24),radius:4,y:2)
        } else if #available(macOS 26,*) {
            glassEffect(.regular.tint(.black.opacity(0.12)).interactive(),in:Capsule())
                .overlay(Capsule().strokeBorder(LinearGradient(colors:[.white.opacity(0.20),.white.opacity(0.045)],startPoint:.top,endPoint:.bottom)).allowsHitTesting(false))
        } else {
            background(.ultraThinMaterial,in:Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.16)))
        }
    }
    func surface(_ inset:CGFloat = 16, selected:Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius:20,style:.continuous)
        return padding(inset).frame(maxWidth:.infinity,alignment:.leading)
            .background((selected ? mint : .white).opacity(selected ? 0.105 : 0.04),in:shape)
            .background(.ultraThinMaterial.opacity(0.4),in:shape)
            .overlay(shape.strokeBorder(LinearGradient(colors:selected ? [mint.opacity(0.8),mint.opacity(0.38)] : [.white.opacity(0.13),.white.opacity(0.045)],startPoint:.topLeading,endPoint:.bottomTrailing)))
            .contentShape(shape)
    }
}
private struct Brand:View {
    var body:some View {
        HStack(spacing:7) {
            Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:40,height:40)
            Text("Puck").font(.system(size:29,weight:.semibold,design:.serif)).fontDesign(.serif).tracking(-1)
        }
    }
}
private struct ConnectionLight: View {
    let connected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var bloom = false
    var body: some View {
        Circle().fill(connected ? mint : .orange).frame(width:7,height:7)
            .shadow(color:connected ? mint.opacity(0.65) : .clear,radius:4)
            .background {
                if connected && !reduced {
                    Circle().fill(mint.opacity(bloom ? 0.04 : 0.25))
                        .scaleEffect(bloom ? 2.35 : 1.25)
                        .animation(.easeInOut(duration:1.6).repeatForever(),value:bloom)
                        .onAppear { bloom = true }.onDisappear { bloom = false }
                }
            }.accessibilityHidden(true)
    }
}

private struct LockedPane: View {
    @ObservedObject var state:Companion
    var compact = false
    let unlock: () -> Void
    var body: some View {
        VStack(spacing:compact ? 12 : 32) {
            ZStack {
                Circle().fill(.radialGradient(colors:[mint.opacity(0.16),.clear],center:.center,
                                             startRadius:0,endRadius:compact ? 62 : 134))
                Circle().stroke(mint.opacity(0.12),lineWidth:1).padding(compact ? 13 : 30)
                Image(systemName:"lock.fill")
                    .font(.system(size:compact ? 46 : 94,weight:.medium,design:.rounded))
                    .foregroundStyle(LinearGradient(colors:[.white,mint,mint.opacity(0.76)],startPoint:.topLeading,endPoint:.bottomTrailing))
                    .shadow(color:mint.opacity(0.20),radius:14)
                    .accessibilityLabel("Focus locked")
            }.frame(width:compact ? 124 : 268,height:compact ? 124 : 268)
            if !state.pausedBrowsers.isEmpty || !state.repairing.isEmpty {
                ScrollView {
                    VStack(spacing:8) {
                        ForEach(state.pausedBrowsers.keys.sorted(),id:\.self) { id in
                            let name = state.pausedBrowsers[id] ?? "Browser"
                            if state.canRepair(id) {
                                Button("Show \(name) for 20s") { state.repair(id) }
                                    .buttonStyle(CapsuleAction())
                                    .help("Re-enable Puck in the browser. Once per session.")
                            } else { Text("\(name) paused").foregroundStyle(.secondary) }
                        }
                        if let end = state.repairing.values.min() {
                            Text("Reconnect Puck in \(end, style:.timer)").monospacedDigit()
                        } else if state.pausedBrowsers.keys.contains(where:state.canRepair) {
                            Text("Re-enable the extension. One try per browser.").font(.caption).foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth:.infinity)
                }.scrollBounceBehavior(.basedOnSize).frame(height:84)
            }
            Button("Emergency unlock",action:unlock).buttonStyle(CapsuleAction())
        }.frame(maxWidth:.infinity,maxHeight:compact ? nil : .infinity)
    }
}

private struct FocusCard:View {
    @AppStorage("pairedPhoneLabel") private var phoneLabel = ""
    private var phoneName:String {
        let label = phoneLabel.trimmingCharacters(in:.whitespacesAndNewlines)
        return label.isEmpty ? "iPhone" : label
    }
    @ObservedObject var state:Companion
    @ObservedObject var relay:TabRelay
    var body:some View {
        HStack(spacing:13) {
            Image(systemName:state.active ? "lock.fill" : "iphone")
                .font(.system(size:20,weight:.medium)).foregroundStyle(mint)
                .frame(width:42,height:42).background(mint.opacity(0.11),in:Circle())
            VStack(alignment:.leading,spacing:5) {
                Text(state.active ? state.session?.mode ?? "Focus" : (state.release == nil ? "Ready to focus" : "Mac unlocked"))
                    .font(.system(size:17,weight:.semibold)).lineLimit(1)
                Text(state.release == nil ? (state.status == "Connected" ? phoneName + " connected" : state.status) : state.releaseStatus ?? "Sending to iPhone…")
                    .font(.system(size:12)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:2)
            if state.active, let started = state.session?.started {
                Text(Date(timeIntervalSince1970:TimeInterval(started)),style:.timer)
                    .monospacedDigit().foregroundStyle(mint).font(.system(size:16,weight:.medium))
                    .multilineTextAlignment(.trailing).frame(width:83)
            } else {
                Button { Task { await state.poll() } } label: {
                    Image(systemName:"arrow.clockwise").padding(6)
                }.buttonStyle(.plain).foregroundStyle(.secondary).help("Sync now")
            }
        }.surface()
    }
}
private struct QuickPanel:View {
    @ObservedObject var state:Companion
    @ObservedObject var relay:TabRelay
    @Environment(\.openWindow) private var openWindow
    private func open(_ recover:Bool = false) {
        openWindow(id:"main")
        NSApp.activate(ignoringOtherApps:true)
        if recover { state.showEmergency = true }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            if state.active {
                LockedPane(state:state,compact:true) { open(true) }
            } else {
                HStack {
                    Brand()
                    Spacer()
                    Button { open() } label: { Image(systemName:"gearshape").padding(5) }.help("Open settings")
                    Button { state.quitIfIdle() } label: { Image(systemName:"power").padding(5) }.help("Quit Puck")
                }.buttonStyle(.plain)
                if state.paired {
                    FocusCard(state:state,relay:relay)
                    HStack {
                        Image(systemName:"globe").foregroundStyle(mint)
                        Text(relay.browsers.isEmpty ? "No connected browser" : relay.browsers.count == 1 ? "1 browser connected" : "\(relay.browsers.count) browsers connected")
                        Spacer()
                        if state.receivingNearby { Image(systemName:"antenna.radiowaves.left.and.right").foregroundStyle(mint).help("Nearby receiver ready") }
                        if state.liveConnected { Image(systemName:"icloud").foregroundStyle(mint).help("Cloud updates live") }
                    }.font(.callout)
                    Button { open() } label: { Text("Manage Puck").frame(maxWidth:.infinity) }.buttonStyle(CapsuleAction(primary:true))
                } else {
                    Button { open() } label: { Text("Connect your iPhone").frame(maxWidth:.infinity) }.buttonStyle(CapsuleAction(primary:true))
                }
            }
        }.padding(18).frame(width:330).background(dark)
    }
}

@MainActor private final class Messenger:NSObject, ObservableObject, NSSharingServiceDelegate {
    @Published var error:String?
    @Published var composing = false
    private var service:NSSharingService?
    private var completed:(()->Void)?
    func compose(to recipients:[String],_ done:@escaping ()->Void) {
        guard !composing, NearbyWire.validRecipients(recipients) else { return }
        let items:[Any] = ["I’m using an emergency unlock to end my Puck session. Thanks for keeping me accountable."]
        guard let message = NSSharingService(named:.composeMessage), message.canPerform(withItems:items) else {
            error = "Open Puck on iPhone to use Messages."
            return
        }
        message.recipients = recipients
        guard message.recipients == recipients else {
            error = "Use Messages in Puck on iPhone."
            return
        }
        service = message
        completed = done
        message.delegate = self
        error = nil
        composing = true
        message.perform(withItems:items)
    }
    func sharingService(_ sharingService:NSSharingService,didShareItems items:[Any]) {
        guard sharingService === service else { return }
        let finish = completed
        cancel()
        finish?()
    }
    func sharingService(_ sharingService:NSSharingService,didFailToShareItems items:[Any],error:Error) {
        guard sharingService === service else { return }
        cancel()
        self.error = "Message cancelled or unavailable. Your session is still active."
    }
    func cancel() {
        service?.delegate = nil
        service = nil
        completed = nil
        composing = false
    }
}
private struct EmergencySheet:View {
    @ObservedObject var state:Companion
    let expected:CompanionState
    @StateObject private var messenger = Messenger()
    var body:some View {
        VStack(spacing:18) {
            Image(systemName:"lock.bubble.fill").font(.system(size:32)).foregroundStyle(mint)
                .frame(width:64,height:64).background(mint.opacity(0.1),in:Circle())
            Text("Emergency unlock").font(.system(size:28,weight:.medium,design:.serif))
            if state.recoveryPhones.isEmpty {
                Text("Open Puck on your iPhone nearby to sync contacts.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            } else {
                if let issue = messenger.error { Text(issue).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
                Button {
                    let recipients = state.recoveryPhones
                    messenger.compose(to:recipients) {
                        guard state.recoveryPhones == recipients else { return }
                        state.endFromMac(expected)
                    }
                } label: {
                    Label("Message " + (state.recoveryPhones.count == 1 ? "1 contact" : "\(state.recoveryPhones.count) contacts"),systemImage:"message.fill")
                }.buttonStyle(CapsuleAction(primary:true)).disabled(messenger.composing)
            }
            Button("Keep focusing") { state.showEmergency = false }.buttonStyle(.plain).foregroundStyle(.secondary).keyboardShortcut(.cancelAction)
        }.padding(28).frame(width:402).background(dark).onDisappear { messenger.cancel() }
    }
}

enum DesktopQR {
    static func image(_ code: String) -> NSImage? {
        let payload = DesktopInvite.prefix + code
        guard DesktopInvite.code(payload) != nil else { return nil }
        let generator = CIFilter.qrCodeGenerator()
        generator.message = Data(payload.utf8)
        generator.correctionLevel = "Q"
        guard let output = generator.outputImage else { return nil }
        let qr = output.transformed(by:CGAffineTransform(scaleX:12,y:12))
        let image = qr.composited(over:CIImage(color:.white).cropped(to:qr.extent.insetBy(dx:-48,dy:-48)))
        guard let cg = CIContext().createCGImage(image,from:image.extent) else { return nil }
        return NSImage(cgImage:cg,size: NSSize(width:cg.width,height:cg.height))
    }
}

private struct MainScreen:View {
    @AppStorage("pairedPhoneLabel") private var phoneLabel = ""
    private var phoneName:String {
        let label = phoneLabel.trimmingCharacters(in:.whitespacesAndNewlines)
        return label.isEmpty ? "iPhone" : label
    }
    @ObservedObject var state:Companion
    @ObservedObject var relay:TabRelay
    @ObservedObject var setup:BrowserSetup
    @State private var pane = 0
    @State private var code = ""
    @State private var manual = false
    @State private var qr: NSImage?
    @State private var refreshID = 0
    @State private var search = ""
    @State private var onlySites = false
    @State private var onlyApps = false
    @State private var recentSite: String?
    @State private var recentApp: String?
    @State private var disconnecting = false
    @State private var onboarding = false
    @State private var chosen = Set<String>()
    @State private var step = 0
    @State private var address = ""
    @State private var siteError: String?
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduced
    private let sections = ["Websites","Mac apps","Browsers","Settings"]
    private let icons = ["globe","square.grid.2x2.fill","macwindow","gearshape.fill"]
    private var supported:[BrowserOption] { setup.options.filter { $0.supported } }
    private var caption:Font { .system(size:12,weight:.medium) }
    private func title(_ text:String) -> some View {
        Text(text).font(.system(size:27,weight:.medium,design:.serif)).fontDesign(.serif).tracking(-0.6)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            if state.active {
                LockedPane(state:state) { state.showEmergency = true }
            } else {
                HStack(spacing:10) {
                    Brand()
                    Spacer()
                    if state.paired && onboarding {
                        Button("Finish later") { onboarding = false }.buttonStyle(CapsuleAction())
                    } else if state.paired {
                        Button { Task { await state.poll() } } label: {
                            HStack(spacing:7) {
                                ConnectionLight(connected:state.status == "Connected")
                                Text(state.status == "Connected" ? phoneName + " connected" : state.status).lineLimit(2)
                            }.font(.system(size:12,weight:.medium)).foregroundStyle(.white.opacity(0.78))
                        }.buttonStyle(TapStyle()).help("Sync now")
                    }
                }
                if !state.paired { pairing }
                else if onboarding && !state.active { guideFlow }
                else {
                    if state.release != nil { FocusCard(state:state,relay:relay) }
                    if let blocked = state.blocked { Text("\(blocked) is paused.").foregroundStyle(mint) }
                    HStack {
                        title(sections[pane])
                        Spacer()
                        if pane == 0 { siteSelection }
                        if pane == 1 { appSelection }
                        if pane == 2 {
                            Button { setup.refresh() } label: { Image(systemName:"arrow.clockwise") }
                                .buttonStyle(CapsuleAction()).help("Find browsers")
                        }
                    }.frame(height:38)
                    Group {
                        switch pane {
                        case 0: sites
                        case 1: apps
                        case 2: browsers
                        default: settings
                        }
                    }.frame(maxHeight:.infinity,alignment:.top)
                    navigation
                }
            }
        }.padding(.horizontal,24).padding(.top,12).padding(.bottom,18)
            .fontDesign(.rounded)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background {
                ZStack {
                    dark
                    RadialGradient(colors:[Color(red:0.18,green:0.42,blue:0.38).opacity(0.35),.clear],
                        center:.topLeading,startRadius:0,endRadius:350)
                    RadialGradient(colors:[mint.opacity(0.065),.clear],center:.bottomTrailing,startRadius:0,endRadius:270)
                }.ignoresSafeArea()
            }
            .tint(mint)
            .onAppear { setup.refresh() }
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in setup.refresh() }
            .onChange(of:state.active) { _,active in
                if active { onboarding = false; setup.guide = nil; disconnecting = false }
            }
            .onChange(of:state.paired) { _, connected in
                qr = nil
                manual = false
                code = ""
                if connected && !state.active { startGuide() }
                if !connected { onboarding = false; setup.guide = nil }
            }
            .onChange(of:relay.browsers) { _, live in
                if let guide = setup.guide, live.contains(guide.id) { setup.guide = nil }
            }
            .sheet(item:$setup.guide) { item in guide(item) }
            .sheet(isPresented:$state.showEmergency) {
                if let snapshot = state.session { EmergencySheet(state:state,expected:snapshot) }
            }
            .alert("Disconnect this Mac?",isPresented:$disconnecting) {
                Button("Cancel",role:.cancel) {}
                Button("Disconnect",role:.destructive) { Task { await state.disconnect(); code = ""; pane = 0 } }
            } message: { Text("Your iPhone stays paired with your physical Puck.") }
    }
    private func startGuide() {
        chosen = relay.browsers.intersection(supported.map(\.id))
        if chosen.isEmpty, let first = supported.first { chosen.insert(first.id) }
        step = 0
        onboarding = true
    }
    private var pairing: some View {
        VStack(spacing:22) {
            Spacer(minLength: 0)
            title("Connect your iPhone")
            if manual {
                Text("In Puck, tap your photo → Connect Mac → Use a pairing code.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                TextField("12-character code",text:$code).textFieldStyle(.plain).multilineTextAlignment(.center)
                    .font(.system(size:20,weight:.medium,design:.monospaced)).surface(17)
                    .onChange(of:code) { _,s in code = String(s.uppercased().filter { "ABCDEF0123456789".contains($0) }.prefix(12)) }
                if state.status != "Ready to pair" && !state.busy { Text(state.status).foregroundStyle(.orange) }
                Button { Task { await state.pair(code) } } label: {
                    Text(state.busy ? "Connecting…" : "Connect Mac").frame(maxWidth:.infinity,minHeight:44)
                }.buttonStyle(CapsuleAction(primary:true)).disabled(code.count != 12 || state.busy)
            } else {
                Text("Scan in Puck on iPhone  ·  Profile → Connect Mac")
                    .font(.system(size:14,weight:.medium,design:.rounded))
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.top,-10)
                ZStack {
                    if let qr {
                        Image(nsImage:qr).interpolation(.none).resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
                            .padding(9).background(mint.opacity(0.08),in:RoundedRectangle(cornerRadius:26))
                            .overlay(RoundedRectangle(cornerRadius:26).stroke(LinearGradient(colors:[mint.opacity(0.66),mint.opacity(0.08),mint.opacity(0.42)],startPoint:.topLeading,endPoint:.bottomTrailing)))
                            .accessibilityLabel("Scan with Puck on iPhone")
                    } else if state.status == "Reconnecting…" {
                        VStack(spacing:14) {
                            Text(state.status).foregroundStyle(.secondary)
                            Button("Try again") { refreshID += 1 }.buttonStyle(CapsuleAction())
                        }
                    } else { ProgressView() }
                }.frame(width:233,height:233)
                    .shadow(color:mint.opacity(0.14),radius:28)
                    .task(id:refreshID) {
                        qr = nil
                        await state.waitForPhone { qr = $0 }
                    }
                    .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.didWakeNotification)) { _ in
                        qr = nil
                        refreshID += 1
                    }
            }
            Button(manual ? "Show QR code" : "Enter a code") {
                state.status = "Ready to pair"
                qr = nil
                manual.toggle()
            }.buttonStyle(CapsuleAction()).disabled(state.busy)
            Spacer(minLength:0)
        }.padding(.horizontal,20).frame(maxWidth:.infinity)
    }

    private var guideFlow:some View {
        let pending = chosen.subtracting(relay.browsers).count
        let progress = pending == 0 ? "All selected browsers are connected." :
            "\(chosen.count - pending) of \(chosen.count) connected. Approve Puck in each browser."
        return VStack(alignment:.leading,spacing:16) {
            HStack(spacing:5) {
                ForEach(0..<3) { i in Capsule().fill(i <= step ? mint : Color.white.opacity(0.1)).frame(height:3) }
            }
            HStack {
                title(["Choose your browsers","Connect your browsers","What should pause?"][step])
                Spacer()
                if step == 2 { siteSelection }
                if step == 0 && supported.count > 1 {
                    Button(chosen.count == supported.count ? "Clear" : "Select all") {
                        chosen = chosen.count == supported.count ? [] : Set(supported.map(\.id))
                    }.buttonStyle(.plain).foregroundStyle(mint)
                }
            }
            if step == 2 {
                sites
                login
                HStack {
                    Label("Phone name",systemImage:"iphone")
                    Spacer()
                    TextField("iPhone",text:$phoneLabel).textFieldStyle(.plain)
                        .multilineTextAlignment(.trailing).lineLimit(1)
                        .onChange(of:phoneLabel) { _,text in
                            if text.count > 38 { phoneLabel = String(text.prefix(38)) }
                        }
                }.surface(18).help("Shown only on this Mac")
            } else {
                if step == 1 { Text(progress).foregroundStyle(.secondary) }
                if let issue = setup.error ?? relay.problem { Text(issue).foregroundStyle(.orange) }
                ScrollView {
                    VStack(spacing:9) {
                        ForEach(supported.filter { step == 0 || chosen.contains($0.id) }) { item in
                            if step == 0 {
                                Button { toggle(&chosen, item.id) } label: {
                                    browserRow(item, choosing:true).contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityLabel("Select " + item.name)
                                    .accessibilityAddTraits(chosen.contains(item.id) ? .isSelected : [])
                            } else { browserRow(item) }
                        }
                        if step == 0 && setup.options.contains(where:{!$0.supported}) {
                            Text("Extension unavailable for " + setup.options.filter { !$0.supported }.map(\.name).joined(separator: ", ")).foregroundStyle(.secondary).font(.callout).padding(.top,12)
                        }
                    }
                }
            }
            HStack {
                if step > 0 { Button("Back") { step = step == 2 && chosen.isEmpty ? 0 : step-1 }.buttonStyle(CapsuleAction()) }
                Spacer()
                Button(step == 2 ? "Done" : step == 0 && chosen.isEmpty ? "Skip browsers" : step == 1 && pending > 0 ? "Finish setup later" : "Continue") {
                    if step == 2 { onboarding = false; pane = 0 }
                    else { step = step == 0 && chosen.isEmpty ? 2 : step+1 }
                }.buttonStyle(CapsuleAction(primary:true))
            }
        }
    }
    private func browserRow(_ browser:BrowserOption,choosing:Bool = false) -> some View {
        let live = relay.browsers.contains(browser.id)
        return HStack(spacing:11) {
            Image(nsImage:NSWorkspace.shared.icon(forFile:browser.url.path)).resizable().frame(width:34,height:34)
            VStack(alignment:.leading,spacing:3) {
                Text(browser.name).font(.system(size:14,weight:.semibold))
                if live { Text("Connected").foregroundStyle(mint).font(caption) }
                else if !browser.supported { Text("Extension unavailable").foregroundStyle(.secondary).font(caption) }
                else if browser.safari { Text("Enable in Safari Settings").foregroundStyle(.secondary).font(caption) }
                else if browser.store == nil && browser.gecko { Text("Temporary add-on · Until browser restart").foregroundStyle(.secondary).font(caption) }
                else if browser.store == nil { Text("Local extension").foregroundStyle(.secondary).font(caption) }
                else if browser.gecko { Text(browser.registered ? "Waiting for add-on" : "Firefox Add-ons").foregroundStyle(.secondary).font(caption) }
                else if browser.pilot { Text("Preview").foregroundStyle(.secondary).font(caption) }
                else if browser.registered { Text("Waiting for extension").foregroundStyle(.secondary).font(caption) }
            }
            Spacer()
            if !choosing && !browser.safari && (live || state.rules.strictBrowsers?.contains(browser.id) == true) {
                Toggle("Strict",isOn:Binding(get:{ state.rules.strictBrowsers?.contains(browser.id) == true },
                                            set:{ state.setStrict(browser.id,$0) }))
                    .toggleStyle(.switch).controlSize(.small).tint(mint).disabled(state.active)
                    .accessibilityLabel("Strict mode for \(browser.name)")
            }
            if choosing {
                Image(systemName:chosen.contains(browser.id) ? "checkmark.circle.fill":"circle")
                    .font(.title2).foregroundStyle(chosen.contains(browser.id) ? mint : Color.secondary)
            } else if live {
                Image(systemName:"checkmark.circle.fill").font(.title3).foregroundStyle(mint).padding(.trailing,7)
            } else if browser.supported {
                Button(browser.safari ? "Enable" : browser.store != nil ? "Install" : "Set up") { setup.connect(browser) }
                    .buttonStyle(CapsuleAction()).disabled(state.active)
            }
        }.frame(minHeight:42).surface(12,selected:choosing && chosen.contains(browser.id))
    }
    private func toggle(_ set:inout Set<String>,_ key:String) {
        if !set.insert(key).inserted { set.remove(key) }
    }
    private var navigation:some View {
        HStack(spacing:2) {
            ForEach(sections.indices,id:\.self) { i in
                Button {
                    withAnimation(reduced ? nil : .spring(response:0.32,dampingFraction:0.85)) { pane = i }
                } label: {
                    VStack(spacing:4) {
                        Image(systemName:icons[i]).font(.system(size:16,weight:.semibold)).frame(height:19)
                        Text(sections[i]).font(.system(size:11,weight:.semibold))
                    }.frame(maxWidth:.infinity,minHeight:49)
                        .foregroundStyle(pane == i ? dark : Color.white.opacity(0.85))
                        .background {
                            if pane == i {
                                Capsule().fill(Color(red:1,green:0.99,blue:0.96))
                                    .matchedGeometryEffect(id:"pane",in:selection)
                            }
                        }.contentShape(Capsule())
                }.buttonStyle(TapStyle()).accessibilityAddTraits(i == pane ? .isSelected : [])
            }
        }.padding(5).puckGlass().shadow(color:.black.opacity(0.2),radius:9,y:4)
    }
    private var browsers:some View {
        VStack(alignment:.leading,spacing:10) {
            if let issue = setup.error ?? relay.problem { Text(issue).foregroundStyle(.orange) }
            ScrollView {
                VStack(spacing:9) {
                    if setup.options.contains(where:{ !$0.safari && (relay.browsers.contains($0.id) || state.rules.strictBrowsers?.contains($0.id) == true) }) {
                        Text("Strict hides a browser if its extension disconnects during focus. Tabs stay open. You get one 20-second window to reconnect.")
                            .font(caption).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                    }
                    ForEach(setup.options) { row in browserRow(row) }
                    if setup.options.isEmpty { Text("No browsers found").foregroundStyle(.secondary) }
                }
            }
        }
    }
    private var customSites:[String] {
        (state.rules.savedSites ?? []).union(state.rules.domains).subtracting(Rules.presets).filter(Rules.valid).sorted()
    }
    private var siteOrder:[String] {
        Rules.ordered(customSites + Rules.presets, chosen:state.rules.domains, only:onlySites, recent:recentSite) { $0 }
    }
    private var appOrder:[MacApp] {
        Rules.ordered(state.apps,chosen:state.rules.apps,only:onlyApps,recent:recentApp) { $0.id }
    }
    private var siteSelection:some View {
        let chosen = siteOrder.filter(state.rules.domains.contains)
        return selectionButton(chosen, only:$onlySites, key:\.self) { host in
            mark(host, size:21)
        }
    }
    private var appSelection:some View {
        let chosen = appOrder.filter { state.rules.apps.contains($0.id) }
        return selectionButton(chosen, only:$onlyApps, key:\.id) { item in
            Image(nsImage:NSWorkspace.shared.icon(forFile:item.url.path)).resizable().frame(width:23,height:23)
        }
    }
    private func selectionButton<Item,Icon:View>(_ items:[Item], only:Binding<Bool>,
        key:KeyPath<Item,String>, @ViewBuilder icon:@escaping (Item)->Icon) -> some View {
        Button {
            if pane == 1 && !onboarding { search = "" }
            only.wrappedValue.toggle()
        } label: {
            HStack(spacing:8) {
                if only.wrappedValue {
                    Image(systemName:"xmark.circle.fill")
                } else if !items.isEmpty {
                    HStack(spacing:-5) {
                        ForEach(Array(items.prefix(3)),id:key) { item in
                            icon(item).background(dark,in:RoundedRectangle(cornerRadius:6))
                        }
                    }.accessibilityHidden(true)
                }
                Text(only.wrappedValue ? "Show all" : "\(items.count) selected")
                    .monospacedDigit().font(.system(size:13,weight:.semibold))
            }.foregroundStyle(only.wrappedValue ? dark : mint)
                .padding(.horizontal,13).frame(height:36)
                .background(mint.opacity(only.wrappedValue ? 1 : 0.09),in:Capsule())
                .contentShape(Capsule())
        }.buttonStyle(TapStyle()).disabled(items.isEmpty)
            .help(only.wrappedValue ? "Show all" : "Show selected only")
    }
    private func addSite() {
        guard !state.active else { return }
        guard let host = Rules.host(address) else { siteError = "Enter a domain like reddit.com."; return }
        guard customSites.count < 250 || customSites.contains(host) || Rules.presets.contains(host) else {
            siteError = "Remove a website before adding another."; return
        }
        var rules = state.rules
        if !Rules.presets.contains(host) { rules.savedSites = (rules.savedSites ?? []).union([host]) }
        rules.domains.insert(host)
        recentSite = host
        state.rules = rules
        address = ""
        siteError = nil
    }
    private var sites:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:10) {
                HStack(spacing:9) {
                    Image(systemName:"link").foregroundStyle(.secondary)
                    TextField("Add a website or paste a URL",text:$address)
                        .textFieldStyle(.plain).onSubmit(addSite).onChange(of:address) { _,_ in siteError = nil }
                }.padding(.horizontal,3).surface(13)
                Button { addSite() } label: { Label("Add",systemImage:"plus") }
                    .buttonStyle(CapsuleAction(primary:true)).disabled(address.isEmpty)
            }.disabled(state.active)
            if let siteError { Text(siteError).font(caption).foregroundStyle(.orange) }
            if relay.browsers.isEmpty && !onboarding {
                Button("Connect a browser to pause sites →") { pane = 2 }.buttonStyle(.plain).foregroundStyle(mint)
            } else if !state.rules.domains.subtracting(Rules.suggestions).isEmpty {
                Text("Allow new sites in the Puck extension in each browser.").font(caption).foregroundStyle(mint)
            }
            ScrollView {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:145),spacing:10)],spacing:10) {
                    ForEach(siteOrder,id:\.self) { host in
                        siteTile(host)
                    }
                }.padding(.bottom,4)
            }.id(onlySites).disabled(state.active)
        }
    }
    private static let marks: [String:NSImage] = {
        var result = [String:NSImage]()
        for host in Rules.presets {
            for ext in ["png","ico","webp"] {
                if let url = Bundle.main.url(forResource:host,withExtension:ext,subdirectory:"SiteIcons"),
                   let image = NSImage(contentsOf:url) { result[host] = image; break }
            }
        }
        return result
    }()
    private func mark(_ host:String, size:CGFloat = 36) -> some View {
        ZStack {
            if let image = Self.marks[host] ?? Rules.presets.first(where:{ host.hasSuffix("." + $0) }).flatMap({Self.marks[$0]}) {
                Image(nsImage:image).resizable().scaledToFit()
            } else {
                Text(host.prefix(1).uppercased()).font(.system(size:size * 0.55,weight:.bold,design:.rounded)).foregroundStyle(mint)
            }
        }.frame(width:size,height:size).background(host == "x.com" ? Color.white : mint.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius:size * 0.27)).accessibilityHidden(true)
    }
    private func check(_ on:Bool) -> some View {
        Image(systemName:on ? "checkmark.circle.fill" : "circle").font(.system(size:17,weight:.medium))
            .foregroundStyle(on ? mint : .white.opacity(0.25)).accessibilityHidden(true)
    }
    private func siteTile(_ host:String) -> some View {
        let on = state.rules.domains.contains(host)
        let custom = !Rules.presets.contains(host)
        return Button {
            var rules = state.rules
            if custom { rules.savedSites = (rules.savedSites ?? []).union([host]) }
            toggle(&rules.domains,host)
            if rules.domains.isEmpty { onlySites = false }
            if rules.domains.contains(host) { recentSite = host }
            withAnimation(reduced ? nil : .snappy(duration:0.22)) { state.rules = rules }
        } label: {
            VStack(alignment:.leading,spacing:12) {
                HStack(alignment:.top) {
                    mark(host)
                    Spacer()
                    check(on)
                }
                Text(host).font(.system(size:13,weight:.semibold)).lineLimit(1).truncationMode(.middle)
            }.surface(14,selected:on)
        }.buttonStyle(TapStyle()).help(host).accessibilityLabel(host)
            .accessibilityAddTraits(on ? .isSelected : [])
            .contextMenu {
                if custom {
                    Button("Remove website",role:.destructive) {
                        guard !state.active else { return }
                        var rules = state.rules
                        rules.domains.remove(host)
                        if rules.domains.isEmpty { onlySites = false }
                        rules.savedSites?.remove(host)
                        state.rules = rules
                    }
                }
            }
    }
    private var apps:some View {
        VStack(spacing:12) {
            HStack(spacing:9) {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField("Search Mac apps",text:$search).textFieldStyle(.plain)
            }.surface(14)
            ScrollView {
                let matches = appOrder.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
                if matches.isEmpty { Text("No matching apps").foregroundStyle(.secondary).padding() }
                LazyVGrid(columns:[GridItem(.adaptive(minimum:210),spacing:9)],spacing:9) {
                    ForEach(matches) { item in
                        let on = state.rules.apps.contains(item.id)
                        Button {
                            guard !state.active else { return }
                            var rules = state.rules
                            toggle(&rules.apps,item.id)
                            if !on { recentApp = item.id }
                            if !state.apps.contains(where:{ rules.apps.contains($0.id) }) { onlyApps = false }
                            withAnimation(reduced ? nil : .snappy(duration:0.22)) { state.rules = rules }
                        } label: {
                            HStack(spacing:8) {
                                Image(nsImage:NSWorkspace.shared.icon(forFile:item.url.path)).resizable().frame(width:36,height:36)
                                Text(item.name).font(.system(size:13,weight:.semibold)).lineLimit(1)
                                Spacer(minLength:0)
                                check(on)
                            }.surface(11,selected:on)
                        }.buttonStyle(TapStyle()).help(item.name).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }.id(onlyApps).disabled(state.active)
        }
    }
    private func setting(_ symbol:String,_ label:String) -> some View {
        HStack(spacing:12) {
            Image(systemName:symbol).font(.system(size:15)).frame(width:22).foregroundStyle(mint)
            Text(label).font(.system(size:14,weight:.medium))
            Spacer()
        }
    }
    private var login:some View {
        HStack {
            setting("power","Open at login")
            if setup.login == .requiresApproval {
                Button("Approve in Settings") { SMAppService.openSystemSettingsLoginItems() }.buttonStyle(CapsuleAction())
            } else {
                let on = setup.login == .enabled
                Button { setup.loginItem(!on) } label: {
                    Capsule().fill(on ? mint : Color.white.opacity(0.19)).frame(width:44,height:26)
                        .overlay(alignment:on ? .trailing : .leading) {
                            Circle().fill(on ? dark : .white).frame(width:20,height:20).padding(3)
                        }.animation(reduced ? nil : .snappy(duration:0.2),value:on)
                }.buttonStyle(TapStyle()).accessibilityLabel("Open at login").accessibilityValue(on ? "On" : "Off")
            }
        }.surface(18)
    }
    private func statusRow(_ icon:String,_ label:String,_ value:String) -> some View {
        HStack {
            setting(icon,label)
            Text(value).foregroundStyle(.secondary).font(.system(size:13,weight:.medium))
        }.frame(height:34)
    }
    private var settings:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                login
                HStack {
                    Label("Phone name",systemImage:"iphone")
                    Spacer()
                    TextField("iPhone",text:$phoneLabel).textFieldStyle(.plain)
                        .multilineTextAlignment(.trailing).lineLimit(1)
                        .onChange(of:phoneLabel) { _,text in
                            if text.count > 38 { phoneLabel = String(text.prefix(38)) }
                        }
                }.surface(18).help("Shown only on this Mac")
                VStack(spacing:10) {
                    statusRow("antenna.radiowaves.left.and.right","Nearby",state.receivingNearby ? "Ready" : "Unavailable")
                    Divider()
                    statusRow("icloud","Cloud sync",state.liveConnected ? "Live" : "Reconnecting")
                    Divider()
                    statusRow("arrow.triangle.2.circlepath","Last update",state.lastRoute ?? "Waiting")
                }.surface(18)
                if let issue = setup.error { Text(issue).foregroundStyle(.orange) }
                HStack {
                    Button("Disconnect iPhone") { disconnecting = true }.disabled(state.active)
                    Spacer()
                    Button("Quit Puck") { state.quitIfIdle() }.help("Stops Mac blocking until you reopen Puck. Close the window to keep Puck running.")
                }.buttonStyle(CapsuleAction()).padding(.top,4)
            }
        }
    }
    private func guide(_ item:BrowserOption) -> some View {
        let address = item.gecko ? "about:debugging#/runtime/this-firefox" : (item.edge ? "edge://extensions" : "chrome://extensions")
        return VStack(alignment:.leading,spacing:18) {
            Text("Set up " + item.name).font(.system(size:27,weight:.medium,design:.serif))
            Text(item.gecko ? "This add-on lasts until you quit " + item.name + "." : "Load the extension included with Puck.").foregroundStyle(.secondary)
            Text("1. Open this address in " + item.name + ".")
            HStack {
                Text(address).font(.system(.callout,design:.monospaced)).textSelection(.enabled)
                Spacer()
                Button("Copy & open " + item.name) { copy(address); NSWorkspace.shared.openApplication(at:item.url,configuration:.init()) }
            }
            Text(item.gecko ? "2. Choose Load Temporary Add-on. Select manifest.json. Repeat after restarting the browser." : "2. Enable Developer mode, choose Load unpacked and select the Chromium folder.")
            Text("In the file picker press ⇧⌘G, then paste the copied path.").font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Copy path") { copy(item.package.path) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.package]) }
                Spacer()
                Button("Done") { setup.guide = nil }.keyboardShortcut(.defaultAction)
            }
        }.buttonStyle(CapsuleAction()).frame(width:430).padding(26).background(Color(white:0.115)).preferredColorScheme(.dark)
    }
    private func copy(_ text:String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text,forType:.string)
    }
}
