import SwiftUI
import CloudKit

// Accept private invitations on both a cold launch and an existing scene.
final class BlockDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = ShareScene.self
        return config
    }
}

final class ShareScene: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let invitation = options.cloudKitShareMetadata { receive(invitation) }
    }
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        receive(metadata)
    }
    private func receive(_ metadata: CKShare.Metadata) {
        Task { @MainActor in await Friends.shared.accept(metadata) }
    }
}

private struct Friend: Identifiable {
    let id: CKRecordZone.ID
    let name: String
    let days: Int
    let updated: Date

    init?(_ record: CKRecord) {
        guard record.recordType == "FocusProfile", let name = record["nickname"] as? String,
              let days = record["days"] as? NSNumber, let updated = record["updatedDay"] as? Date else { return nil }
        id = record.recordID.zoneID
        self.name = String(name.prefix(24))
        self.days = max(0, days.intValue)
        self.updated = updated
    }
}

private struct Invitation: Identifiable {
    let share: CKShare
    var id: CKRecord.ID { share.recordID }
}

@MainActor @Observable final class Friends {
    static let shared = Friends()
    private let zoneName = "BlockStreak"
    private let accountKey = "streakAccount"
    private var zone: CKRecordZone { CKRecordZone(zoneName: zoneName) }
    private var database: CKDatabase { CKContainer.default().privateCloudDatabase }
    var present = false
    fileprivate var people: [Friend] = []
    fileprivate var nickname = ""
    fileprivate var message: String?
    fileprivate var revision = 0
    fileprivate var syncing: Bool { UserDefaults.standard.string(forKey: accountKey) != nil }

    func disconnect() {
        UserDefaults.standard.removeObject(forKey: accountKey)
        people = []
        nickname = ""
    }

    private func profile(_ id: CKRecordZone.ID) -> CKRecord.ID {
        CKRecord.ID(recordName: "profile", zoneID: id)
    }

    fileprivate func load() async throws {
        let container = CKContainer.default()
        guard try await container.accountStatus() == .available else { throw CKError(.notAuthenticated) }
        let account = try await container.userRecordID().recordName
        if UserDefaults.standard.string(forKey: accountKey) != account { disconnect() }
        if let record = try await existingProfile() {
            nickname = record["nickname"] as? String ?? ""
        } else { disconnect() }
        let shared = container.sharedCloudDatabase
        let zones = try await shared.allRecordZones().filter { $0.zoneID.zoneName == zoneName }
        var list = [Friend]()
        for zone in zones {
            do {
                let record = try await shared.record(for: profile(zone.zoneID))
                if let friend = Friend(record) { list.append(friend) }
            } catch let error as CKError where [.unknownItem, .zoneNotFound, .userDeletedZone].contains(error.code) {
                continue
            }
        }
        people = list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func existingProfile() async throws -> CKRecord? {
        do { return try await database.record(for: profile(zone.zoneID)) }
        catch let error as CKError where [.unknownItem, .zoneNotFound, .userDeletedZone].contains(error.code) {
            return nil
        }
    }

    private func write(_ record: CKRecord, name: String, streak: Int) async throws {
        let day = Calendar.current.startOfDay(for: Date())
        if let saved = Friend(record), saved.days == streak, saved.updated == day, saved.name == name { return }
        record["nickname"] = name
        record["days"] = NSNumber(value: streak)
        record["updatedDay"] = day
        _ = try await database.save(record)
    }

    fileprivate func save(_ name: String, streak: Int) async throws {
        let account = try await CKContainer.default().userRecordID().recordName
        let record: CKRecord
        if let saved = try await existingProfile() { record = saved }
        else {
            let savedZone = try await database.save(zone)
            record = CKRecord(recordType: "FocusProfile", recordID: profile(savedZone.zoneID))
        }
        try await write(record, name: name, streak: streak)
        UserDefaults.standard.set(account, forKey: accountKey)
        nickname = name
    }

    func update(_ model: Model) async {
        guard let owner = UserDefaults.standard.string(forKey: accountKey) else { return }
        do {
            guard try await CKContainer.default().userRecordID().recordName == owner else { disconnect(); return }
            guard let record = try await existingProfile(), let saved = Friend(record) else { disconnect(); return }
            guard !Task.isCancelled, UserDefaults.standard.string(forKey: accountKey) == owner else { return }
            let now = Date()
            try await write(record, name: saved.name, streak: model.book.including(model.data.started, now: now).streak(now: now))
        } catch {
            if !Task.isCancelled { message = "Couldn’t refresh your streak. Open Friends and save to retry." }
        }
    }

    fileprivate func invite() async throws -> Invitation {
        let current = try await database.recordZone(for: zone.zoneID)
        let record: CKRecord
        if let reference = current.share {
            record = try await database.record(for: reference.recordID)
        } else {
            let share = CKShare(recordZoneID: current.zoneID)
            share.publicPermission = .none
            share[CKShare.SystemFieldKey.title] = "Block streak"
            record = try await database.save(share)
        }
        guard let share = record as? CKShare else { throw CKError(.internalError) }
        return Invitation(share: share)
    }

    func accept(_ metadata: CKShare.Metadata) async {
        guard metadata.containerIdentifier == CKContainer.default().containerIdentifier,
              metadata.share.recordID.zoneID.zoneName == zoneName else { return }
        do {
            _ = try await CKContainer.default().accept(metadata)
            revision += 1
        } catch { message = "Couldn’t join. Check iCloud or ask for a new invitation." }
        present = true
    }

    fileprivate func removeProfile() async throws {
        _ = try await database.deleteRecordZone(withID: zone.zoneID)
        UserDefaults.standard.removeObject(forKey: accountKey)
        nickname = ""
    }

    fileprivate func leave(_ id: CKRecordZone.ID) async throws {
        _ = try await CKContainer.default().sharedCloudDatabase.deleteRecordZone(withID: id)
        people.removeAll { $0.id == id }
    }
}

struct FriendsView: View {
    let streak: Int
    @Environment(\.dismiss) private var dismiss
    @State private var store = Friends.shared
    @State private var name = ""
    @State private var busy = false
    @State private var loaded = false
    @State private var saved = false
    @State private var invitation: Invitation?
    @State private var deleting = false
    @State private var leaving: Friend?
    private var clean: String { String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24)) }

    var body: some View {
        VStack {
            HStack {
                Heading("Friends")
                Button("Done") { dismiss() }.foregroundStyle(Style.mint)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    #if targetEnvironment(simulator) && DEBUG
                    Text("Use an iPhone signed in to iCloud to share streaks.")
                    #else
                    if busy { ProgressView() }
                    if let message = store.message { Text(message).font(.callout).foregroundStyle(Style.mint) }
                    if loaded {
                        profile
                        Text("Following").font(Style.heading(28))
                        if store.people.isEmpty {
                            Text("Open a friend’s invitation to see their streak. Invite them back to share yours.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(store.people) { friend in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(friend.name).font(.headline).lineLimit(1)
                                    Text("As of " + friend.updated.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(friend.days) " + (friend.days == 1 ? "day" : "days")).foregroundStyle(Style.mint)
                                Menu { Button("Stop following", role: .destructive) { leaving = friend } } label: {
                                    Image(systemName: "ellipsis").frame(width: 40, height: 44)
                                }.accessibilityLabel("Manage " + friend.name)
                            }
                        }
                    }
                    Button("Refresh") { store.message = nil; Task { await refresh() } }.foregroundStyle(Style.mint)
                    #endif
                }.disabled(busy).padding(.bottom, 28)
            }
        }.padding(.horizontal, 20)
            .task(id: store.revision) {
                #if !(targetEnvironment(simulator) && DEBUG)
                await refresh()
                #endif
            }
            .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged)) { _ in
                store.disconnect()
                loaded = false
                invitation = nil
                name = ""
                store.message = "iCloud account changed. Refresh to continue."
            }
            .sheet(item: $invitation) { InviteSheet(invitation: $0) }
            .alert("Delete your iCloud profile?", isPresented: $deleting) {
                Button("Delete profile", role: .destructive) { Task { await perform { try await store.removeProfile(); name = "" } } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Everyone loses access to your streak. Your local sessions stay on this phone.") }
            .alert("Stop following?", isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } })) {
                Button("Stop following", role: .destructive) {
                    if let id = leaving?.id { Task { await perform { try await store.leave(id) } } }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("You’ll need another invitation to see their streak again.") }
    }

    private var profile: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("My profile").font(.headline)
            TextField("Display name", text: $name).textFieldStyle(.roundedBorder)
                .onChange(of: name) { _, value in name = String(value.prefix(24)); saved = false }
            Text("Saving updates your name, streak and update day in iCloud as you use Block. Invited people can see them. Apple may show iCloud identities to participants. Sessions and app choices stay here.")
                .font(.footnote).foregroundStyle(.secondary)
            Action(saved ? "Saved" : "Save profile", "checkmark") {
                Task { await perform { try await store.save(clean, streak: streak); saved = true } }
            }.disabled(clean.isEmpty)
            if !store.nickname.isEmpty {
                if store.syncing {
                    Action("Invite or manage", "person.badge.plus", light: false) {
                        Task { await perform { invitation = try await store.invite() } }
                    }
                }
                Button("Delete profile", role: .destructive) { deleting = true }.font(.subheadline)
            }
        }.plate()
    }

    private func refresh() async {
        await perform(clear: false) {
            try await store.load()
            name = store.nickname
            loaded = true
        }
    }
    private func perform(clear: Bool = true, _ operation: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        if clear { store.message = nil }
        do { try await operation() }
        catch let error as CKError where error.code == .notAuthenticated {
            store.message = "Sign in to iCloud in Settings to use Friends."
        } catch { store.message = "Couldn’t connect to iCloud. Check your connection and try again." }
    }
}

private struct InviteSheet: UIViewControllerRepresentable {
    let invitation: Invitation
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: invitation.share, container: .default())
        controller.availablePermissions = [.allowPrivate, .allowReadOnly]
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}
    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        func itemTitle(for csc: UICloudSharingController) -> String? { "Block streak" }
        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            Task { @MainActor in Friends.shared.message = "Couldn’t save the invitation. Try again." }
        }
    }
}
