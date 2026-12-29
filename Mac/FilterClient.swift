import AppKit
import ServiceManagement

@MainActor final class FilterClient: ObservableObject {
    private static let plistName = FilterIdentity.label + ".plist"
    private var service: SMAppService { .daemon(plistName: Self.plistName) }
    static func hasHelper(in bundle: URL) -> Bool {
        let contents = bundle.appendingPathComponent("Contents")
        let plist = contents.appendingPathComponent("Library/LaunchDaemons/" + plistName)
        let executable = contents.appendingPathComponent("MacOS/BlockSiteFilter")
        return FileManager.default.isReadableFile(atPath: plist.path)
            && FileManager.default.isExecutableFile(atPath: executable.path)
    }
    private var connection:NSXPCConnection?
    private var desired = [String]()
    private var revision = 0
    @Published private(set) var status:SMAppService.Status = .notRegistered
    @Published private(set) var filtering = false
    @Published private(set) var error:String?
    init() { status = service.status }

    // A bundled daemon can have no background-items record on first use.
    // Only an explicit Enable action should attempt registration.
    static func needsRegistration(_ status: SMAppService.Status) -> Bool {
        status == .notRegistered || status == .notFound
    }

    func enable() {
        error = nil
        refresh()
        if Self.needsRegistration(status) {
            guard Self.hasHelper(in: Bundle.main.bundleURL) else {
                error = "The website helper is missing from this copy of Block. Install the complete Mac app."
                return
            }
            guard FilterIdentity.requirement(FilterIdentity.label) != nil else {
                error = "The website filter needs a signed build."
                return
            }
            do {
                try service.register()
                refresh()
            } catch {
                refresh()
                if Self.needsRegistration(status) {
                    let reason = error as NSError
                    self.error = "Couldn’t register the filter. \(reason.localizedDescription) (\(reason.domain) \(reason.code))"
                    return
                }
            }
        }
        if status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        } else if status != .enabled {
            error = "macOS hasn’t confirmed registration. Try Enable filter again."
        }
    }
    func disable() async {
        close()
        do { try await service.unregister(); error = nil }
        catch { self.error = "Couldn’t remove the filter. Check Login Items in System Settings." }
        status = service.status
    }
    func refresh() {
        let current = service.status
        if status != current {
            status = current
            error = nil
            if current != .enabled { close() }
        }
        if current == .enabled && !desired.isEmpty && connection == nil { apply() }
    }
    func update(_ domains:Set<String>) {
        let ordered = domains.sorted()
        if desired != ordered { close(); desired = ordered }
        if !ordered.isEmpty && connection == nil { refresh() }
    }
    private func close() {
        revision += 1
        connection?.invalidate()
        connection = nil
        if filtering { filtering = false }
    }
    private func fail(_ id:Int) {
        guard id == revision else { return }
        close()
        error = "Website filter unavailable. Check approval in Login Items."
    }
    private func apply() {
        guard let requirement = FilterIdentity.requirement(FilterIdentity.label) else {
            error = "The website filter needs a signed build."
            return
        }
        revision += 1
        let id = revision
        let client = NSXPCConnection(machServiceName:FilterIdentity.label,options:.privileged)
        client.setCodeSigningRequirement(requirement)
        client.remoteObjectInterface = NSXPCInterface(with:FilterAPI.self)
        client.invalidationHandler = { [weak self] in Task { @MainActor in self?.fail(id) } }
        client.interruptionHandler = { [weak self] in Task { @MainActor in self?.fail(id) } }
        connection = client
        client.resume()
        guard let proxy = client.remoteObjectProxyWithErrorHandler({ [weak self] _ in
            Task { @MainActor in self?.fail(id) }
        }) as? FilterAPI else { fail(id); return }
        proxy.apply(desired) { [weak self] ok in
            Task { @MainActor in
                guard let self, id == self.revision else { return }
                guard ok else { self.fail(id); return }
                self.filtering = true
                self.error = nil
            }
        }
        Task { [weak self] in
            try? await Task.sleep(for:.seconds(6))
            if let self, self.revision == id && !self.filtering { self.fail(id) }
        }
    }
}
