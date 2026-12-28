import SwiftUI
import AVFoundation

struct AccountabilityPanel: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var store = Friends.shared
    @State private var selected = Set<String>()
    var body: some View {
        VStack(spacing:18) {
            PanelHeader(title:"Accountability") { dismiss() }
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    Text("Choose up to 10 friends. For an emergency unlock, take a fresh photo and confirm sending it to everyone selected.")
                    Text("Friends must first turn on Receive recovery photos on your profile. Photos appear in Block for 24 hours. Recipients can keep copies.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if !store.enrolled { Text("Add friends from Activity → Profile.").foregroundStyle(Style.mint) }
                    ForEach(store.people.filter { $0.status == "friend" }) { friend in
                        let included = selected.contains(friend.code)
                        Button {
                            if included { selected.remove(friend.code) }
                            else if selected.count < 10 { selected.insert(friend.code) }
                        } label: {
                            HStack {
                                Avatar(name:friend.name,size:40,photo:friend.image)
                                Text(friend.name).lineLimit(1)
                                Spacer()
                                if friend.canSend != 1 { Text("Needs consent").font(.caption) }
                                Image(systemName:included ? "checkmark.circle.fill" : "circle").foregroundStyle(Style.mint)
                            }.frame(minHeight:48).contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(!included && (friend.canSend != 1 || selected.count >= 10))
                    }
                    if !selected.isEmpty { Button("Clear selection") { selected.removeAll() }.foregroundStyle(.secondary) }
                    if let error = store.message { Text(error).font(.footnote) }
                }
            }
            Action(selected.isEmpty ? "Keep recovery private" : "Save contacts (\(selected.count))","checkmark") {
                model.setAccountability(Array(selected))
                dismiss()
            }
        }.padding(.horizontal,20).padding(.bottom,18)
            .task {
                selected = Set(model.data.accountability ?? [])
                await store.refresh(model)
            }
    }
}

struct RecoveryPanel: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var store = Friends.shared
    @State private var camera = false
    @State private var photo: Data?
    @State private var sending = false
    @State private var fallback = false
    @State private var problem: String?
    private var codes: [String] { model.data.accountability ?? [] }
    private var contacts: [Friend] { store.people.filter { codes.contains($0.code) && $0.canSend == 1 && $0.status == "friend" } }

    var body: some View {
        VStack(spacing:18) {
            PanelHeader(title:"Lost your Block?") { dismiss() }.disabled(sending)
            ScrollView {
                VStack(spacing:18) {
                    if let photo, let image = UIImage(data:photo) {
                        Image(uiImage:image).resizable().scaledToFit().frame(maxHeight:250)
                            .clipShape(RoundedRectangle(cornerRadius:22)).privacySensitive()
                        Button("Retake") { self.photo = nil; camera = true }.foregroundStyle(Style.mint).disabled(sending)
                    }
                    Text("A fresh photo and an emergency unlock notice will appear in these friends’ Block profiles for 24 hours.")
                    ForEach(contacts) { friend in
                        HStack {
                            Avatar(name:friend.name,size:40,photo:friend.image)
                            Text(friend.name)
                            Spacer()
                        }
                    }
                    if contacts.count != codes.count { Text("Some contacts are unavailable.").foregroundStyle(.secondary) }
                    if let problem { Text(problem).foregroundStyle(Style.mint) }
                }
            }
            if let photo {
                Action(sending ? "Sending…" : "Send photo and unblock","paperplane.fill") {
                    guard model.active else { return }
                    sending = true
                    Task {
                        let ok = await store.sendRecovery(photo,to:codes)
                        sending = false
                        if ok { self.photo = nil; model.end(emergency:true); dismiss() }
                        else { problem = "Couldn’t confirm delivery. Check your connection or unlock privately." }
                    }
                }.disabled(sending || contacts.count != codes.count || contacts.isEmpty)
            } else {
                Action("Take a photo","camera.fill") {
                    Task {
                        if UIImagePickerController.isCameraDeviceAvailable(.front),
                           await AVCaptureDevice.requestAccess(for:.video) { camera = true }
                        else { problem = "Camera unavailable. You can unlock privately." }
                    }
                }.disabled(contacts.count != codes.count || contacts.isEmpty)
            }
            Button("I need a private unlock") { fallback = true }
                .foregroundStyle(.secondary).frame(minHeight:44).disabled(sending)
        }.padding(.horizontal,20).padding(.bottom,12).interactiveDismissDisabled(sending)
            .task { await store.refresh(model) }
            .fullScreenCover(isPresented:$camera) {
                FreshPhoto { result in
                    camera = false
                    photo = result
                }.ignoresSafeArea()
            }
            .alert("Unlock without sending?",isPresented:$fallback) {
                Button("Cancel",role:.cancel) {}
                Button("Unblock now",role:.destructive) { photo = nil; model.end(emergency:true); dismiss() }
            } message: { Text("Use this if sharing is unsafe or unavailable. No new message will be sent.") }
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
            let scale = 320 / max(image.size.width,image.size.height)
            let size = CGSize(width:image.size.width * scale,height:image.size.height * scale)
            let small = UIGraphicsImageRenderer(size:size,format:format).image { _ in image.draw(in:CGRect(origin:.zero,size:size)) }
            for quality in [0.74,0.52,0.32,0.2] {
                if let data = small.jpegData(compressionQuality:quality), data.count < 32500 { done(data); return }
            }
            done(nil)
        }
    }
}
