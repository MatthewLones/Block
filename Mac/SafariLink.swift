import AppKit
import SafariServices

@MainActor final class SafariLink {
    static let id = "app.blockfocus.companion.safari"
    nonisolated static var bundled:Bool {
        Bundle.main.builtInPlugInsURL.map { FileManager.default.fileExists(atPath:$0.appendingPathComponent("PauseTabs.appex").path) } ?? false
    }
    private var observers:[NSObjectProtocol] = []
    var onChange:((Bool)->Void)?
    private var available = false
    private var revision = 0
    private var selection = Set<String>()
    private var domains = Set<String>()
    func start() {
        guard Self.bundled else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification,NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName:name,object:nil,queue:.main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.bundleIdentifier == "com.apple.Safari" else { return }
                Task { @MainActor in self?.refresh() }
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName:NSApplication.didBecomeActiveNotification,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        })
        refresh()
    }
    private func refresh() {
        SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier:Self.id) { [weak self] state,_ in
            guard let self else { return }
            available = state?.isEnabled == true
            update(selection,configured:domains)
        }
    }
    func update(_ sites:Set<String>,configured:Set<String>) {
        domains = configured
        revision += 1
        let attempt = revision
        selection = sites
        guard available, let url = SafariState.url else { onChange?(false); return }
        do {
            let snapshot = SafariState(pid:getpid(),blocked:sites.sorted(),selected:domains.sorted())
            try JSONEncoder().encode(snapshot).write(to:url,options:.atomic)
        } catch { onChange?(false); return }
        // dispatchMessage can open Safari. Never start a closed browser for sync.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.Safari").isEmpty else {
            onChange?(false)
            return
        }
        SFSafariApplication.dispatchMessage(withName:"changed",toExtensionWithIdentifier:Self.id,userInfo:nil) { [weak self] error in
            Task { @MainActor in
                guard let self, self.revision == attempt else { return }
                self.onChange?(error == nil)
            }
        }
    }
}
