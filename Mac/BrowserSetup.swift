import AppKit
import SwiftUI
import ServiceManagement

struct BrowserOption: Identifiable {
    let id:String
    let name:String
    let url:URL
    let folder:String?
    var gecko:Bool { folder == "Mozilla" }
    var edge:Bool { id == "com.microsoft.edgemac" }
    static let engines = [
        "app.zen-browser.zen":"Mozilla", "org.mozilla.firefox":"Mozilla",
        "com.google.Chrome":"Google/Chrome","org.chromium.Chromium":"Chromium",
        "com.microsoft.edgemac":"Microsoft Edge","com.brave.Browser":"BraveSoftware/Brave-Browser"
    ]
    static func installed() -> [Self] {
        let workspace = NSWorkspace.shared
        let target = URL(string:"https://example.org")!
        let urls = workspace.urlsForApplications(toOpen:target)
        var seen = Set<String>()
        return urls.compactMap { url -> Self? in
            guard let id = Bundle(url:url)?.bundleIdentifier, seen.insert(id).inserted else { return nil }
            return Self(id:id,name:url.deletingPathExtension().lastPathComponent,url:url,folder:engines[id])
        }.sorted {
            if ($0.folder == nil) != ($1.folder == nil) { return $0.folder != nil }
            if ($0.id == "app.zen-browser.zen") != ($1.id == "app.zen-browser.zen") { return $0.id == "app.zen-browser.zen" }
            return $0.name < $1.name
        }
    }
    static let host = "app.blockfocus.tabs"
    static let chromeID = "gkpadhlnlnjddhjmjnnnneockejdfedh"
    static let helper = Bundle.main.bundleURL.appending(path:"Contents/MacOS/BlockTabs")
    var manifest:URL? {
        guard let folder else { return nil }
        return URL.applicationSupportDirectory.appending(path:folder+"/NativeMessagingHosts/"+Self.host+".json")
    }
    var store:URL? {
        let key = gecko ? "FirefoxListing" : (edge ? "EdgeListing" : "ChromeListing")
        guard let input = Bundle.main.object(forInfoDictionaryKey:key) as? String,
              let url = URL(string:input), url.scheme == "https",
              url.host == (gecko ? "addons.mozilla.org" : (edge ? "microsoftedge.microsoft.com" : "chromewebstore.google.com")),
              url.path.count > 2 else { return nil }
        return url
    }
    var payload:[String:Any] {
        var info:[String:Any] = ["name":Self.host,"description":"Block local tab connection","type":"stdio","path":Self.helper.path]
        if gecko { info["allowed_extensions"] = ["tabs@blockfocus.app"] }
        else {
            let key = edge ? "EdgeExtensionID" : "ChromeExtensionID"
            let origin = Bundle.main.object(forInfoDictionaryKey:key) as? String ?? Self.chromeID
            info["allowed_origins"] = ["chrome-extension://"+origin+"/"]
        }
        return info
    }
    var registered:Bool {
        guard let manifest, let data = try? Data(contentsOf:manifest),
              let current = try? JSONSerialization.jsonObject(with:data) as? NSDictionary else { return false }
        return current.isEqual(to:payload)
    }
    func register() throws {
        let fm = FileManager.default
        guard let manifest, fm.isExecutableFile(atPath:Self.helper.path) else { throw CocoaError(.fileNoSuchFile) }
        if registered { return }
        if fm.fileExists(atPath:manifest.path) {
            guard let old = try? JSONSerialization.jsonObject(with: Data(contentsOf:manifest)) as? [String:Any],
                  old["name"] as? String == Self.host, let path = old["path"] as? String,
                  path.hasSuffix("/BlockTabs") else { throw CocoaError(.fileWriteFileExists) }
        }
        try fm.createDirectory(at:manifest.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try JSONSerialization.data(withJSONObject:payload,options:.sortedKeys).write(to:manifest,options:.atomic)
    }
    var package:URL { Bundle.main.bundleURL.appending(path:gecko ? "Contents/Resources/Extensions/Zen/manifest.json" : "Contents/Resources/Extensions/Chromium") }
}

@MainActor final class BrowserSetup:ObservableObject {
    @Published var options = BrowserOption.installed()
    @Published var login = SMAppService.mainApp.status
    @Published var error:String?
    @Published var guide:BrowserOption?
    func refresh() {
        login = SMAppService.mainApp.status
        options = BrowserOption.installed()
    }
    func loginItem(_ enable:Bool) {
        error = nil
        do {
            if enable { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { self.error = error.localizedDescription }
        login = SMAppService.mainApp.status
    }
    func connect(_ item:BrowserOption) {
        error = nil
        do {
            try item.register()
            refresh()
            guard let url = item.store else { guide = item; return }
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.open([url],withApplicationAt:item.url,configuration:cfg) { [weak self] _,err in
                if let err { Task { @MainActor in self?.error = err.localizedDescription } }
            }
        } catch { self.error = "Couldn’t connect " + item.name + ". " + error.localizedDescription }
    }
}

struct BrowserSetupView: View {
    @ObservedObject var relay:TabRelay
    @ObservedObject var setup:BrowserSetup
    let active:Bool
    let rules:Rules
    private let accent = Color(red:0.66,green:0.92,blue:0.82)
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:13) {
                HStack {
                    VStack(alignment:.leading,spacing:3) {
                        Text("Open at login").font(.headline)
                        Text("Stay connected from the menu bar.").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if setup.login == .requiresApproval {
                        Button("Approve in Settings") { SMAppService.openSystemSettingsLoginItems() }
                    } else {
                        Toggle("Open at login",isOn:Binding(get:{setup.login == .enabled}, set:{setup.loginItem($0)}))
                            .toggleStyle(.switch).tint(accent).labelsHidden()
                    }
                }.padding(14).background(.white.opacity(0.045),in:RoundedRectangle(cornerRadius:16))
                HStack {
                    Text("Connect browsers").font(.title3.weight(.semibold))
                    Spacer()
                    Button { setup.refresh() } label:{ Image(systemName:"arrow.clockwise") }.buttonStyle(.plain).help("Find browsers")
                }
                Text("Add Block to each browser you use. It can pause YouTube, Instagram and X tabs without closing them.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                if let message = relay.problem ?? setup.error {
                    Text(message).font(.callout).foregroundStyle(.orange)
                }
                if rules.browsers { Text("Turn off Pause entire browsers to keep other tabs available.").foregroundStyle(.orange) }
                if !relay.browsers.isEmpty && !active {
                    HStack(spacing:12) {
                        Button(relay.preview ? "End test" : "Test YouTube for 30 seconds") { relay.togglePreview() }
                        Text("Connected browsers only").font(.caption).foregroundStyle(.secondary)
                    }
                    if relay.supportedSelection(rules.effectiveDomains).isEmpty {
                        Text("Choose sites in Websites to pause them when you scan.").font(.callout).foregroundStyle(accent)
                    }
                }
                VStack(spacing:0) {
                    ForEach(setup.options) { browser in
                        row(browser)
                    }
                }.padding(.horizontal,13).background(.white.opacity(0.045),in:RoundedRectangle(cornerRadius:16))
                if relay.browsers.contains("other") { Text("An additional browser is connected.").foregroundStyle(accent) }
                Text("Page addresses stay in your browser. Remove the extension in its add-ons settings to disconnect it.").font(.caption).foregroundStyle(.secondary)
            }.padding(.bottom,10)
        }.onAppear { setup.refresh() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in setup.refresh() }
        .sheet(item:$setup.guide) { item in guide(item) }
    }
    private func row(_ browser:BrowserOption) -> some View {
        let live = relay.browsers.contains(browser.id)
        return HStack(spacing:12) {
            Image(nsImage:NSWorkspace.shared.icon(forFile:browser.url.path)).resizable().frame(width:33,height:33)
            VStack(alignment:.leading,spacing:3) {
                Text(browser.name).font(.headline)
                if rules.apps.contains(browser.id) { Text("Whole app selected").foregroundStyle(.orange).font(.caption) }
                else if live { Label("Connected",systemImage:"checkmark.circle.fill").font(.caption).foregroundStyle(accent) }
                else if browser.folder == nil { Text("Network filter only").font(.caption).foregroundStyle(.secondary) }
                else if browser.registered { Text("Waiting for extension").font(.caption).foregroundStyle(.secondary) }
                else { Text(browser.store == nil ? "Test extension" : "Extension available").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            if browser.folder != nil && !live {
                Button(browser.registered ? "Set up" : "Connect") { setup.connect(browser) }
                    .buttonStyle(.plain).padding(.horizontal,14).padding(.vertical,7)
                    .background(.white.opacity(0.10),in:Capsule()).disabled(active)
            }
        }.frame(minHeight:59)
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
