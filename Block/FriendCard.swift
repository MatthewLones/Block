import Foundation

// Deliberately a snapshot. Opening a link never changes saved friends without approval.
struct FriendCard: Codable, Identifiable, Equatable {
    let id: UUID
    let name: String
    let days: Int
    let date: Date

    var link: URL? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        let code = data.base64EncodedString().replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "=", with: "")
        return URL(string: "blockfocus://streak/" + code)
    }

    static func read(_ url: URL, now: Date = Date()) -> FriendCard? {
        guard url.scheme == "blockfocus", url.host == "streak", url.absoluteString.utf8.count < 2048 else { return nil }
        var code = url.lastPathComponent.replacingOccurrences(of: "_", with: "/")
            .replacingOccurrences(of: "-", with: "+")
        while code.count % 4 != 0 { code.append("=") }
        guard let data = Data(base64Encoded: code),
              let card = try? JSONDecoder().decode(Self.self, from: data),
              (0...100000).contains(card.days), card.date >= Date(timeIntervalSince1970: 0),
              card.date.timeIntervalSince(now) <= 86400,
              (1...24).contains(card.name.count), card.name.utf8.count <= 256,
              card.name.trimmingCharacters(in: .whitespacesAndNewlines) == card.name,
              card.name.rangeOfCharacter(from: .newlines) == nil,
              card.name.unicodeScalars.allSatisfy({ !$0.properties.isBidiControl && $0.properties.generalCategory != .control })
        else { return nil }
        return card
    }
}
