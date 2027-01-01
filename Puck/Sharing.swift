import SwiftUI
import MessageUI

struct FriendInvitation: View {
    let handle: String
    private var link: URL? {
        guard let base = Bundle.main.object(forInfoDictionaryKey: "FriendsService") as? String,
              base.hasPrefix("https://"), let username = FriendID.handle(handle) else { return nil }
        return URL(string: base + "/invite#" + username)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("INVITE FRIENDS").font(.caption.weight(.semibold)).tracking(1.5).foregroundStyle(.secondary)
            ShareActions(text: "Focus with me on Puck! Add me as @" + handle + (link.map { "\n" + $0.absoluteString } ?? ""), link: link)
        }.plate()
    }
}

struct ShareActions: View {
    let text: String
    var image: UIImage?
    var link: URL?
    @State private var copied = false
    @State private var sharing = false
    @State private var draft: MFMessageComposeViewController?
    @State private var failed = false
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: compose) { tile("Messages", "message.fill", messages: true) }
            Button { sharing = true } label: { tile("Share", "square.and.arrow.up") }
                .accessibilityLabel(image == nil ? "Share invitation" : "Share badge")
            if link != nil || image != nil {
                Button {
                    if let link { UIPasteboard.general.url = link }
                    else if let image { UIPasteboard.general.image = image }
                    copied = true
                } label: {
                    tile(copied ? "Copied" : (link == nil ? "Copy image" : "Copy link"),
                         copied ? "checkmark" : (link == nil ? "doc.on.doc" : "link"))
                }.task(id: copied) {
                    guard copied else { return }
                    do { try await Task.sleep(for: .seconds(2)); copied = false } catch {}
                }
            }
        }.buttonStyle(PuckPress())
            .sheet(isPresented: $sharing) {
                SystemShare(text: text, image: image)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.hidden)
            }
            .sheet(isPresented: Binding(get: { draft != nil }, set: { if !$0 { draft = nil } })) {
                if let draft {
                    MessageDraft(controller: draft) { result in
                        self.draft = nil
                        if result == .failed { failed = true }
                    }.ignoresSafeArea()
                }
            }
            .alert("Message couldn’t be sent", isPresented: $failed) { Button("OK") {} }
    }

    private func tile(_ title: String, _ symbol: String, messages: Bool = false) -> some View {
        VStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: messages ? 26 : 22, weight: .semibold))
                .foregroundStyle(.white).frame(width: 52, height: 52)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
                    if messages {
                        shape.fill(LinearGradient(colors: [Color(red: 0.40, green: 0.92, blue: 0.48),
                                                          Color(red: 0.10, green: 0.71, blue: 0.23)],
                                                  startPoint: .top, endPoint: .bottom))
                    } else {
                        shape.fill(.white.opacity(0.05)).overlay(shape.strokeBorder(.white.opacity(0.10)))
                    }
                }
            Text(title).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
        }.foregroundStyle(.white).frame(maxWidth: .infinity).contentShape(Rectangle())
    }

    private func compose() {
        guard MFMessageComposeViewController.canSendText() else { sharing = true; return }
        let composer = MFMessageComposeViewController()
        composer.body = text
        if let image, MFMessageComposeViewController.canSendAttachments(),
           MFMessageComposeViewController.isSupportedAttachmentUTI("public.jpeg"),
           let jpeg = image.jpegData(compressionQuality: 0.88) {
            _ = composer.addAttachmentData(jpeg, typeIdentifier: "public.jpeg", filename: "Puck.jpg")
        }
        draft = composer
    }
}

private struct SystemShare: UIViewControllerRepresentable {
    let text: String
    let image: UIImage?
    func makeUIViewController(context: Context) -> UIActivityViewController {
        var items: [Any] = [text]
        if let image { items.insert(image, at: 0) }
        return UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
