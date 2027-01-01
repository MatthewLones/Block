import SwiftUI
import AVFoundation
import ContactsUI
import MessageUI

private struct PickNumber: UIViewControllerRepresentable {
    let picked: ([RecoveryContact], Bool) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(picked) }
    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.predicateForEnablingContact = NSPredicate(format:"phoneNumbers.@count > 0")
        picker.predicateForSelectionOfContact = NSPredicate(value:true)
        return picker
    }
    func updateUIViewController(_ vc: CNContactPickerViewController, context: Context) {}
    final class Coordinator: NSObject, CNContactPickerDelegate {
        let picked: ([RecoveryContact], Bool) -> Void
        init(_ picked: @escaping ([RecoveryContact], Bool) -> Void) { self.picked = picked }
        func contactPickerDidCancel(_ picker: CNContactPickerViewController) { picked([], true) }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            let name = CNContactFormatter.string(from:contact, style:.fullName) ?? ""
            var thumbnail:Data?
            if contact.isKeyAvailable(CNContactThumbnailImageDataKey),
               let data = contact.thumbnailImageData, let image = UIImage(data:data) {
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let size = CGSize(width:120,height:120)
                thumbnail = UIGraphicsImageRenderer(size:size,format:format).image { _ in
                    image.draw(in:CGRect(origin:.zero,size:size))
                }.jpegData(compressionQuality:0.8)
            }
            let numbers = contact.phoneNumbers
            let mobile = numbers.filter { $0.label == CNLabelPhoneNumberMobile || $0.label == CNLabelPhoneNumberiPhone }
            // Never guess between two possible recipients of a private photo.
            let candidates = mobile.count == 1 ? mobile : numbers
            var seen = Set<String>()
            let options = candidates.compactMap { entry -> RecoveryContact? in
                guard var person = RecoveryContact(name:name,number:entry.value.stringValue),
                      seen.insert(person.id).inserted else { return nil }
                person.thumbnail = thumbnail
                person.numberLabel = entry.label.map { CNLabeledValue<CNPhoneNumber>.localizedString(forLabel:$0) }
                return person
            }
            picked(options, false)
        }
    }
}

private struct RecipientRow: View {
    let contact: RecoveryContact
    var body: some View {
        HStack(spacing:13) {
            Avatar(name:contact.name,size:46,photo:contact.thumbnail.flatMap { UIImage(data:$0) })
            VStack(alignment:.leading,spacing:3) {
                Text(contact.name).font(.headline).lineLimit(1)
                if let label = contact.numberLabel {
                    Text(label.capitalized).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }.privacySensitive()
    }
}

private struct RecoveryMark: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var sent = false
    var body: some View {
        ZStack {
            Circle().fill(Style.mint.opacity(0.1))
            Image(systemName:sent ? "lock.open.fill" : "lock.fill")
                .contentTransition(.symbolEffect(.replace))
                .font(.system(size:31,weight:.medium))
            Image(systemName:"message.fill").font(.system(size:17))
                .foregroundStyle(Style.ink).frame(width:33,height:33)
                .background(Style.mint,in:Circle()).offset(x:29,y:26)
                .scaleEffect(sent ? 1 : 0.65)
        }.frame(width:76,height:76).foregroundStyle(Style.mint).accessibilityHidden(true)
        .task {
            if reduced { sent = true; return }
            do { try await Task.sleep(for:.milliseconds(520)) } catch { return }
            withAnimation(.spring(response:0.46,dampingFraction:0.66)) { sent = true }
        }
    }
}

struct AccountabilityPanel: View {
    var onboarding = false
    var advance: (() -> Void)?
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var selected = [RecoveryContact]()
    @State private var picking = false
    @State private var choices = [RecoveryContact]()
    @State private var choosing = false

    private func add(_ contact:RecoveryContact) {
        if let index = selected.firstIndex(where:{ $0.id == contact.id }) {
            selected[index] = contact
            error = "Updated \(contact.name)."
        } else if selected.count < 10 {
            selected.append(contact)
            error = nil
        }
    }
    @State private var error: String?

    var body: some View {
        VStack(spacing:18) {
            if onboarding {
                HStack { SetupProgress(step: .contacts); Spacer() }.frame(height:44).padding(.top,10)
            } else {
                PanelHeader(title:"Accountability", simple:true) { dismiss() }
            }
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    if onboarding {
                        RecoveryMark().padding(.top,14)
                        Text("Emergency contacts").font(Style.heading(42)).tracking(-1.1)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Text("Lost your Puck? Send a selfie to your emergency contacts to unlock.")
                        .font(.title3).fixedSize(horizontal:false, vertical:true)
                    ForEach(selected) { contact in
                        HStack {
                            RecipientRow(contact:contact)
                            Button { selected.removeAll { $0.id == contact.id } } label: {
                                Image(systemName:"minus.circle.fill").foregroundStyle(.secondary).frame(width:44,height:44)
                            }.accessibilityLabel("Remove " + contact.name)
                        }.plate()
                    }
                    if selected.count < 10 {
                        Action("Add contact","person.badge.plus",light:false) {
                            error = nil
                            #if DEBUG && targetEnvironment(simulator)
                            if ProcessInfo.processInfo.arguments.contains("-uiTest") {
                                let i = selected.count
                                if let contact = RecoveryContact(name:"Test contact " + String(i+1), number:"613555010" + String(i)) {
                                    selected.append(contact)
                                }
                                return
                            }
                            #endif
                            choices = []
                            picking = true
                        }
                    }
                    if let error { Text(error).foregroundStyle(Style.mint) }
                    if selected.count > 1 {
                        Text("Group messages share numbers and replies.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            Label("Adding contacts won’t notify them.", systemImage:"bell.slash")
                .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            Action(onboarding ? "Continue" : "Save contacts", onboarding ? "arrow.right" : "checkmark") {
                guard model.setAccountability(selected) else {
                    error = "Couldn’t save contacts. Try again between sessions."
                    return
                }
                if onboarding { advance?() } else { dismiss() }
            }.disabled(!RecoveryContact.validList(selected) || !model.canEditModes)
        }.padding(.horizontal,20).padding(.bottom,18)
            .task { selected = model.data.recoveryContacts ?? [] }
            .sheet(isPresented:$picking,onDismiss:{ choosing = !choices.isEmpty }) {
                PickNumber { contacts, cancelled in
                    picking = false
                    guard !cancelled else { return }
                    if contacts.isEmpty { error = "Choose a number without an extension." }
                    else if contacts.count == 1 { add(contacts[0]) }
                    else { choices = contacts }
                }
            }
            .confirmationDialog("Which number?",isPresented:$choosing,titleVisibility:.visible) {
                ForEach(choices) { contact in
                    Button((contact.numberLabel ?? "Phone") + " · " + contact.phone) { add(contact); choices = [] }
                }
                Button("Cancel",role:.cancel) { choices = [] }
            }
    }
}

struct MessageDraft: UIViewControllerRepresentable {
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
    @State private var problem: String?
    @State private var draft: MFMessageComposeViewController?
    @State private var composing = false
    @State private var sent = false
    @State private var sessionStart: Date?
    private var contacts: [RecoveryContact] { model.data.recoveryContacts ?? [] }

    var body: some View {
        VStack(spacing:18) {
            PanelHeader(title:"Lost your Puck?") { dismiss() }
            ScrollView {
                VStack(spacing:18) {
                    if let photo, let image = UIImage(data:photo) {
                        Image(uiImage:image).resizable().scaledToFit().frame(maxHeight:230)
                            .clipShape(RoundedRectangle(cornerRadius:22)).privacySensitive()
                        Button("Retake") { self.photo = nil; camera = true }.foregroundStyle(Style.mint)
                    }
                    Text(contacts.isEmpty ? "Scan a paired Puck to end this session." : "Send a selfie to unlock.")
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
                        else { problem = "Allow camera access in Settings or scan your Puck." }
                    }
                }.disabled(contacts.isEmpty || !model.active)
            }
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
                        if result != .sent { problem = "Still focused. If Screen Time blocked Messages, check Communication Limits or scan your Puck." }
                        composing = false
                    }.ignoresSafeArea().interactiveDismissDisabled()
                }
            }
    }

    private func messagesReady() -> Bool {
        guard MFMessageComposeViewController.canSendText(),
              MFMessageComposeViewController.canSendAttachments(),
              MFMessageComposeViewController.isSupportedAttachmentUTI("public.jpeg") else {
            problem = "Photo messages are unavailable. Check Messages or scan your Puck."
            return false
        }
        return true
    }
    private func compose(_ image: Data) {
        guard model.active, messagesReady(), !contacts.isEmpty else { return }
        let controller = MFMessageComposeViewController()
        controller.recipients = contacts.map(\.phone)
        controller.body = "I’m using an emergency unlock to end my Puck session. Thanks for keeping me accountable."
        guard controller.addAttachmentData(image, typeIdentifier:"public.jpeg", filename:"Puck.jpg") else {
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
