import SafariServices
import AppKit

final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context:NSExtensionContext) {
        let response = NSExtensionItem()
        var result:[String:Any] = ["online":false,"blocked":[String]()]
        if let input = context.inputItems.first as? NSExtensionItem,
           let query = input.userInfo?[SFExtensionMessageKey] as? [String:String],
           query["type"] == "snapshot", let url = SafariState.url,
           let data = try? Data(contentsOf:url),
           let state = try? JSONDecoder().decode(SafariState.self,from:data),
           let host = NSRunningApplication(processIdentifier:state.pid),
           !host.isTerminated, host.bundleIdentifier == "app.blockfocus.companion" {
            result = ["online":true,"blocked":state.blocked,"selected":state.selected ?? []]
        }
        response.userInfo = [SFExtensionMessageKey:result]
        context.completeRequest(returningItems:[response],completionHandler:nil)
    }
}
