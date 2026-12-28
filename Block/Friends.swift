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
    fileprivate var inviteError: String?
    fileprivate var people: [Friend] = []
    fileprivate var nickname = ""
    fileprivate var message: String?
    private(set) var revision = 0
    fileprivate var syncing: Bool { UserDefaults.standard.string(forKey: accountKey) != nil }

    func accountChanged() {
        disconnect()
        revision += 1
    }

    func disconnect() {
        UserDefaults.standard.removeObject(forKey: accountKey)
        people = []
        nickname = ""
    }

    private func profile(_ id: CKRecordZone.ID) -> CKRecord.ID {
        CKRecord.ID(recordName: "profile", zoneID: id)
    }

    private static func underlying(_ error: Error) -> CKError? {
        guard let ck = error as? CKError else { return nil }
        if ck.code == .partialFailure, let inner = ck.partialErrorsByItemID?.values.first {
            return underlying(inner)
        }
        return ck
    }

    static func explain(_ error: Error) -> String {
        switch underlying(error)?.code {
        case .notAuthenticated: return "Sign in to iCloud in Settings for live invites."
        case .networkFailure, .networkUnavailable: return "Offline. Reconnect to refresh friends."
        case .permissionFailure: return "Check iCloud access for Block in Settings."
        case .badContainer, .missingEntitlement: return "iCloud isn’t set up for this build."
        case .quotaExceeded: return "Free up space in iCloud to share."
        default: return "Couldn’t reach iCloud. Try again."
        }
    }

    private func currentAccount() async throws -> String {
        let container = CKContainer.default()
        switch try await container.accountStatus() {
        case .available: return try await container.userRecordID().recordName
        case .noAccount: throw CKError(.notAuthenticated)
        case .restricted: throw CKError(.permissionFailure)
        default: throw CKError(.serviceUnavailable)
        }
    }

    fileprivate func load() async throws {
        let container = CKContainer.default()
        let account = try await currentAccount()
        if syncing && UserDefaults.standard.string(forKey: accountKey) != account { disconnect() }
        // A recipient can follow someone without having a private zone of their own.
        do {
            if try await database.allRecordZones().contains(where: { $0.zoneID == zone.zoneID }),
               let record = try await existingProfile() {
                nickname = record["nickname"] as? String ?? ""
            } else {
                nickname = ""
                UserDefaults.standard.removeObject(forKey: accountKey)
            }
        } catch { message = Self.explain(error) }
        let shared = container.sharedCloudDatabase
        let zones = try await shared.allRecordZones().filter { $0.zoneID.zoneName == zoneName }
        var list = [Friend]()
        for zone in zones {
            do {
                let record = try await shared.record(for: profile(zone.zoneID))
                if let friend = Friend(record) { list.append(friend) }
            } catch {
                if !Self.isMissing(error) { message = Self.explain(error) }
            }
        }
        people = list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func isMissing(_ error: Error) -> Bool {
        guard let code = underlying(error)?.code else { return false }
        return [.unknownItem, .zoneNotFound, .userDeletedZone].contains(code)
    }

    private func existingProfile() async throws -> CKRecord? {
        do { return try await database.record(for: profile(zone.zoneID)) }
        catch where Self.isMissing(error) {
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
        let account = try await currentAccount()
        let zones = try await database.allRecordZones()
        if !zones.contains(where: { $0.zoneID == zone.zoneID }) {
            _ = try await database.save(zone)
        }
        let record = try await existingProfile() ?? CKRecord(recordType: "FocusProfile", recordID: profile(zone.zoneID))
        try await write(record, name: name, streak: streak)
        UserDefaults.standard.set(account, forKey: accountKey)
        nickname = name
    }

    fileprivate func rename(_ name: String, streak: Int) async throws {
        guard let owner = UserDefaults.standard.string(forKey: accountKey),
              try await currentAccount() == owner, let record = try await existingProfile() else { return }
        try await write(record, name: name, streak: streak)
        nickname = name
    }

    func update(_ model: Model) async {
        guard let owner = UserDefaults.standard.string(forKey: accountKey) else { return }
        do {
            guard try await CKContainer.default().userRecordID().recordName == owner else { disconnect(); return }
            guard let record = try await existingProfile(), let saved = Friend(record) else { disconnect(); return }
            guard !Task.isCancelled, UserDefaults.standard.string(forKey: accountKey) == owner else { return }
            let now = Date()
            let current = UserDefaults.standard.string(forKey: "profileName") ?? saved.name
            try await write(record, name: current, streak: model.book.including(model.data.started, now: now).streak(now: now))
        } catch {
            if !Task.isCancelled { message = "Couldn’t update your streak." }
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
        } catch { inviteError = "Couldn’t join. Ask for a new invitation." }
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

struct ProfileButton: View {
    @Environment(Model.self) private var model
    @AppStorage("profileName") private var name = ""
    var body: some View {
        Button { model.profile = true } label: {
            Avatar(name: name, size: 44).charcoalButton()
        }.buttonStyle(.plain).accessibilityLabel("Profile")
    }
}

private struct Avatar: View {
    let name: String
    let size: CGFloat
    var body: some View {
        Group {
            if name.isEmpty { Image(systemName: "person.fill") }
            else { Text(String(name.prefix(1)).uppercased()) }
        }
        .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
        .foregroundStyle(Style.mint).frame(width: size, height: size)
        .background(Style.mint.opacity(0.09), in: Circle())
        .accessibilityHidden(true)
    }
}

struct ProfileView: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @AppStorage("profileName") private var name = ""
    @State private var store = Friends.shared
    @State private var draft = ""
    @State private var editing = false
    @State private var inviting = false
    @State private var busy = false
    @State private var invitation: Invitation?
    @State private var deleting = false
    @State private var leaving: Friend?
    @State private var badge: ShareBadge?
    private var clean: String { String(draft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24)) }
    private var streak: Int {
        let now = Date()
        return model.book.including(model.data.started, now: now).streak(now: now)
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Heading("Profile")
                Button("Done") { dismiss() }.foregroundStyle(Style.mint).frame(minHeight: 44)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(spacing: 18) {
                        Button { editName() } label: {
                            HStack(spacing: 14) {
                                Avatar(name: name, size: 54)
                                Text(name.isEmpty ? "Add your name" : name).font(.title3.weight(.semibold)).lineLimit(1)
                                Spacer()
                                Image(systemName: "pencil").foregroundStyle(.secondary)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("Edit name")
                        Divider()
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Current streak").font(.subheadline).foregroundStyle(.secondary)
                                Text("\(streak) " + (streak == 1 ? "day" : "days"))
                                    .font(Style.heading(36)).foregroundStyle(Style.mint)
                            }
                            Spacer()
                            Button {
                                badge = ShareBadge(kind: "Focus streak", value: "\(streak) " + (streak == 1 ? "day" : "days"), date: Date())
                            } label: {
                                Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44).charcoalButton()
                            }.buttonStyle(.plain).accessibilityLabel("Share streak").disabled(streak == 0)
                        }
                    }.plate()
                    friends
                }.padding(.bottom, 28)
            }.refreshable { await refresh() }
        }.padding(.horizontal, 20)
            .task(id: store.revision) { await refresh() }
            .onChange(of: phase) { _, value in
                if value == .active && invitation == nil { Task { await refresh() } }
            }
            .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged)) { _ in invitation = nil }
            .sheet(item: $badge) { item in BadgeSheet(badge: item).sheetStyle() }
            .sheet(item: $invitation, onDismiss: { Task { await refresh() } }) { InviteSheet(invitation: $0) }
            .alert("Display name", isPresented: $editing) {
                TextField("Your name", text: $draft)
                Button("Cancel", role: .cancel) {}
                Button(inviting ? "Continue" : "Save") {
                    name = clean
                    if inviting { invite() }
                    else if store.syncing { Task { await perform { try await store.rename(name, streak: streak) } } }
                }.disabled(clean.isEmpty || draft.trimmingCharacters(in: .whitespacesAndNewlines).count > 24)
            } message: {
                Text(inviting || store.syncing ? "Friends you invite will see this name." : "Up to 24 characters.")
            }
            .alert("Delete your iCloud profile?", isPresented: $deleting) {
                Button("Delete profile", role: .destructive) { Task { await perform { try await store.removeProfile() } } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Everyone loses access to your streak. Your name and sessions stay on this phone.") }
            .alert("Stop following?", isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } })) {
                Button("Stop following", role: .destructive) {
                    if let id = leaving?.id { Task { await perform { try await store.leave(id) } } }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("You’ll need another invitation to see their streak again.") }
    }

    private var friends: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Friends").font(Style.heading(30))
                Spacer()
                if busy { ProgressView() }
                Menu {
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await refresh() } }
                    if !store.nickname.isEmpty {
                        Button("Manage access", systemImage: "person.2") {
                            Task { await perform { invitation = try await store.invite() } }
                        }
                        Button("Delete iCloud profile", systemImage: "trash", role: .destructive) { deleting = true }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).charcoalButton()
                }.accessibilityLabel("Manage friends").disabled(busy)
            }
            ForEach(store.people) { friend in
                HStack(spacing: 12) {
                    Avatar(name: friend.name, size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(friend.name).font(.headline).lineLimit(1)
                        Text(friend.updated.formatted(.dateTime.month(.abbreviated).day()))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(friend.days) " + (friend.days == 1 ? "day" : "days")).foregroundStyle(Style.mint)
                    Menu { Button("Stop following", role: .destructive) { leaving = friend } } label: {
                        Image(systemName: "ellipsis").frame(width: 38, height: 44)
                    }.accessibilityLabel("Manage " + friend.name)
                }
                Divider()
            }
            Action("Invite a friend", "person.badge.plus") {
                if name.isEmpty { editName(forInvite: true) } else { invite() }
            }.disabled(busy)
            if let message = store.message {
                HStack {
                    Text(message).foregroundStyle(.secondary)
                    Spacer()
                    Button("Retry") { Task { await refresh() } }.foregroundStyle(Style.mint).disabled(busy)
                }.font(.footnote)
            } else {
                Text("Share your name and streak privately via iCloud. Open a friend’s invite to see theirs.")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func editName(forInvite: Bool = false) {
        draft = name
        inviting = forInvite
        editing = true
    }

    private func invite() {
        Task {
            await perform {
                try await store.save(name, streak: streak)
                invitation = try await store.invite()
            }
        }
    }

    private func refresh() async {
        await perform {
            try await store.load()
            if name.isEmpty && store.syncing { name = store.nickname }
            if store.syncing && !name.isEmpty && name != store.nickname {
                try await store.rename(name, streak: streak)
            }
        }
    }

    private func perform(_ operation: () async throws -> Void) async {
        guard !busy else { return }
        #if targetEnvironment(simulator) && DEBUG
        store.message = "Use an iPhone for live invites."
        #else
        busy = true
        defer { busy = false }
        store.message = store.inviteError
        store.inviteError = nil
        do { try await operation() }
        catch {
            if !Task.isCancelled { store.message = Friends.explain(error) }
        }
        #endif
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
