import SwiftUI
import AVFoundation
import ContactsUI
import MessageUI

private struct PickNumber: UIViewControllerRepresentable {
    let picked: (RecoveryContact?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(picked) }
    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        picker.predicateForEnablingContact = NSPredicate(format:"phoneNumbers.@count > 0")
        picker.predicateForSelectionOfContact = NSPredicate(value:false)
        picker.predicateForSelectionOfProperty = NSPredicate(format:"key == %@", CNContactPhoneNumbersKey)
        return picker
    }
    func updateUIViewController(_ vc: CNContactPickerViewController, context: Context) {}
    final class Coordinator: NSObject, CNContactPickerDelegate {
        let picked: (RecoveryContact?) -> Void
        init(_ picked: @escaping (RecoveryContact?) -> Void) { self.picked = picked }
        func contactPickerDidCancel(_ picker: CNContactPickerViewController) { picked(nil) }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect property: CNContactProperty) {
            guard let phone = property.value as? CNPhoneNumber else { picked(nil); return }
            let name = CNContactFormatter.string(from:property.contact, style:.fullName) ?? ""
            picked(RecoveryContact(name:name,number:phone.stringValue))
        }
    }
}

private struct RecipientRow: View {
    let contact: RecoveryContact
    var body: some View {
        HStack {
            Image(systemName:"person.crop.circle.fill").font(.title).foregroundStyle(Style.mint)
            VStack(alignment:.leading,spacing:4) {
                Text(contact.name).font(.headline).lineLimit(1)
                Text(contact.phone).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer()
        }.privacySensitive()
    }
}

struct AccountabilityPanel: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var selected = [RecoveryContact]()
    @State private var picking = false
    @State private var error: String?

    var body: some View {
        VStack(spacing:18) {
            PanelHeader(title:"Accountability") { dismiss() }
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    Text("Choose up to 10 people who agree to receive a selfie if you need an emergency unlock. They don’t need Block.")
                        .foregroundStyle(.secondary)
                    ForEach(selected) { contact in
                        HStack {
                            RecipientRow(contact:contact)
                            Button { selected.removeAll { $0.id == contact.id } } label: {
                                Image(systemName:"minus.circle.fill").foregroundStyle(.secondary).frame(width:44,height:44)
                            }.accessibilityLabel("Remove " + contact.name)
                        }.plate()
                    }
                    if selected.count < 10 {
                        Action("Add contact","person.badge.plus",light:false) { picking = true }
                    }
                    if let error { Text(error).foregroundStyle(Style.mint) }
                    Text(selected.count > 1 ? "One group message. Everyone may see the other numbers and replies. Only add people who agree to this." : "Saved only on this iPhone. You review the photo and tap Send in Messages.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Action(selected.isEmpty ? "Keep recovery private" : "Save contacts (\(selected.count))","checkmark") {
                if model.setAccountability(selected) { dismiss() }
                else { error = "Couldn’t save contacts. Try again between sessions." }
            }
        }.padding(.horizontal,20).padding(.bottom,18)
            .task { selected = model.data.recoveryContacts ?? [] }
            .sheet(isPresented:$picking) {
                PickNumber { contact in
                    picking = false
                    guard let contact else { error = "Choose a phone number without an extension."; return }
                    guard !selected.contains(where:{ $0.id == contact.id }) else {
                        error = "That number is already selected."
                        return
                    }
                    error = nil
                    if selected.count < 10 { selected.append(contact) }
                }
            }
    }
}

private struct MessageDraft: UIViewControllerRepresentable {
    let controller: MFMessageComposeViewController
    let finished: (MessageComposeResult) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(finished) }
    func makeUIViewController(context:Context) -> MFMessageComposeViewController {
        controller.messageComposeDelegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller:MFMessageComposeViewController, context:Context) {}
    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let finished: (MessageComposeResult) -> Void
        init(_ finished:@escaping (MessageComposeResult)->Void) { self.finished = finished }
        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            finished(result)
        }
    }
}

struct RecoveryPanel: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var camera = false
    @State private var photo: Data?
    @State private var fallback = false
    @State private var problem: String?
    @State private var draft: MFMessageComposeViewController?
    @State private var composing = false
    @State private var sent = false
    @State private var sessionStart: Date?
    private var contacts: [RecoveryContact] { model.data.recoveryContacts ?? [] }

    var body: some View {
        VStack(spacing:18) {
            PanelHeader(title:"Lost your Block?") { dismiss() }
            ScrollView {
                VStack(spacing:18) {
                    if let photo, let image = UIImage(data:photo) {
                        Image(uiImage:image).resizable().scaledToFit().frame(maxHeight:230)
                            .clipShape(RoundedRectangle(cornerRadius:22)).privacySensitive()
                        Button("Retake") { self.photo = nil; camera = true }.foregroundStyle(Style.mint)
                    }
                    Text("Take a fresh selfie, then tap Send in Messages to end this session.")
                    ForEach(contacts) { contact in RecipientRow(contact:contact) }
                    if contacts.count > 1 {
                        Text("Group message · Recipients may see each other’s numbers and replies.").font(.footnote).foregroundStyle(.secondary)
                    }
                    if let problem { Text(problem).foregroundStyle(Style.mint) }
                }
            }
            if let photo {
                Action("Review in Messages","message.fill") { compose(photo) }
                    .disabled(composing || contacts.isEmpty || !model.active)
            } else {
                Action("Take a photo","camera.fill") {
                    Task {
                        guard messagesReady() else { return }
                        if UIImagePickerController.isCameraDeviceAvailable(.front),
                           await AVCaptureDevice.requestAccess(for:.video) { problem = nil; camera = true }
                        else { problem = "Camera unavailable. You can unlock privately." }
                    }
                }
            }
            Button("I need a private unlock") { fallback = true }
                .foregroundStyle(.secondary).frame(minHeight:44)
        }.padding(.horizontal,20).padding(.bottom,12)
            .fullScreenCover(isPresented:$camera) {
                FreshPhoto { result in
                    camera = false
                    photo = result
                }.ignoresSafeArea()
            }
            .fullScreenCover(isPresented:$composing,onDismiss: {
                draft = nil
                if sent {
                    sent = false
                    photo = nil
                    if model.active, sessionStart == model.data.started { model.end(emergency:true) }
                    dismiss()
                }
            }) {
                if let draft {
                    MessageDraft(controller:draft) { result in
                        sent = result == .sent
                        if result == .failed { problem = "Messages couldn’t send. Try again or unlock privately." }
                        composing = false
                    }.ignoresSafeArea().interactiveDismissDisabled()
                }
            }
            .alert("Unlock without sending?",isPresented:$fallback) {
                Button("Cancel",role:.cancel) {}
                Button("Unblock now",role:.destructive) { photo = nil; model.end(emergency:true); dismiss() }
            } message: { Text("Use this if sharing is unsafe or unavailable. No new message will be sent.") }
    }

    private func messagesReady() -> Bool {
        guard MFMessageComposeViewController.canSendText(),
              MFMessageComposeViewController.canSendAttachments(),
              MFMessageComposeViewController.isSupportedAttachmentUTI("public.jpeg") else {
            problem = "Photo messages are unavailable. Check Messages or use a private unlock."
            return false
        }
        return true
    }
    private func compose(_ image: Data) {
        guard model.active, messagesReady(), !contacts.isEmpty else { return }
        let controller = MFMessageComposeViewController()
        controller.recipients = contacts.map(\.phone)
        controller.body = "I’m using an emergency unlock to end my Block session. Thanks for keeping me accountable."
        guard controller.addAttachmentData(image, typeIdentifier:"public.jpeg", filename:"Block.jpg") else {
            problem = "Couldn’t attach the photo. Try taking another."
            return
        }
        problem = nil
        sessionStart = model.data.started
        sent = false
        draft = controller
        composing = true
    }
}

private struct FreshPhoto: UIViewControllerRepresentable {
    let done: (Data?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(done) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.cameraDevice = .front
        camera.cameraCaptureMode = .photo
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (Data?) -> Void
        init(_ done: @escaping (Data?) -> Void) { self.done = done }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey:Any]) {
            guard let image = info[.originalImage] as? UIImage else { done(nil); return }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let scale = 720 / max(image.size.width,image.size.height)
            let size = CGSize(width:image.size.width * scale,height:image.size.height * scale)
            let small = UIGraphicsImageRenderer(size:size,format:format).image { _ in image.draw(in:CGRect(origin:.zero,size:size)) }
            for quality in [0.74,0.52,0.32,0.2] {
                if let data = small.jpegData(compressionQuality:quality), data.count < 480000 { done(data); return }
            }
            done(nil)
        }
    }
}
