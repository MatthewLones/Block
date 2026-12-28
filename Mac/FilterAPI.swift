import Foundation
import Security

@objc protocol FilterAPI {
    func apply(_ domains:[String], reply:@escaping (Bool) -> Void)
}
enum FilterIdentity {
    static let label = "app.blockfocus.companion.SiteFilter"
    static let app = "app.blockfocus.companion"
    // Both sides authenticate their peer against their own signing team. Ad hoc builds fail closed.
    static func requirement(_ identifier:String) -> String? {
        var code: SecCode?
        var signed: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code,[],&signed) == errSecSuccess, let signed,
              SecCodeCopySigningInformation(signed,SecCSFlags(rawValue:kSecCSSigningInformation),&info) == errSecSuccess,
              let dictionary = info as? [String:Any],
              let team = dictionary[kSecCodeInfoTeamIdentifier as String] as? String,
              team.range(of:"^[A-Z0-9]{10}$",options:.regularExpression) != nil else { return nil }
        return "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\""
    }
}
