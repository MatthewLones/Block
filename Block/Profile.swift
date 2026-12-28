import SwiftUI
import PhotosUI

@MainActor @Observable final class LocalProfile {
    static let shared = LocalProfile()
    private let imageFile = URL.applicationSupportDirectory.appending(path: "portrait.jpg")
    private let listFile = URL.applicationSupportDirectory.appending(path: "friends.json")
    private(set) var photo: UIImage?
    private(set) var cards: [FriendCard] = []
    private(set) var id = UUID()
    var pending: FriendCard?
    var error: String?

    private init() {
        photo = UIImage(contentsOfFile: imageFile.path)
        if let data = try? Data(contentsOf: listFile), let list = try? JSONDecoder().decode([FriendCard].self, from: data) {
            cards = list
        }
        if let value = UserDefaults.standard.string(forKey: "cardID"), let saved = UUID(uuidString: value) { id = saved }
        else { UserDefaults.standard.set(id.uuidString, forKey: "cardID") }
    }

    func reset() {
        for url in [imageFile, listFile] { try? FileManager.default.removeItem(at: url) }
        photo = nil
        pending = nil
        cards = []
        error = nil
        id = UUID()
        UserDefaults.standard.set(id.uuidString, forKey: "cardID")
        UserDefaults.standard.removeObject(forKey: "profileName")
        UserDefaults.standard.removeObject(forKey: "liveSharing")
    }

    func portrait(_ image: UIImage?) -> Bool {
        do {
            if let image {
                guard let data = image.jpegData(compressionQuality: 0.85) else { throw CocoaError(.fileWriteUnknown) }
                try data.write(to: imageFile, options: [.atomic, .completeFileProtection])
            } else if photo != nil { try FileManager.default.removeItem(at: imageFile) }
            photo = image
            return true
        } catch {
            self.error = "Couldn’t save the photo. Check your iPhone storage."
            return false
        }
    }

    func receive(_ url: URL) -> Bool {
        guard url.scheme == "blockfocus" else { return false }
        pending = nil
        guard let card = FriendCard.read(url) else { error = "That friend link is invalid."; return true }
        guard card.id != id else { error = "That’s your own streak."; return true }
        guard !cards.contains(where: { $0.id == card.id && $0.date >= card.date }) else {
            error = "You already have this streak or a newer one."
            return true
        }
        error = nil
        pending = card
        return true
    }

    func save(_ list: [FriendCard]) {
        do {
            try JSONEncoder().encode(list).write(to: listFile, options: [.atomic, .completeFileProtection])
            cards = list
            pending = nil
            error = nil
        } catch { self.error = "Couldn’t save friends. Check your iPhone storage." }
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

struct ProfileView: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("profileName") private var name = ""
    @AppStorage("liveSharing") private var live = false
    @State private var local = LocalProfile.shared
    @State private var editing = false
    @State private var showingLive = false
    @State private var pasting = false
    @State private var link = ""
    @State private var badge: ShareBadge?
    @State private var removing: UUID?
    private var streak: Int {
        let now = Date()
        return model.book.including(model.data.started, now: now).streak(now: now)
    }
    private var days: String { "\(streak) " + (streak == 1 ? "day" : "days") }

    var body: some View {
        VStack(spacing: 18) {
            PanelHeader(title: "Profile") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Button { editing = true } label: {
                        HStack(spacing: 16) {
                            Avatar(name: name, size: 68, photo: local.photo)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(name.isEmpty ? "Set up profile" : name).font(.title3.weight(.semibold)).lineLimit(1)
                                Text("Edit profile").foregroundStyle(Style.mint).font(.subheadline)
                            }
                            Spacer()
                            Image(systemName: "pencil").frame(width: 42, height: 42).charcoalButton()
                        }.contentShape(Rectangle())
                    }.buttonStyle(BlockPress()).accessibilityLabel("Edit profile")
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Current streak").foregroundStyle(.secondary).font(.subheadline)
                            Text(days).font(Style.heading(36)).foregroundStyle(Style.mint)
                        }
                        Spacer()
                        Button { badge = ShareBadge(kind: "Focus streak", value: days, date: Date()) } label: {
                            Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44).charcoalButton()
                        }.buttonStyle(BlockPress()).accessibilityLabel("Share streak").disabled(streak == 0)
                    }.plate()
                    friends
                }.padding(.bottom, 30)
            }
        }.padding(.horizontal, 20)
            .sheet(isPresented: $editing) { EditProfile(name: name, photo: local.photo).sheetStyle() }
            .sheet(isPresented: $showingLive) { LiveFriendsView().sheetStyle() }
            .sheet(item: $badge) { BadgeSheet(badge: $0).sheetStyle() }
            .onChange(of: Friends.shared.openLive, initial: true) { _, open in
                if open { showingLive = true; Friends.shared.openLive = false }
            }
    }

    private var friends: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Friends").font(Style.heading(30))
                Spacer()
                Button { pasting.toggle(); link = ""; local.error = nil } label: {
                    Image(systemName: pasting ? "xmark" : "plus").frame(width: 42, height: 42).charcoalButton()
                }.buttonStyle(BlockPress()).accessibilityLabel("Add friend")
            }
            if pasting {
                HStack {
                    TextField("Paste a friend link", text: $link).textInputAutocapitalization(.never)
                        .autocorrectionDisabled().tint(Style.mint)
                    Button("Open") {
                        if let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)), local.receive(url) {
                            pasting = false
                        } else { local.error = "Paste a Block friend link." }
                    }.foregroundStyle(Style.mint)
                }.plate()
            }
            if let error = local.error { Text(error).font(.footnote).foregroundStyle(Style.mint) }
            if let next = local.pending {
                VStack {
                    card(next)
                    HStack {
                        Button("Cancel") { local.pending = nil }
                        Spacer()
                        Button(local.cards.contains(where: { $0.id == next.id }) ? "Update streak" : "Add friend") {
                            local.save([next] + local.cards.filter { $0.id != next.id })
                        }.foregroundStyle(Style.mint)
                    }.frame(minHeight: 44)
                }.plate()
            }
            ForEach(local.cards) { item in
                HStack {
                    card(item)
                    if removing == item.id {
                        Button("Remove", role: .destructive) {
                            local.save(local.cards.filter { $0.id != item.id })
                            removing = nil
                        }.font(.footnote)
                    }
                    Button { removing = removing == item.id ? nil : item.id } label: {
                        Image(systemName: removing == item.id ? "xmark" : "ellipsis").frame(width: 34, height: 44)
                    }.buttonStyle(.plain).accessibilityLabel("Manage " + item.name)
                }
            }
            if !name.isEmpty, let url = FriendCard(id: local.id, name: name, days: streak, date: Date()).link {
                ShareLink(item: url.absoluteString, preview: SharePreview("My Block streak")) {
                    Label("Share friend link", systemImage: "link").font(.headline).frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(.black).background(.white.gradient, in: Capsule())
                }.buttonStyle(BlockPress())
            } else {
                Action("Add your name", "pencil") { editing = true }
            }
            Text("Links share your name and current streak. Send a new link to update it.")
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button { showingLive = true } label: {
                HStack {
                    Label("Live sharing", systemImage: "icloud")
                    Spacer()
                    Text(live ? "On" : "Optional").foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption)
                }.font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    private func card(_ item: FriendCard) -> some View {
        HStack {
            Avatar(name: item.name, size: 40)
            VStack(alignment: .leading) {
                Text(item.name).font(.headline).lineLimit(1)
                Text(item.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(item.days) " + (item.days == 1 ? "day" : "days")).foregroundStyle(Style.mint)
        }
    }
}

private struct EditProfile: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("profileName") private var saved = ""
    @State var name: String
    @State var photo: UIImage?
    @State private var item: PhotosPickerItem?
    @State private var error: String?
    @State private var loading = false
    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        VStack(spacing: 18) {
            PanelHeader(title: "Edit profile") { dismiss() }
            ScrollView {
                VStack(spacing: 18) {
                    PhotosPicker(selection: $item, matching: .images) {
                        Avatar(name: clean, size: 110, photo: photo)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "camera.fill").foregroundStyle(.black).frame(width: 36, height: 36)
                                    .background(Style.mint, in: Circle())
                            }
                    }.buttonStyle(BlockPress()).accessibilityLabel("Choose photo")
                    if loading { ProgressView() }
                    if photo != nil { Button("Remove photo") { photo = nil; item = nil }.foregroundStyle(Style.mint) }
                    if let error { Text(error).font(.footnote).foregroundStyle(Style.mint) }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Display name").font(.subheadline).foregroundStyle(.secondary)
                        BlockField(placeholder: "Your name", value: $name)
                    }
                }.padding(.top, 12)
            }
            Action("Save changes", "checkmark") {
                if LocalProfile.shared.portrait(photo) {
                    saved = clean
                    if Friends.shared.syncing { Task { await Friends.shared.update(model) } }
                    dismiss()
                } else { error = LocalProfile.shared.error }
            }.disabled(loading || (clean.isEmpty && photo == nil && saved.isEmpty && LocalProfile.shared.photo == nil) ||
                       (clean.isEmpty && Friends.shared.syncing) || clean.utf8.count > 256)
        }.padding(.horizontal, 20).padding(.bottom, 18)
            .task(id: item) {
                guard let item else { loading = false; return }
                loading = true
                error = nil
                do {
                    guard let data = try await item.loadTransferable(type: Data.self), let source = UIImage(data: data),
                          let reduced = await source.byPreparingThumbnail(ofSize: CGSize(width: 480, height: 480))
                    else { throw CocoaError(.fileReadCorruptFile) }
                    try Task.checkCancellation()
                    photo = reduced
                } catch { if !Task.isCancelled { self.error = "Couldn’t load this photo. Try another." } }
                if !Task.isCancelled { loading = false }
            }
    }
    @Environment(Model.self) private var model
}
