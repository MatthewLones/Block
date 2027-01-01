import SwiftUI
import CloudKit

struct SettingsScreen: View {
    @Environment(Model.self) var model
    @State private var removingPaper = false
    @State private var addingPuck = false
    @State private var puckName = ""
    @State private var renaming: Data?
    @State private var removing: PuckData.NamedPuck?
    @State private var editing = false
    @AppStorage("profileName") private var name = ""
    @State private var local = LocalProfile.shared
    #if DEBUG
    @AppStorage("previewLiveFriend") private var previewFriend = true
    @AppStorage("previewActivity20") private var preview = ActivitySample.defaultPreview
    #endif
    @AppStorage("haptics") private var haptics = true
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { model.profile = false } label: {
                    Image(systemName: "chevron.left").font(.headline).frame(width: 44, height: 44).charcoalButton()
                }.buttonStyle(PuckPress()).accessibilityLabel("Close")
                Text("Profile").font(Style.heading(36))
                Spacer()
            }.padding(.horizontal, 18).padding(.vertical, 14)
            ScrollView {
                settings
            }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button { editing = true } label: {
                HStack(spacing: 14) {
                    Avatar(name: name, size: 66, photo: local.photo)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name.isEmpty ? "Edit profile" : name).font(.title3.weight(.semibold)).lineLimit(1)
                        if let handle = Friends.shared.username {
                            Text("@" + handle).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "pencil").foregroundStyle(Style.mint)
                }.contentShape(Rectangle()).plate()
            }.buttonStyle(PuckPress()).accessibilityLabel("Edit profile")
                .sheet(isPresented: $editing) {
                    EditProfile(name: name, photo: local.source, crop: local.crop).sheetStyle()
                }
            if let handle = Friends.shared.username { FriendInvitation(handle: handle) }
            Text("Settings").font(Style.heading(28)).padding(.top, 6)
            VStack(spacing: 12) {
                row("Connect Mac", "laptopcomputer") { model.macPanel = true }
                if let error = MacSync.shared.message {
                    Text(error).font(.footnote).foregroundStyle(Style.mint)
                }
            }.plate()
            puckList
            #if DEBUG
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Activity preview", isOn: $preview).tint(Style.mint)
                Toggle("Sample friends", isOn: $previewFriend).tint(Style.mint)
            }.plate()
            #endif
            VStack(spacing: 8) {
                if !model.active {
                    row("Accountability", "person.2") { model.accountabilityPanel = true }
                    Divider()
                }
                Toggle(isOn: $haptics) { Label("Haptics", systemImage: "iphone.radiowaves.left.and.right") }
                    .tint(Style.mint).frame(minHeight: 44)
                Divider()
                row("Help & privacy", "questionmark.circle") { model.showHelp = true }
                if !model.active {
                    Divider()
                    row("Delete Puck data", "trash") { model.confirmDelete = true }.foregroundStyle(.red)
                }
                #if targetEnvironment(simulator) && DEBUG
                Button("Simulate revoked access") { model.revoke() }.font(.footnote).tint(.secondary)
                #endif
                Divider()
                row("Lost your Puck?", "lock.open") {
                    if model.active {
                        model.recovery = true
                    } else { puckName = ""; renaming = nil; addingPuck = true }
                }
            }.plate()
        }.padding(.horizontal, 18).padding(.bottom, 30)
    }

    private var puckList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("My Pucks").font(.headline)
                Spacer()
                if !model.data.pucks.isEmpty {
                    Button("Test sticker") { model.read(.check) }.font(.subheadline).foregroundStyle(Style.mint)
                }
            }.frame(minHeight: 36)
            ForEach(model.data.pucks) { puck in
                Divider()
                HStack {
                    Label(puck.name, systemImage: "wave.3.right").lineLimit(1)
                    Spacer()
                    if model.canEditModes {
                        Menu {
                            Button("Rename", systemImage: "pencil") {
                                puckName = puck.name
                                renaming = puck.id
                                addingPuck = false
                            }
                            Button("Remove", systemImage: "trash", role: .destructive) { removing = puck }
                        } label: {
                            Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 44, height: 44)
                        }.accessibilityLabel("Options for " + puck.name)
                    }
                }.frame(minHeight: 44)
            }
            if model.canEditModes {
                Divider()
                if addingPuck || renaming != nil {
                    PuckField(placeholder: renaming == nil ? "Puck name (optional)" : "Puck name", value: $puckName)
                    HStack {
                        Button("Cancel") { addingPuck = false; renaming = nil }
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(renaming == nil ? "Scan to pair" : "Save name") {
                            if let id = renaming { model.editPuck(id, name: puckName) }
                            else { model.read(.pair, name: puckName) }
                            addingPuck = false
                            renaming = nil
                        }.foregroundStyle(Style.mint)
                        .disabled(renaming != nil && puckName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }.frame(minHeight: 44)
                } else {
                    row("Add Puck", "plus.circle") { puckName = ""; addingPuck = true }.foregroundStyle(Style.mint)
                }
                Divider()
                row(model.data.paper == nil ? "Print a paper Puck" : "Replace paper Puck", "printer") { model.printing = true }
                if model.data.paper != nil {
                    Divider()
                    row("Remove paper Puck", "qrcode") { removingPaper = true }
                        .alert("Remove paper Puck?", isPresented: $removingPaper) {
                            Button("Cancel", role:.cancel) {}
                            Button("Remove paper", role:.destructive) { _ = model.setPaper(nil) }
                        } message: { Text("The printed code and all its copies will stop working.") }
                }
            }
        }.plate()
        .confirmationDialog("Remove " + (removing?.name ?? "Puck") + "?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing) { puck in
                Button("Remove Puck", role: .destructive) { model.editPuck(puck.id, name: nil) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text(model.data.pucks.count == 1 && model.data.paper == nil
                     ? "You’ll need to pair a Puck before starting another session." : "You can pair it again later.")
            }
    }

    func row(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(PuckPress())
    }
}

struct Help: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) var dismiss
    @AppStorage("streakAccount") private var previousOwner = ""
    @State private var confirmLegacy = false
    @State private var legacyError = false
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Using Puck").font(Style.heading(34))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44).charcoalButton()
                }.buttonStyle(PuckPress()).accessibilityLabel("Close")
            }.padding(.vertical, 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Detail("wave.3.right", "Pair one sticker", "Use an NTAG213, 215 or 216. Separate it from other tags. Hold the top back edge of your unlocked iPhone flat against it until you feel the scan.")
                    Detail("qrcode", "Prefer paper?", "Choose Print a paper Puck during setup or between sessions. Scan the same paper to start and stop. Replacing it invalidates every old copy.")
                    Detail("laptopcomputer", "Connect Mac", "Tap your photo, then Connect Mac. Scan the QR code shown on your Mac. Keep Puck open there. If a session is out of date, reopen Puck on your iPhone while online.")
                    Detail("pause.fill", "Start and finish", "Open Puck, tap Scan to block and touch the sticker. Put it somewhere out of reach. When you’re done, tap Scan to unblock and use the same sticker.")
                    Detail("iphone", "Having trouble?", "Move the sticker away from metal and remove thick cases. Check Screen Time access in Settings. You can test the sticker in Puck’s settings without starting a session.")
                    Detail("lock.open", "Lost your Puck?", "Scan another paired Puck or send a selfie to your emergency contacts in Messages. Their numbers sync directly to your nearby Mac during focus. You can always revoke Puck’s access in iPhone Settings under Screen Time.")
                    Divider()
                    Text("Privacy").font(Style.heading(30))
                    Text("Puck keeps your app choices, sticker IDs and sessions on this phone. Friends uses Cloudflare to store a username, display name, small profile photo, streak, expiry and friend connections. Requests show your name and username. Accepted friends see your photo and streak. Live focus status optionally shares a temporary indicator that expires within three minutes of your last update. If you turn on Share daily activity in Edit profile, they can also see the last 13 weeks of daily focus minutes. Share highlights also includes your total focus time, active days, session count, records and medals. Turn either option off and save to delete those shared stats.").foregroundStyle(.secondary)
                    Text("Mac sync shares the current mode name, session start and connection status through Cloudflare. App and site lists stay local. Disconnect under Connect Mac.").foregroundStyle(.secondary)
                    Text("During focus, selected numbers can also sync directly to your nearby paired Mac. Messages handles the photo and recipients when you tap Send. Puck never uploads them to Friends.").foregroundStyle(.secondary)
                    Text("Delete your Friends profile in Edit profile. To erase everything, end the current session and choose Delete Puck data in Settings.").foregroundStyle(.secondary)
                    Link("Privacy policy",destination:URL(string:"https://puck.mattlones.ca/privacy")!)
                    Link("Support and private reports",destination:URL(string:"mailto:matthew.cooper.lones@gmail.com")!)
                    if !previousOwner.isEmpty {
                        Button("Delete old iCloud profile", role: .destructive) { confirmLegacy = true }
                            .alert("Delete your old iCloud streak?", isPresented: $confirmLegacy) {
                                Button("Cancel", role: .cancel) {}
                                Button("Delete", role: .destructive) { Task { await deletePriorProfile() } }
                            } message: { Text("This ends access for anyone you invited in older builds.") }
                        if legacyError { Text("Check your original iCloud account and try again.").font(.footnote) }
                    }
                }.padding(.bottom, 32)
            }
        }.padding(.horizontal, 22)
    }

    // Only used when someone explicitly erases a profile from the older builds.
    private func deletePriorProfile() async {
        do {
            let container = CKContainer.default()
            guard try await container.userRecordID().recordName == previousOwner else { legacyError = true; return }
            _ = try await container.privateCloudDatabase.deleteRecordZone(withID: CKRecordZone(zoneName: "BlockStreak").zoneID)
            previousOwner = ""
        } catch let error as CKError where [.zoneNotFound, .userDeletedZone].contains(error.code) {
            previousOwner = ""
        } catch { legacyError = true }
    }
}
