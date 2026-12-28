import AppKit
import ApplicationServices
import SwiftUI

private let mint = Color(red: 0.66, green: 0.92, blue: 0.82)
private let dark = Color(red: 0.105, green: 0.111, blue: 0.123)

private struct MacApp: Identifiable {
    let id: String
    let name: String
    let url: URL
}

private enum FrontPage {
    // Request only URL/document attributes. Never inspect input fields or page text.
    static func address(_ pid: pid_t) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        func attribute(_ obj: AXUIElement, _ key: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(obj, key as CFString, &value) == .success else { return nil }
            return value
        }
        guard let raw = attribute(app, "AXFocusedWindow"),
              CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        let window = raw as! AXUIElement
        func string(_ value: CFTypeRef?) -> String? {
            if let url = value as? URL { return url.absoluteString }
            return value as? String
        }
        if let doc = string(attribute(window, "AXDocument")), Rules.host(doc) != nil { return doc }
        let until = Date().addingTimeInterval(0.22)
        var queue = [window]
        var i = 0
        while i < min(queue.count, 120) && Date() < until {
            let node = queue[i]
            i += 1
            let role = attribute(node, "AXRole") as? String
            if role == "AXWebArea" {
                if let url = string(attribute(node, "AXURL")) ?? string(attribute(node, "AXDocument")) { return url }
                continue
            }
            if let role, ["AXToolbar","AXTextField","AXButton","AXMenuBar","AXTabGroup","AXList","AXTable"].contains(role) { continue }
            if let children = attribute(node, "AXChildren") as? [AXUIElement] {
                queue.append(contentsOf: children.prefix(32))
            }
        }
        return nil
    }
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
            if rules.domains.isEmpty { lastPageUnknown = false }
        }
    }
    @Published var apps: [MacApp] = []
    @Published var lastPageUnknown = false
    @Published var trusted = AXIsProcessTrusted()
    @Published var readSites = UserDefaults.standard.bool(forKey: "readSites") {
        didSet { UserDefaults.standard.set(readSites, forKey: "readSites") }
    }
    private var browsers: Set<String> = [
        "app.zen-browser.zen","org.mozilla.firefox","com.google.Chrome","com.apple.Safari",
        "com.microsoft.edgemac","com.brave.Browser","company.thebrowser.Browser","com.vivaldi.Vivaldi","com.operasoftware.Opera"
    ]
    private var token: String?
    private let location = URL.applicationSupportDirectory.appending(path: "BlockCompanion/device")
    private var checking = false
    private var lastPoll = Date.distantPast
    private var lastBlocked = Date.distantPast
    private var timer: Timer?
    var active: Bool { session?.started != nil }

    init() {
        if let saved = UserDefaults.standard.data(forKey: "rules"), let values = try? JSONDecoder().decode(Rules.self, from: saved) { rules = values }
        if let data = try? Data(contentsOf: location), let key = String(data:data, encoding:.utf8), key.count == 64 {
            token = key
            paired = true
            status = "Connecting…"
            if let cache = UserDefaults.standard.data(forKey: "lastSession") { session = try? JSONDecoder().decode(CompanionState.self, from: cache) }
        }
        indexApps()
        timer = Timer.scheduledTimer(withTimeInterval: 0.65, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
        tick()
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
            let reply = try await CompanionTransport.call("claim", token:key, body:.init(code:code))
            try Data(key.utf8).write(to:location, options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o600], ofItemAtPath:location.path)
            token = key
            paired = true
            accept(reply)
        } catch { status = error.localizedDescription }
    }
    func disconnect() async {
        guard let key = token else { return }
        clear()
        _ = try? await CompanionTransport.call("unpair", token:key)
    }
    private func clear() {
        token = nil
        paired = false
        blocked = nil
        session = nil
        status = "Ready to pair"
        UserDefaults.standard.removeObject(forKey:"lastSession")
        try? FileManager.default.removeItem(at:location)
    }
    private func accept(_ data: CompanionState) {
        session = data
        if !active { blocked = nil; lastPageUnknown = false }
        status = "Connected"
        UserDefaults.standard.set(try? JSONEncoder().encode(data), forKey:"lastSession")
    }
    func poll() async {
        guard let key = token, !checking else { return }
        checking = true
        lastPoll = Date()
        defer { checking = false }
        do {
            let data = try await CompanionTransport.call("state", token:key)
            guard key == token else { return }
            accept(data)
        } catch let error as CompanionTransport.Issue where error.status == 401 {
            if key == token { clear() }
        } catch {
            if key == token { status = "Offline · retrying" }
        }
    }
    private func tick() {
        guard paired else { return }
        if Date().timeIntervalSince(lastPoll) >= 12 { Task { await poll() } }
        guard active, let current = NSWorkspace.shared.frontmostApplication,
              let id = current.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return }
        let browser = browsers.contains(id)
        var pause = rules.apps.contains(id) || (rules.browsers && browser)
        if browser && !pause && !rules.domains.isEmpty && readSites {
            trusted = AXIsProcessTrusted()
            let address = FrontPage.address(current.processIdentifier)
            lastPageUnknown = address.flatMap(Rules.host) == nil
            pause = rules.matches(address)
        }
        guard pause, Date().timeIntervalSince(lastBlocked) > 1.2 else { return }
        lastBlocked = Date()
        blocked = current.localizedName ?? "App"
        // Preserve unsaved documents. No force quits, settings changes or browser history.
        _ = current.hide()
        NSApp.activate(ignoringOtherApps:true)
        NSApp.windows.first(where: { $0.identifier?.rawValue.contains("main") == true })?.makeKeyAndOrderFront(nil)
    }
}

@main struct BlockMac: App {
    @StateObject private var state = Companion()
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
    @State private var site = ""
    @State private var sites = false
    @State private var invalid = false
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
                        Text(state.status).font(.callout).foregroundStyle(.secondary).lineLimit(2)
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
                if sites { websites } else { apps }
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
            Toggle("Pause all detected browsers",isOn:$state.rules.browsers).toggleStyle(.switch).tint(mint)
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
    private var websites: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Uses Accessibility to check the front browser’s address locally. Some browsers hide the address. No browsing data is uploaded.")
                .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Toggle("Check website addresses",isOn:$state.readSites).toggleStyle(.switch).tint(mint)
                .onChange(of:state.readSites) { _, enabled in if enabled { state.trusted = AXIsProcessTrusted() } }
            if state.readSites && !state.trusted {
                Button("Allow Accessibility in System Settings") {
                    if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
                }
            }
            if state.lastPageUnknown { Text("Browser address unavailable").foregroundStyle(.orange) }
            Toggle("Pause browser if address is unavailable",isOn:$state.rules.strict)
            HStack {
                TextField("example.com",text:$site).textFieldStyle(.roundedBorder).onSubmit { add() }
                Button("Add") { add() }
            }
            if invalid { Text("Enter a domain like example.com.").foregroundStyle(.orange) }
            ScrollView {
                ForEach(state.rules.domains.sorted(),id:\.self) { host in
                    HStack {
                        Text(host)
                        Spacer()
                        Button("Remove") { state.rules.domains.remove(host) }
                    }.padding(.vertical,4)
                }
            }
        }.disabled(state.active)
    }
    private func add() {
        guard let host = Rules.host(site) else { invalid = true; return }
        invalid = false
        state.rules.domains.insert(host)
        site = ""
    }
}
