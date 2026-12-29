import AppKit
import CoreServices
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
            if active { enforce() }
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
    private var submitting = false
    var active: Bool { session?.started != nil && session?.matchesRelease(release) != true }

    func endFromMac(_ expected:CompanionState) {
        guard active, let session, session.started == expected.started,
              session.matchesRelease(expected), let version = session.version else { return }
        let request = CompanionState(started:session.started,version:version)
        release = request
        UserDefaults.standard.set(try? JSONEncoder().encode(request),forKey:"pendingMacRelease")
        blocked = nil
        showEmergency = false
        enforce()
        Task { await self.sendRelease() }
    }
    private func sendRelease() async {
        guard let key = token, let request = release, !submitting, !suspended,
              releaseStatus != "Open Block on iPhone to finish." else { return }
        submitting = true
        defer { submitting = false }
        var result = "Mac unlocked. Waiting for internet…"
        do {
            let reply = try await CompanionTransport.call("release",token:key,body:request)
            if reply.ok == true { result = "Open Block on iPhone to finish." }
        } catch let issue as CompanionTransport.Issue where issue.status == 409 {
            result = "Pairing changed. Check Block on iPhone."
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
        nearby.apply = { [weak self] state in
            guard let self, self.paired, !self.suspended, state.supersedes(self.session) else { return false }
            self.accept(state,route:"Nearby")
            return true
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
            records[id] = MacApp(id:id,name:name,url:url)
        }
        apps = records.values.sorted { a,b in
            if browsers.contains(a.id) != browsers.contains(b.id) { return browsers.contains(a.id) }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    func pair(_ code: String) async {
        guard !busy, !paired else { return }
        busy = true
        defer { busy = false }
        let key = CompanionTransport.credential()
        do {
            let dir = location.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let reply = try await CompanionTransport.call("claim", token:key, body:.init(code:code,nearby:true))
            try Data(key.utf8).write(to:location, options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o600], ofItemAtPath:location.path)
            token = key
            paired = true
            receiveSnapshot(reply)
            startSync(immediate:false)
        } catch { status = error.localizedDescription }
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

    private func accept(_ data: CompanionState,route:String) {
        if status != "Connected" { status = "Connected" }
        guard data.supersedes(session) else { return }
        lastRoute = route
        if session?.version != data.version || session?.started != data.started || session?.mode != data.mode || session == nil {
            let wasActive = active
            if !data.matchesRelease(session) { showEmergency = false }
            if release != nil && !data.matchesRelease(release) { resetRelease() }
            session = data
            if !active { blocked = nil }
            UserDefaults.standard.set(try? JSONEncoder().encode(data),forKey:"lastSession")
            if active != wasActive || (data.started != nil && relay.preview) { enforce() }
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
    private func enforce() {
        let center = NSWorkspace.shared.notificationCenter
        if let activation { center.removeObserver(activation); self.activation = nil }
        relay.update(active && !suspended ? rules.effectiveDomains : [])
        guard active && !suspended && (!rules.apps.isEmpty || rules.browsers) else { return }
        activation = center.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in self?.checkFrontApp() }
        }
        checkFrontApp()
    }

    private func checkFrontApp() {
        guard active && !suspended, let current = NSWorkspace.shared.frontmostApplication,
              let id = current.bundleIdentifier, id != Bundle.main.bundleIdentifier,
              !(showEmergency && id == "com.apple.MobileSMS"),
              rules.apps.contains(id) || (rules.browsers && browsers.contains(id)) else { return }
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

@main struct BlockMac: App {
    @NSApplicationDelegateAdaptor(LaunchDelegate.self) private var launchDelegate
    @StateObject private var state = Companion()
    var body: some Scene {
        Window("Block for Mac", id:"main") {
            MainScreen(state:state, relay:state.relay, setup:state.setup)
                .frame(width:520,height:648)
                .preferredColorScheme(.dark)
        }.windowStyle(.hiddenTitleBar).windowResizability(.contentSize).defaultPosition(.center)
        MenuBarExtra {
            QuickPanel(state:state,relay:state.relay).preferredColorScheme(.dark)
        } label: {
            Image(nsImage:MenuIcon.icon).accessibilityLabel(state.active ? "Block · Focusing" : "Block")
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

private struct CapsuleAction: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.system(size:13,weight:.semibold))
            .foregroundStyle(primary ? dark : Color.white)
            .padding(.horizontal,16).frame(minHeight:34)
            .background((primary ? Color(white:0.96) : Color.white.opacity(0.09)),in:Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.09)))
            .opacity(enabled ? (configuration.isPressed ? 0.65 : 1) : 0.38)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .contentShape(Capsule())
    }
}
private extension View {
    func surface(_ inset:CGFloat = 16) -> some View {
        padding(inset).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.white.opacity(0.047),in:RoundedRectangle(cornerRadius:20))
            .overlay(RoundedRectangle(cornerRadius:20).strokeBorder(.white.opacity(0.048)))
    }
}
private struct Brand:View {
    var body:some View {
        HStack(spacing:7) {
            Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:40,height:40)
            Text("Block").font(.system(size:29,weight:.semibold,design:.serif)).tracking(-1)
        }
    }
}
private struct FocusCard:View {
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
                Text(state.release == nil ? (state.status == "Connected" ? "iPhone connected" : state.status) : state.releaseStatus ?? "Sending to iPhone…")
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
            HStack {
                Brand()
                Spacer()
                Button { open() } label: { Image(systemName:"gearshape").padding(5) }.help("Open settings")
                Button { NSApp.terminate(nil) } label: { Image(systemName:"power").padding(5) }.help("Quit Block")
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
                if state.active {
                    Button { open(true) } label: { Text("Emergency unlock").frame(maxWidth:.infinity) }.buttonStyle(CapsuleAction())
                } else {
                    Button { open() } label: { Text("Manage Block").frame(maxWidth:.infinity) }.buttonStyle(CapsuleAction(primary:true))
                }
            } else {
                Button { open() } label: { Text("Connect your iPhone").frame(maxWidth:.infinity) }.buttonStyle(CapsuleAction(primary:true))
            }
        }.padding(18).frame(width:330).background(dark)
    }
}

@MainActor private final class Messenger:NSObject, ObservableObject, NSSharingServiceDelegate {
    @Published var error:String?
    @Published var composing = false
    private var service:NSSharingService?
    private var completed:(()->Void)?
    func compose(_ done:@escaping ()->Void) {
        let items:[Any] = ["I’m using an emergency unlock to end my Block session. Thanks for keeping me accountable."]
        guard let message = NSSharingService(named:.composeMessage), message.canPerform(withItems:items) else {
            error = "Messages is unavailable. You can still unlock privately."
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
    @State private var confirm = false
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            Image(systemName:"lock.open").font(.system(size:27)).foregroundStyle(mint)
            Text(confirm ? "Unlock privately?" : "Emergency unlock").font(.system(size:28,weight:.medium,design:.serif))
            Text(confirm ? "End this session without sending a message." : "Choose who to tell in Messages. Review the message and press Send to end this session.")
                .fixedSize(horizontal:false,vertical:true)
            Text("Your Mac unlocks first. Open Block on your iPhone while online to finish there.").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if let issue = messenger.error { Text(issue).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
            if confirm {
                Button("End session without a message") { state.endFromMac(expected) }.buttonStyle(CapsuleAction(primary:true))
            } else {
                Button("Continue in Messages") { messenger.compose { state.endFromMac(expected) } }
                    .buttonStyle(CapsuleAction(primary:true)).disabled(messenger.composing)
                Button("Unlock privately…") { confirm = true }.buttonStyle(.plain).disabled(messenger.composing)
            }
            Button("Keep focusing") { state.showEmergency = false }.buttonStyle(.plain).foregroundStyle(.secondary).keyboardShortcut(.cancelAction)
        }.padding(28).frame(width:402).background(dark).onDisappear { messenger.cancel() }
    }
}

private struct MainScreen:View {
    @ObservedObject var state:Companion
    @ObservedObject var relay:TabRelay
    @ObservedObject var setup:BrowserSetup
    @State private var pane = 0
    @State private var code = ""
    @State private var search = ""
    @State private var disconnecting = false
    @State private var onboarding = false
    @State private var browserTrial = false
    @State private var chosen = Set<String>()
    @State private var step = 0
    @State private var testing = "youtube.com"
    private let sections = ["Browsers","Websites","Mac apps","Settings"]
    private let names = ["instagram.com":"Instagram","youtube.com":"YouTube","x.com":"X"]
    private var supported:[BrowserOption] { setup.options.filter { $0.supported } }
    private var caption:Font { .system(size:12,weight:.medium) }
    private func title(_ text:String) -> some View {
        Text(text).font(.system(size:27,weight:.medium,design:.serif)).tracking(-0.6)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Brand()
                Spacer()
                if browserTrial && !state.paired {
                    Button("Back to pairing") {
                        if relay.preview { relay.togglePreview() }
                        browserTrial = false
                    }.buttonStyle(CapsuleAction())
                } else if state.paired && onboarding {
                    Button("Finish later") { onboarding = false }.buttonStyle(.plain).foregroundStyle(.secondary)
                } else if state.active {
                    Button("Emergency unlock") { state.showEmergency = true }.buttonStyle(CapsuleAction())
                } else if state.paired {
                    Button("Setup guide") { startGuide() }.buttonStyle(CapsuleAction())
                }
            }
            if browserTrial && !state.paired {
                title("Try it in your browser")
                Text("Connect the extension, open YouTube, then start a 30-second test. No phone or tag required.")
                    .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                browsers
            } else if !state.paired { pairing }
            else if onboarding && !state.active { guideFlow }
            else {
                FocusCard(state:state,relay:relay)
                HStack(spacing:3) {
                    ForEach(sections.indices,id:\.self) { i in
                        Button { pane = i } label: {
                            Text(sections[i]).font(.system(size:13,weight:.semibold))
                                .frame(maxWidth:.infinity,minHeight:35)
                                .foregroundStyle(pane == i ? dark : Color(white:0.76))
                                .background(pane == i ? Color(white:0.96) : .clear,in:Capsule())
                                .contentShape(Capsule())
                        }.buttonStyle(.plain)
                    }
                }.padding(4).background(.black.opacity(0.32),in:Capsule())
                if let blocked = state.blocked { Text("\(blocked) is paused.").foregroundStyle(mint) }
                switch pane {
                case 1: sites
                case 2: apps
                case 3: settings
                default: browsers
                }
            }
            Spacer(minLength:0)
        }.padding(.horizontal,26).padding(.top,30).padding(.bottom,14)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(dark.ignoresSafeArea())
            .tint(mint)
            .onAppear { setup.refresh() }
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in setup.refresh() }
            .onChange(of:state.active) { _,active in
                if active { onboarding = false; setup.guide = nil; disconnecting = false }
            }
            .sheet(item:$setup.guide) { item in guide(item) }
            .sheet(isPresented:$state.showEmergency) {
                if let snapshot = state.session { EmergencySheet(state:state,expected:snapshot) }
            }
            .alert("Disconnect this Mac?",isPresented:$disconnecting) {
                Button("Cancel",role:.cancel) {}
                Button("Disconnect",role:.destructive) { Task { await state.disconnect(); code = ""; pane = 0 } }
            } message: { Text("Your iPhone stays paired with your physical Block.") }
    }
    private func startGuide() {
        chosen = relay.browsers
        step = 0
        onboarding = true
    }
    private var pairing:some View {
        VStack(spacing:19) {
            Spacer()
            Image(systemName:"laptopcomputer.and.iphone").font(.system(size:55,weight:.light)).foregroundStyle(mint)
            title("Connect your iPhone")
            Text("In Block, open Settings → Connect Mac.\nEnter your pairing code here.").multilineTextAlignment(.center).foregroundStyle(.secondary).lineSpacing(4)
            TextField("12-character code",text:$code).textFieldStyle(.plain).multilineTextAlignment(.center)
                .font(.system(size:20,weight:.medium,design:.monospaced)).surface(17)
                .onChange(of:code) { _,s in code = String(s.uppercased().filter { "ABCDEF0123456789".contains($0) }.prefix(12)) }
            if state.status != "Ready to pair" && !state.busy { Text(state.status).foregroundStyle(.orange) }
            Button { Task { await state.pair(code); if state.paired { code = ""; startGuide() } } } label: {
                Text(state.busy ? "Connecting…" : "Connect Mac").frame(maxWidth:.infinity,minHeight:45)
            }.buttonStyle(CapsuleAction(primary:true)).disabled(code.count != 12 || state.busy)
            Button("Try browser blocking first") { browserTrial = true }
                .buttonStyle(.plain).foregroundStyle(mint).disabled(state.busy)
            Spacer()
        }.padding(.horizontal,24)
    }

    private var guideFlow:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:5) {
                ForEach(0..<3) { i in Capsule().fill(i <= step ? mint : Color.white.opacity(0.1)).frame(height:3) }
            }
            title(["Choose your browsers","Connect each browser","What should pause?"][step])
            if step == 2 {
                sites
                login
            } else {
                Text(step == 0 ? "Pick as many as you use. You can add more later." : "Approve Block in each browser. Come back here to check the connection.")
                    .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                if let issue = setup.error ?? relay.problem { Text(issue).foregroundStyle(.orange) }
                ScrollView {
                    VStack(spacing:2) {
                        ForEach(supported.filter { step == 0 || chosen.contains($0.id) }) { item in
                            browserRow(item, choosing:step == 0)
                        }
                        if step == 0 && setup.options.contains(where:{!$0.supported}) {
                            Text("Unlisted browsers don’t have an extension in this build.").foregroundStyle(.secondary).font(.callout).padding(.top,12)
                        }
                    }.surface(12)
                }
            }
            HStack {
                if step > 0 { Button("Back") { step = step == 2 && chosen.isEmpty ? 0 : step-1 }.buttonStyle(CapsuleAction()) }
                Spacer()
                Button(step == 2 ? "Done" : step == 0 && chosen.isEmpty ? "Skip browsers" : "Continue") {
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
                if state.rules.apps.contains(browser.id) || state.rules.browsers { Text("Whole browser paused during focus").font(caption).foregroundStyle(.orange) }
                else if live { Text("Connected").foregroundStyle(mint).font(caption) }
                else if !browser.supported { Text("Extension unavailable").foregroundStyle(.secondary).font(caption) }
                else if browser.safari { Text("Enable in Safari · Preview").foregroundStyle(.secondary).font(caption) }
                else if browser.pilot { Text("Preview · Verify with a test tab").foregroundStyle(.secondary).font(caption) }
                else if browser.registered { Text("Waiting for extension").foregroundStyle(.secondary).font(caption) }
            }
            Spacer()
            if choosing {
                Button { toggle(&chosen,browser.id) } label: {
                    Image(systemName:chosen.contains(browser.id) ? "checkmark.circle.fill":"circle").font(.title2).foregroundStyle(mint)
                }.buttonStyle(.plain).accessibilityLabel("Select " + browser.name)
            } else if live {
                Image(systemName:"checkmark.circle.fill").font(.title3).foregroundStyle(mint).padding(.trailing,7)
            } else if browser.supported {
                Button(browser.registered ? "Set up" : "Connect") { setup.connect(browser) }
                    .buttonStyle(CapsuleAction()).disabled(state.active)
            }
        }.frame(minHeight:49).padding(.horizontal,3)
    }
    private func toggle(_ set:inout Set<String>,_ key:String) {
        if !set.insert(key).inserted { set.remove(key) }
    }
    private var browsers:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("Your browsers").font(.headline)
                Spacer()
                Button { setup.refresh() } label: { Image(systemName:"arrow.clockwise") }.buttonStyle(.plain).help("Find browsers")
            }
            if let issue = setup.error ?? relay.problem { Text(issue).foregroundStyle(.orange) }
            ScrollView {
                VStack(spacing:3) {
                    ForEach(setup.options) { row in browserRow(row) }
                }.surface(11)
            }.scrollIndicators(.hidden)
            if !relay.browsers.isEmpty && !state.active {
                HStack {
                    Image(systemName:"play.circle").foregroundStyle(mint)
                    Text("Test an open tab for 30 seconds").foregroundStyle(.secondary).font(.callout)
                    Spacer()
                    Button(relay.preview ? "End test" : "Test YouTube") { testing = "youtube.com"; relay.togglePreview() }.buttonStyle(CapsuleAction())
                }
            } else if relay.browsers.isEmpty { Text("Connect an extension to pause pages in that browser.").foregroundStyle(.secondary) }
        }
    }
    private var sites:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Pause these sites in connected browsers.").foregroundStyle(.secondary)
            VStack(spacing:6) {
                ForEach(Rules.suggestions,id:\.self) { host in
                    HStack(spacing:12) {
                        Image(systemName:host == "youtube.com" ? "play.rectangle.fill" : host == "instagram.com" ? "camera" : "xmark")
                            .font(.system(size:17,weight:.medium)).frame(width:32,height:32)
                        Text(names[host] ?? host).font(.system(size:14,weight:.semibold))
                        Spacer()
                        if !onboarding && !relay.browsers.isEmpty && !state.active && (!relay.preview || testing == host) {
                            Button(relay.preview ? "End test" : "Test") { testing = host; relay.togglePreview(host) }.buttonStyle(CapsuleAction())
                                .accessibilityLabel((relay.preview ? "End test " : "Test ") + (names[host] ?? host))
                        }
                        Toggle(host,isOn:Binding(get:{state.rules.domains.contains(host)},set:{_ in toggle(&state.rules.domains,host)}))
                            .labelsHidden().toggleStyle(.switch).disabled(state.active)
                    }.frame(height:48)
                }
            }.surface(12)
            if relay.browsers.isEmpty { Text("No extension connected. Choose a browser in setup.").foregroundStyle(.orange) }
            if !state.rules.domains.subtracting(Rules.suggestions).isEmpty {
                Text("Your other saved domains are inactive. Only the sites above have extension support.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
    private var apps:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField("Search Mac apps",text:$search).textFieldStyle(.plain)
            }.surface(12)
            Toggle("Pause entire browsers",isOn:$state.rules.browsers).toggleStyle(.switch)
            ScrollView {
                LazyVStack(spacing:3) {
                    ForEach(state.apps.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { app in
                        Toggle(isOn:Binding(get:{ state.rules.apps.contains(app.id) },set:{_ in toggle(&state.rules.apps,app.id)})) {
                            HStack {
                                Image(nsImage:NSWorkspace.shared.icon(forFile:app.url.path)).resizable().frame(width:29,height:29)
                                Text(app.name)
                                Spacer()
                            }
                        }.toggleStyle(.switch).padding(.horizontal,5).frame(height:41)
                    }
                }.surface(8)
            }
        }.disabled(state.active)
    }
    private var login:some View {
        HStack {
            Label("Open at login",systemImage:"power")
            Spacer()
            if setup.login == .requiresApproval {
                Button("Approve in Settings") { SMAppService.openSystemSettingsLoginItems() }.buttonStyle(CapsuleAction())
            } else {
                Toggle("Open at login",isOn:Binding(get:{setup.login == .enabled},set:{setup.loginItem($0)})).labelsHidden().toggleStyle(.switch)
            }
        }.surface()
    }
    private var settings:some View {
        VStack(alignment:.leading,spacing:16) {
            login
            VStack(spacing:15) {
                LabeledContent("Nearby",value:state.receivingNearby ? "Ready" : "Unavailable")
                LabeledContent("Cloud sync",value:state.liveConnected ? "Live" : "Reconnecting")
                if let route = state.lastRoute { LabeledContent("Last update",value:route) }
            }.surface()
            Text("Close this window to keep Block running in the menu bar.").foregroundStyle(.secondary).font(.callout)
            if let issue = setup.error { Text(issue).foregroundStyle(.orange) }
            Spacer()
            HStack {
                Button("Disconnect iPhone") { disconnecting = true }.disabled(state.active)
                Spacer()
                Button("Quit Block") { NSApp.terminate(nil) }
            }.buttonStyle(CapsuleAction())
        }
    }
    private func guide(_ item:BrowserOption) -> some View {
        let address = item.gecko ? "about:debugging#/runtime/this-firefox" : (item.edge ? "edge://extensions" : "chrome://extensions")
        return VStack(alignment:.leading,spacing:18) {
            Text("Test in " + item.name).font(.system(size:27,weight:.medium,design:.serif))
            Text("This development build has no published store listing yet.").foregroundStyle(.secondary)
            Text("1. Open this address in " + item.name + ".")
            HStack {
                Text(address).font(.system(.callout,design:.monospaced)).textSelection(.enabled)
                Spacer()
                Button("Copy") { copy(address) }
            }
            Text(item.gecko ? "2. Choose Load Temporary Add-on. Select manifest.json. Repeat after restarting the browser." : "2. Enable Developer mode, choose Load unpacked and select the Chromium folder.")
            Text("In the file picker press ⇧⌘G, then paste the copied path.").font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Copy path") { copy(item.package.path) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.package]) }
                Spacer()
                Button("Done") { setup.guide = nil }.keyboardShortcut(.defaultAction)
            }
        }.frame(width:390).padding(26).background(Color(white:0.115)).preferredColorScheme(.dark)
    }
    private func copy(_ text:String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text,forType:.string)
    }
}
