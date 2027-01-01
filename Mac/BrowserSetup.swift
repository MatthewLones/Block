import AppKit
import SwiftUI
import SafariServices
import ServiceManagement

struct BrowserOption: Identifiable {
    let id:String
    let name:String
    let url:URL
    let folder:String?
    var gecko:Bool { folder == "Mozilla" }
    var edge:Bool { id == "com.microsoft.edgemac" || id.hasPrefix("com.microsoft.edgemac.") }
    var safari:Bool { id == "com.apple.Safari" && SafariLink.bundled }
    var supported:Bool { folder != nil || safari }
    var pilot:Bool { !["app.zen-browser.zen","org.mozilla.firefox","com.google.Chrome","org.chromium.Chromium","com.microsoft.edgemac","com.brave.Browser"].contains(id) }
    static let engines = [
        "app.zen-browser.zen":"Mozilla", "org.mozilla.firefox":"Mozilla",
        "com.google.Chrome":"Google/Chrome","org.chromium.Chromium":"Chromium",
        "com.microsoft.edgemac":"Microsoft Edge","com.brave.Browser":"BraveSoftware/Brave-Browser",
        "org.mozilla.firefoxdeveloperedition":"Mozilla","org.mozilla.nightly":"Mozilla",
        "net.librewolf.librewolf":"Mozilla","org.mozilla.floorp":"Mozilla",
        "com.vivaldi.Vivaldi":"Vivaldi","company.thebrowser.Browser":"Google/Chrome",
        "company.thebrowser.dia":"Dia/User Data","com.operasoftware.Opera":"Google/Chrome",
        "com.google.Chrome.beta":"Google/Chrome Beta","com.google.Chrome.dev":"Google/Chrome Dev",
        "com.google.Chrome.canary":"Google/Chrome Canary",
        "com.microsoft.edgemac.Beta":"Microsoft Edge Beta","com.microsoft.edgemac.Dev":"Microsoft Edge Dev",
        "com.microsoft.edgemac.Canary":"Microsoft Edge Canary"
    ]
    static func installed() -> [Self] {
        let workspace = NSWorkspace.shared
        let target = URL(string:"https://example.org")!
        let preferred = workspace.urlForApplication(toOpen:target)
        let urls = [preferred].compactMap { $0 } + workspace.urlsForApplications(toOpen:target) +
            (Array(engines.keys) + ["com.apple.Safari"]).compactMap { workspace.urlForApplication(withBundleIdentifier:$0) }
        var seen = Set<String>()
        return urls.compactMap { url -> Self? in
            guard let id = Bundle(url:url)?.bundleIdentifier, seen.insert(id).inserted else { return nil }
            return Self(id:id,name:url.deletingPathExtension().lastPathComponent,url:url,folder:engines[id])
        }.sorted {
            if $0.supported != $1.supported { return $0.supported }
            if ($0.url == preferred) != ($1.url == preferred) { return $0.url == preferred }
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
        var info:[String:Any] = ["name":Self.host,"description":"Puck local tab connection","type":"stdio","path":Self.helper.path]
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
            if item.safari {
                SFSafariApplication.showPreferencesForExtension(withIdentifier:SafariLink.id) { [weak self] failure in
                    guard failure != nil else { return }
                    Task { @MainActor in self?.error = "Open Safari → Settings → Extensions and enable Puck — Pause tabs." }
                }
                return
            }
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
