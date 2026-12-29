import Foundation
import SystemConfiguration
import Darwin

// Native messaging host. No network sockets, browser URLs, tokens or stored state.
// Observe only the shape of Block's per-session loopback DNS entries.
enum TabBridge {
    static let allowed: Set<String> = ["instagram.com","x.com","twitter.com","youtube.com","youtube-nocookie.com","youtu.be"]
    static let patterns = ["^State:/Network/Service/[^/]+/DNS$"] as CFArray
    static var last: [String]?

    static func domains(_ row: [String:Any]) -> Set<String> {
        guard row["ServerAddresses"] as? [String] == ["127.0.0.1"],
              let port = row["ServerPort"] as? Int, (1024...65535).contains(port),
              row["SupplementalMatchDomainsNoSearch"] as? Int == 1,
              let hosts = row["SupplementalMatchDomains"] as? [String] else { return [] }
        return allowed.intersection(hosts)
    }

    static func publish(_ store: SCDynamicStore) {
        let rows = SCDynamicStoreCopyMultiple(store,nil,patterns) as? [String:[String:Any]] ?? [:]
        let sites = Set(rows.values.flatMap { domains($0) }).sorted()
        guard last != sites else { return }
        last = sites
        guard let data = try? JSONEncoder().encode(["blocked":sites]) else { exit(1) }
        var size = UInt32(data.count).littleEndian
        var frame = withUnsafeBytes(of:&size) { Data($0) }
        frame.append(data)
        do { try FileHandle.standardOutput.write(contentsOf:frame) } catch { exit(0) }
    }

    static func run() {
        guard let store = SCDynamicStoreCreate(nil,"Block tabs" as CFString,{ store,_,_ in
            TabBridge.publish(store)
        },nil), SCDynamicStoreSetNotificationKeys(store,nil,patterns),
        SCDynamicStoreSetDispatchQueue(store,.main) else { exit(1) }
        // The extension sends nothing. Stop when its port closes.
        let input = DispatchSource.makeReadSource(fileDescriptor:STDIN_FILENO,queue:.main)
        input.setEventHandler { exit(0) }
        input.resume()
        publish(store)
        withExtendedLifetime((store,input)) { dispatchMain() }
    }
}
TabBridge.run()
