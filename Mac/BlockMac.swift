import AppKit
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
    let filter = FilterClient()
    let shield = BrowserShield()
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
    var active: Bool { session?.started != nil }

    init() {
        if let saved = UserDefaults.standard.data(forKey: "rules"), let values = try? JSONDecoder().decode(Rules.self, from: saved) { rules = values }
        if let data = try? Data(contentsOf: location), let key = String(data:data, encoding:.utf8), key.count == 64 {
            token = key
            paired = true
            status = "Connecting…"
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
                self.filter.update([])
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
            var elapsed = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(15),tolerance:.seconds(1)) }
                catch { return }
                guard let self, self.token == key, !self.suspended else { return }
                if self.liveConnected != self.live.connected { self.liveConnected = self.live.connected }
                elapsed += 15
                if self.active {
                    self.shield.refreshTrust()
                    if !self.filter.filtering { self.filter.update(self.rules.effectiveDomains) }
                }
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
            session = data
            if !active { blocked = nil }
            UserDefaults.standard.set(try? JSONEncoder().encode(data),forKey:"lastSession")
            if active != wasActive { enforce() }
        }
        if active && !suspended && !rules.domains.isEmpty && !filter.filtering {
            filter.update(rules.effectiveDomains)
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
        // Approval can change in Settings while Block stays in the background.
        // Reuse the normal sync cycle, including manual refresh, while waiting.
        if filter.status == .requiresApproval { filter.refresh() }
        if active { shield.refreshTrust() }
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
        filter.update(active && !suspended ? rules.effectiveDomains : [])
        shield.configure(rules,browsers:browsers,session:active && !suspended)
        guard active && !suspended && (!rules.apps.isEmpty || rules.browsers) else { return }
        activation = center.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in self?.checkFrontApp() }
        }
        checkFrontApp()
    }

    private func checkFrontApp() {
        guard active && !suspended, let current = NSWorkspace.shared.frontmostApplication,
              let id = current.bundleIdentifier, id != Bundle.main.bundleIdentifier,
              rules.apps.contains(id) || (rules.browsers && browsers.contains(id)) else { return }
        blocked = current.localizedName ?? "App"
        // Preserve unsaved documents. No force quits, settings changes or browser history.
        _ = current.hide()
        NSApp.activate(ignoringOtherApps:true)
        NSApp.windows.first(where: { $0.identifier?.rawValue.contains("main") == true })?.makeKeyAndOrderFront(nil)
    }
}

@main struct BlockMac: App {
    @StateObject private var state = Companion()
    init() {
        if CommandLine.arguments.contains("--filter-status") {
            let bundled = FilterClient.hasHelper(in: Bundle.main.bundleURL)
            let signed = FilterIdentity.requirement(FilterIdentity.label) != nil
            let status = FilterClient().status
            print("helper=\(bundled) signed=\(signed) status=\(status.rawValue) needsRegistration=\(FilterClient.needsRegistration(status))")
            exit(0)
        }
    }
    var body: some Scene {
        Window("Block for Mac", id:"main") {
            MainScreen(state:state).frame(width:480,height:610)
                .preferredColorScheme(.dark)
        }.windowResizability(.contentSize).defaultPosition(.center)
        MenuBarExtra("Block",systemImage:state.active ? "lock.fill" : "square.stack.3d.up") {
            Bar(state:state)
        }
    }
}

private struct Bar: View {
    @ObservedObject var state: Companion
    @Environment(\.openWindow) var openWindow
    var body: some View {
        Text(state.active ? state.session?.mode ?? "Focusing" : state.status)
        if state.paired {
            Text(state.receivingNearby ? "Nearby receiver ready" : "Nearby unavailable")
            Text(state.liveConnected ? "Cloud updates live" : "Cloud updates reconnecting")
            if let route = state.lastRoute { Text("Last update · " + route) }
        }
        Button("Show Block") { openWindow(id:"main"); NSApp.activate(ignoringOtherApps:true) }
        if state.paired {
            Button("Sync now") { Task { await state.poll() } }
            Button("Disconnect this Mac") { Task { await state.disconnect() } }
        }
        Divider()
        Button("Quit Block") { NSApp.terminate(nil) }
    }
}

private struct MainScreen: View {
    @ObservedObject var state: Companion
    @State private var code = ""
    @State private var search = ""
    @AppStorage("showWebsites") private var sites = false
    @State private var disconnecting = false
    private var heading: Font { .system(size:34,weight:.medium,design:.serif) }
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:58,height:58).clipShape(RoundedRectangle(cornerRadius:14))
                VStack(alignment:.leading,spacing:4) {
                    Text("Block").font(heading)
                    HStack(spacing:6) {
                        Circle().fill(state.paired && state.status == "Connected" ? mint : .secondary).frame(width:7,height:7)
                        Text(state.status == "Connected" && state.liveConnected ? "Connected · Live" : state.status).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer()
                if state.paired {
                    Button { Task { await state.poll() } } label: { Image(systemName:"arrow.clockwise") }.help("Sync now")
                    Button("Disconnect") { disconnecting = true }
                }
            }
            if state.paired {
                HStack {
                    Label(state.active ? state.session?.mode ?? "Focus" : "Ready to focus",systemImage:state.active ? "lock.fill":"checkmark.circle")
                        .font(.title3.bold()).foregroundStyle(mint)
                    Spacer()
                    if let start = state.session?.started { Text(Date(timeIntervalSince1970:Double(start)), style:.timer).monospacedDigit() }
                }.padding(16).background(mint.opacity(0.09),in:RoundedRectangle(cornerRadius:18))
                if let name = state.blocked { Text("\(name) is paused. Scan your Block to end the session.").font(.callout) }
                Picker("Rules",selection:$sites) { Text("Mac apps").tag(false); Text("Websites").tag(true) }
                    .labelsHidden().pickerStyle(.segmented)
                if sites { WebsiteRules(rules:$state.rules,filter:state.filter,shield:state.shield,active:state.active) }
                else { apps }
            } else {
                Spacer()
                VStack(spacing:20) {
                    Image(systemName:"iphone.and.arrow.forward").font(.system(size:40)).foregroundStyle(mint)
                    Text("Pair your iPhone").font(heading)
                    Text("In Block on iPhone, open Settings → Connect Mac.\nEnter the code shown there.").multilineTextAlignment(.center).foregroundStyle(.secondary)
                    TextField("12-character code",text:$code).textFieldStyle(.plain).multilineTextAlignment(.center)
                        .font(.system(size:22,design:.monospaced)).padding(14).background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:16))
                        .onChange(of:code) { _,s in code = String(s.uppercased().filter { "ABCDEF0123456789".contains($0) }.prefix(12)) }
                    Button { Task { await state.pair(code) } } label: {
                        Text(state.busy ? "Pairing…" : "Connect Mac").font(.headline).foregroundStyle(.black)
                            .frame(maxWidth:.infinity,minHeight:46).background(.white,in:Capsule())
                    }.buttonStyle(.plain).disabled(code.count != 12 || state.busy).opacity(code.count == 12 ? 1 : 0.5)
                    Text("Keep Block running in the menu bar to follow your sessions.").font(.caption).foregroundStyle(.secondary)
                }.padding(26).frame(maxWidth:.infinity).background(.white.opacity(0.04),in:RoundedRectangle(cornerRadius:24))
                Spacer()
            }
        }.padding(26).background(dark)
            .alert("Disconnect this Mac?",isPresented:$disconnecting) {
                Button("Cancel",role:.cancel) {}
                Button("Disconnect",role:.destructive) { Task { await state.disconnect() } }
            } message: { Text("Mac blocking stops. Your phone session continues.") }
    }
    private var apps: some View {
        VStack(alignment:.leading,spacing:12) {
            Toggle("Pause entire browsers",isOn:$state.rules.browsers).toggleStyle(.switch).tint(mint)
            Text("For individual sites, leave browsers off and use Websites.").font(.caption).foregroundStyle(.secondary)
            TextField("Search apps",text:$search).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(spacing:4) {
                    ForEach(state.apps.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { app in
                        Toggle(isOn:Binding(get:{ state.rules.apps.contains(app.id) },set:{ flag in
                            if flag { state.rules.apps.insert(app.id) } else { state.rules.apps.remove(app.id) }
                        })) {
                            HStack {
                                Image(nsImage:NSWorkspace.shared.icon(forFile:app.url.path)).resizable().frame(width:28,height:28)
                                Text(app.name)
                                Spacer()
                            }
                        }.toggleStyle(.switch).tint(mint).padding(.horizontal,10).frame(height:40)
                    }
                }
            }
        }.disabled(state.active)
    }
}

private struct WebsiteRules: View {
    @Binding var rules: Rules
    @ObservedObject var filter: FilterClient
    @ObservedObject var shield: BrowserShield
    let active:Bool
    @State private var site = ""
    @State private var mediaInfo = false
    @State private var invalid = false
    private var syncHost: String? {
        (Bundle.main.object(forInfoDictionaryKey:"FriendsService") as? String).flatMap(Rules.host)
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                HStack {
                    Label(filter.filtering ? "Filtering websites" : filter.status == .requiresApproval ? "Approval needed" : filter.status == .enabled ? "Website filter ready" : "Website filter off",systemImage:"globe")
                        .font(.headline).foregroundStyle(mint)
                    Spacer()
                    if filter.status == .enabled {
                        Button("Disable") { Task { await filter.disable() } }.disabled(active)
                    } else {
                        Button(filter.status == .requiresApproval ? "Open Settings" : "Enable filter") { filter.enable() }
                    }
                }
                Text("Blocks new connections that use your Mac’s DNS during focus.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                if filter.status == .requiresApproval {
                    Text("Allow Block in System Settings → General → Login Items & Extensions.").foregroundStyle(mint)
                }
                if let error = filter.error { Text(error).foregroundStyle(.orange) }
                Divider()
                HStack {
                    Label("Shield open tabs",systemImage:"rectangle.on.rectangle")
                        .font(.headline).foregroundStyle(mint)
                    Spacer()
                    if !shield.trusted {
                        accessMenu
                    } else {
                        if #available(macOS 27.3, *) { accessMenu }
                        Toggle("Shield open tabs",isOn:$shield.enabled).labelsHidden().toggleStyle(.switch)
                            .tint(mint).disabled(active || shield.testing)
                    }
                }
                Text("Covers the current page without closing tabs. On YouTube, Block tries to pause the visible player.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                if let hint = shield.accessHint {
                    Text(hint).font(.callout).foregroundStyle(mint).fixedSize(horizontal:false,vertical:true)
                } else if #available(macOS 27.3, *), !shield.trusted {
                    Text("Choose a browser, then use + → Block for Mac → Choose Apps in System Settings.")
                        .font(.caption).foregroundStyle(mint).fixedSize(horizontal:false,vertical:true)
                }
                if shield.trusted && shield.enabled && !active {
                    HStack {
                        if shield.testing {
                            Button("End preview") { shield.endTest() }
                        } else {
                            Menu("Test shield") {
                                ForEach(previewBrowsers,id:\.absoluteString) { url in
                                    Button(url.deletingPathExtension().lastPathComponent) {
                                        if let id = Bundle(url:url)?.bundleIdentifier { shield.preview(id) }
                                    }
                                }
                            }.fixedSize()
                        }
                        Text(shield.testResult ?? "Opens example.org for 25 seconds.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    }
                }
                Divider()
                if rules.browsers { Text("Pause entire browsers is also on in Mac apps.").foregroundStyle(.orange) }
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        TextField("example.com",text:$site).textFieldStyle(.roundedBorder).onSubmit { add() }
                        Button("Add") { add() }
                    }
                    if invalid { Text("Choose a valid website outside the sync service.").foregroundStyle(.orange) }
                    if !Set(Rules.suggestions).isSubset(of:rules.domains) {
                        HStack {
                            ForEach(Rules.suggestions.filter { !rules.domains.contains($0) },id:\.self) { domain in
                                Button { rules.domains.insert(domain) } label: { Label(domain,systemImage:"plus") }
                            }
                        }
                    }
                    ForEach(rules.domains.sorted(),id:\.self) { host in
                        HStack {
                            Text(host).lineLimit(1)
                            Spacer()
                            Button("Remove") { rules.domains.remove(host) }
                        }.padding(.vertical,3)
                    }
                }.disabled(active)
                Text("Needs a readable page address. Hidden controls or background tabs can leave audio playing. Private DNS or a proxy can bypass the network filter.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }.onAppear { filter.refresh(); shield.refreshTrust() }
        .task(id:filter.status) {
            guard filter.status == .requiresApproval else { return }
            // Keep the visible setup screen in sync during the Settings handoff.
            for _ in 0..<15 {
                do { try await Task.sleep(for:.seconds(2)) } catch { return }
                guard !Task.isCancelled, filter.status == .requiresApproval else { return }
                filter.refresh()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in filter.refresh(); shield.refreshTrust() }
    }
    private var accessMenu:some View {
        Menu(shield.trusted ? "Browsers" : "Allow browser access") {
            ForEach(previewBrowsers,id:\.absoluteString) { url in
                if let id = Bundle(url:url)?.bundleIdentifier {
                    let name = url.deletingPathExtension().lastPathComponent
                    let allowed = shield.allowed(id)
                    Button(allowed ? "✓ " + name : "Allow " + name) { shield.requestAccess(id) }
                        .disabled(allowed)
                }
            }
            Divider()
            Button("Open System Settings…") { shield.openSettings() }
        }.fixedSize()
    }
    private var previewBrowsers:[URL] {
        var seen = Set<String>()
        return NSWorkspace.shared.urlsForApplications(toOpen:URL(string:"https://example.org")!)
            .filter { url in
                guard let id = Bundle(url:url)?.bundleIdentifier else { return false }
                return seen.insert(id).inserted
            }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    private func add() {
        guard rules.domains.count < 100, let host = Rules.host(site),
              syncHost.map({ $0 != host && !$0.hasSuffix("." + host) }) ?? true else { invalid = true; return }
        invalid = false
        rules.domains.insert(host)
        site = ""
    }
}
