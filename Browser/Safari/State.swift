import Foundation

// Only the selected public site names and the companion PID enter this file.
// No pairing data, tab metadata, session title or timestamps are shared.
struct SafariState: Codable {
    let pid:Int32
    let blocked:[String]
    let selected:[String]?
    static var url:URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey:"TabGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:group)?
            .appendingPathComponent("tabs-v1.json")
    }
}
