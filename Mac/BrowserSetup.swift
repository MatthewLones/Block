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
