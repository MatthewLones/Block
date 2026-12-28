import Foundation
import SystemConfiguration

// One ephemeral DNS configuration per client. Closing the connection or exiting
// the helper removes the temporary key. The default resolver is never changed.
private final class Session: NSObject, FilterAPI {
    private let queue = DispatchQueue(label:"Block website rules")
    private var dns: LocalDNS?
    private var store: SCDynamicStore?
    private var domains = [String]()
    private var closed = false
    private let key = "State:/Network/Service/" + UUID().uuidString + "/DNS"
    private let uid: uid_t

    init(uid:uid_t) { self.uid = uid }

    private func clear() {
        if let store { SCDynamicStoreRemoveValue(store,key as CFString) }
        store = nil
        dns = nil
        domains = []
    }

    func stop() { queue.async { self.closed = true; self.clear() } }

    func apply(_ values:[String],reply:@escaping (Bool) -> Void) {
        queue.async { [self] in
            guard !closed else { reply(false); return }
            if values.isEmpty { clear(); reply(true); return }
            var console:uid_t = 0
            guard values.count <= 128, values.allSatisfy(Rules.valid),
                  SCDynamicStoreCopyConsoleUser(nil,&console,nil) != nil,
                  console == uid, console != 0 else { clear(); reply(false); return }
            if domains == values, let store, SCDynamicStoreCopyValue(store,key as CFString) != nil {
                reply(true); return
            }
            clear()
            guard let local = LocalDNS(),
                  let config = SCDynamicStoreCreate(nil,"Block sites" as CFString,nil,nil) else { reply(false); return }
            let settings:[String:Any] = [
                kSCPropNetDNSServerAddresses as String: ["127.0.0.1"],
                kSCPropNetDNSServerPort as String: Int(local.port),
                kSCPropNetDNSSupplementalMatchDomains as String: values,
                "SupplementalMatchDomainsNoSearch": 1
            ]
            guard SCDynamicStoreAddTemporaryValue(config,key as CFString,settings as CFDictionary) else {
                reply(false); return
            }
            dns = local
            store = config
            domains = values
            reply(true)
        }
    }
}

private final class Listener: NSObject, NSXPCListenerDelegate {
    func listener(_ listener:NSXPCListener, shouldAcceptNewConnection connection:NSXPCConnection) -> Bool {
        guard let requirement = FilterIdentity.requirement(FilterIdentity.app) else { return false }
        connection.setCodeSigningRequirement(requirement)
        let session = Session(uid: connection.effectiveUserIdentifier)
        connection.exportedInterface = NSXPCInterface(with:FilterAPI.self)
        connection.exportedObject = session
        connection.invalidationHandler = { session.stop() }
        connection.interruptionHandler = { session.stop() }
        connection.resume()
        return true
    }
}

@main struct SiteFilter {
    static func main() {
        guard geteuid() == 0 else { exit(1) }
        let delegate = Listener()
        let service = NSXPCListener(machServiceName:FilterIdentity.label)
        service.delegate = delegate
        service.resume()
        withExtendedLifetime((service,delegate)) { dispatchMain() }
    }
}
