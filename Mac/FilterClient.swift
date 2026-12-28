import AppKit
import ServiceManagement

@MainActor final class FilterClient: ObservableObject {
    private let service = SMAppService.daemon(plistName:FilterIdentity.label + ".plist")
    private var connection:NSXPCConnection?
    private var desired = [String]()
    private var revision = 0
    @Published private(set) var status:SMAppService.Status = .notRegistered
    @Published private(set) var filtering = false
    @Published private(set) var error:String?
    init() { status = service.status }

    func enable() {
        error = nil
        do {
            if service.status == .notRegistered { try service.register() }
            refresh()
            if status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            if status == .notFound { error = "Reinstall Block for Mac in Applications." }
        } catch {
            self.error = "Couldn’t register the filter. Move Block to Applications and try again. (\((error as NSError).code))"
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
