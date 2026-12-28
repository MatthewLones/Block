import SwiftUI
import PhotosUI

@MainActor @Observable final class LocalProfile {
    static let shared = LocalProfile()
    private let file = URL.applicationSupportDirectory.appending(path: "portrait-v2.json")
    private let legacy = URL.applicationSupportDirectory.appending(path: "portrait.jpg")
    private struct Portrait: Codable {
        let source: Data
        let square: Data
        let crop: Crop
    }
    private(set) var photo: UIImage?
    private(set) var source: UIImage?
    private(set) var crop = Crop()
    private(set) var thumbnail: Data?

    private init() {
        if let data = try? Data(contentsOf: file),
           let value = try? JSONDecoder().decode(Portrait.self, from: data) {
            crop = value.crop
            source = UIImage(data: value.source)
            photo = UIImage(data: value.square)
        } else {
            source = UIImage(contentsOfFile: legacy.path)
            photo = source
        }
        thumbnail = smallImage()
    }

    private func smallImage() -> Data? {
        guard let photo else { return nil }
        let renderer = ImageRenderer(content: Image(uiImage: photo).resizable().scaledToFill()
            .frame(width: 144, height: 144).clipped())
        renderer.scale = 1
        guard let data = renderer.uiImage?.jpegData(compressionQuality: 0.72), data.count <= 32000 else { return nil }
        return data
    }

    func reset() {
        try? save(nil, crop: Crop())
        try? FileManager.default.removeItem(at: URL.applicationSupportDirectory.appending(path: "friends.json"))
        for key in ["cardID","liveSharing","profileName"] { UserDefaults.standard.removeObject(forKey: key) }
    }

    func save(_ image: UIImage?, crop: Crop) throws {
        if let image {
            let renderer = ImageRenderer(content: CropImage(image: image, crop: crop, side: 400))
            renderer.scale = 1
            guard let square = renderer.uiImage?.jpegData(compressionQuality: 0.91),
                  let original = image.jpegData(compressionQuality: 0.9) else { throw CocoaError(.fileWriteUnknown) }
            let value = Portrait(source: original, square: square, crop: crop)
            try JSONEncoder().encode(value).write(to: file, options: [.atomic,.completeFileProtection])
            photo = UIImage(data: square)
        } else {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            photo = nil
        }
        try? FileManager.default.removeItem(at: legacy)
        self.crop = crop
        source = image
        thumbnail = smallImage()
    }
}

struct ProfileButton: View {
    @Environment(Model.self) private var model
    @AppStorage("profileName") private var name = ""
    var body: some View {
        Button { model.profile = true } label: {
            Avatar(name: name, size: 44, photo: LocalProfile.shared.photo).charcoalButton()
        }.buttonStyle(BlockPress()).accessibilityLabel("Profile")
    }
}

struct Avatar: View {
    let name: String
    let size: CGFloat
    var photo: UIImage? = nil
    var body: some View {
        Group {
            if let photo { Image(uiImage: photo).resizable().scaledToFill() }
            else if name.isEmpty { Image(systemName: "person.fill") }
            else { Text(String(name.prefix(1)).uppercased()) }
        }
        .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
        .foregroundStyle(Style.mint).frame(width: size, height: size)
        .background(Style.mint.opacity(0.09)).clipShape(Circle()).accessibilityHidden(true)
    }
}

private struct Identity: View {
    let name: String
    let photo: UIImage?
    let days: Int
    var body: some View {
        VStack(spacing: 10) {
            Avatar(name: name, size: 104, photo: photo)
                .overlay(Circle().stroke(.white.opacity(0.15), lineWidth: 1))
            Text(name.isEmpty ? "Set up profile" : name).font(Style.heading(33))
                .lineLimit(1).minimumScaleFactor(0.6)
            Label("\(days) day streak", systemImage: "flame.fill")
                .foregroundStyle(Style.mint).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 15).padding(.vertical, 8)
                .background(Style.mint.opacity(0.09), in: Capsule())
        }.frame(maxWidth: .infinity).padding(.vertical, 10)
    }
}

struct ProfileView: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @AppStorage("profileName") private var name = ""
    @State private var local = LocalProfile.shared
    @State private var store = Friends.shared
    @State private var editing = false
    @State private var adding = false
    @State private var selected: Friend?
    private var streak: Int {
        let now = Date()
        return model.book.including(model.data.started, now: now).streak(now: now)
    }
    var body: some View {
        VStack(spacing: 12) {
            PanelHeader(title: "Profile") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Button { editing = true } label: {
                        Identity(name: name, photo: local.photo, days: streak)
                            .overlay(alignment: .topTrailing) {
                                Image(systemName: "pencil").frame(width: 42, height: 42).charcoalButton()
                            }.contentShape(Rectangle())
                    }.buttonStyle(BlockPress()).accessibilityLabel("Edit profile")
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Friends").font(Style.heading(29))
                        ForEach(store.people) { person in
                            row(person)
                            Divider()
                        }
                        if let error = store.message {
                            Text(error).font(.footnote).foregroundStyle(Style.mint)
                        }
                    }
                }.padding(.bottom, 12)
            }.refreshable { await store.refresh(model) }
            Action("Add a new friend", "person.2.fill") { store.message = nil; adding = true }
        }.padding(.horizontal, 20).padding(.bottom, 18)
            .sheet(isPresented: $editing) {
                EditProfile(name: name, photo: local.source, crop: local.crop).sheetStyle()
            }
            .sheet(isPresented: $adding) { AddFriend(name: name).sheetStyle() }
            .sheet(item: $selected) { person in FriendView(id: person.code).sheetStyle() }
            .task(id: phase) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    await store.refresh(model)
                    do { try await Task.sleep(for: .seconds(30)) } catch { break }
                }
            }
    }

    @ViewBuilder private func row(_ person: Friend) -> some View {
        HStack(spacing: 12) {
            Avatar(name: person.name, size: 48, photo: person.image)
            VStack(alignment: .leading, spacing: 4) {
                Text(person.status == "sent" ? person.code : person.name)
                    .font(.headline).lineLimit(1)
                switch person.status {
                case "received": Text("Friend request").font(.caption).foregroundStyle(.secondary)
                case "sent": Text("Request sent").font(.caption).foregroundStyle(.secondary)
                default:
                    Text(person.notice == nil ? "\(person.days) day streak" : "Recovery photo")
                        .font(.subheadline).foregroundStyle(Style.mint)
                }
            }
            Spacer()
            if person.status == "friend" {
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            } else {
                if person.status == "received" {
                    Button { Task { await store.change("accept", code: person.code) } } label: {
                        Image(systemName: "checkmark").foregroundStyle(Style.mint).frame(width: 44,height: 44).charcoalButton()
                    }.accessibilityLabel("Accept")
                }
                Button { Task { await store.change("remove", code: person.code) } } label: {
                    Image(systemName: "xmark").frame(width: 44,height: 44).charcoalButton()
                }.accessibilityLabel(person.status == "received" ? "Decline" : "Cancel request")
            }
        }.buttonStyle(BlockPress()).disabled(store.busy).padding(.vertical, 5)
            .contentShape(Rectangle())
            .onTapGesture { if person.status == "friend" { selected = person } }
            .accessibilityAddTraits(person.status == "friend" ? .isButton : [])
    }
}

private struct FriendView: View {
    let id: String
    @Environment(\.dismiss) private var dismiss
    @State private var store = Friends.shared
    @State private var confirming = false
    @State private var notice: UIImage?
    var body: some View {
        VStack(spacing: 24) {
            PanelHeader(title: "Friend") { dismiss() }
            if let person = store.people.first(where: { $0.code == id && $0.status == "friend" }) {
                ScrollView {
                    VStack(spacing: 20) {
                        Identity(name: person.name, photo: person.image, days: person.days)
                        if let timestamp = person.notice {
                            VStack(spacing: 12) {
                                Text("Emergency unlock").font(.headline)
                                Text(Date(timeIntervalSince1970:Double(timestamp)),style:.relative).font(.caption)
                                if let notice {
                                    Image(uiImage:notice).resizable().scaledToFit().frame(maxHeight:220)
                                        .clipShape(RoundedRectangle(cornerRadius:20))
                                } else {
                                    Button("View photo") { Task { notice = await store.readNotice(id) } }
                                }
                                Button("Delete photo",role:.destructive) {
                                    Task { if await store.change("dismiss",code:id) { notice = nil } }
                                }
                            }.plate().onChange(of: timestamp) { _,_ in notice = nil }
                        }
                        Toggle("Receive recovery photos",isOn: Binding(get: { person.allows == 1 },set: { _ in
                            Task { await store.allowRecovery(from:person) }
                        })).disabled(store.busy).tint(Style.mint).plate()
                    }
                }
                if let error = store.message { Text(error).font(.footnote).foregroundStyle(Style.mint) }
                if confirming {
                    Action("Remove friend", "person.fill.xmark", light: false) {
                        Task { if await store.change("remove", code: id) { dismiss() } }
                    }
                    Button("Cancel") { confirming = false }.foregroundStyle(.secondary)
                } else {
                    Button("Remove friend") { confirming = true }.foregroundStyle(.secondary)
                }
            } else { Text("Friend unavailable").foregroundStyle(.secondary); Spacer() }
        }.padding(.horizontal, 20).padding(.bottom, 24).presentationDetents([.large])
    }
}

private struct AddFriend: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("profileName") private var saved = ""
    @State private var store = Friends.shared
    @State var name: String
    @State private var code = ""
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PanelHeader(title: "Add a new friend") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let mine = store.code {
                        Text("Your code").font(.subheadline).foregroundStyle(.secondary)
                        Button {
                            UIPasteboard.general.string = mine
                            copied = true
                        } label: {
                            HStack {
                                Text(mine).font(.system(size: 23,weight: .medium,design: .monospaced)).tracking(2)
                                Spacer()
                                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            }.foregroundStyle(Style.mint).padding(.horizontal, 18).frame(height: 58).charcoalButton(radius: 19)
                        }.buttonStyle(BlockPress()).accessibilityLabel("Copy " + mine)
                        Divider().padding(.vertical, 6)
                        Text("Friend’s code").font(.subheadline).foregroundStyle(.secondary)
                        BlockField(placeholder: "Enter code", value: $code)
                            .textInputAutocapitalization(.characters).keyboardType(.asciiCapable)
                            .onChange(of: code) { _, text in code = String(text.uppercased().filter { "0123456789ABCDEF".contains($0) }.prefix(10)) }
                        Action("Send request", "paperplane.fill") {
                            Task { if await store.change("request", code: code) { dismiss() } }
                        }.disabled(store.busy || code.count != 10 || code == mine)
                    } else {
                        BlockField(placeholder: "Your name", value: $name)
                        Text("Requests show your name. Friends you accept see your photo and streak. Your account is tied to this iPhone.")
                            .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Action("Get my code", "person.crop.circle") {
                            saved = name.trimmingCharacters(in: .whitespacesAndNewlines)
                            Task { await store.join(model) }
                        }.disabled(store.busy || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if store.busy { ProgressView() }
                    if let error = store.message { Text(error).font(.footnote).foregroundStyle(Style.mint) }
                }
            }
        }.padding(.horizontal, 20).presentationDetents([.height(510),.large])
    }
}
