import SwiftUI
import CloudKit

struct SettingsScreen: View {
    @Environment(Model.self) var model
    @AppStorage("haptics") private var haptics = true
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Heading("Settings")
                VStack(spacing: 12) {
                    HStack {
                        RowIcon("wave.3.right")
                        Text("Your Block").font(.headline)
                        Spacer()
                        Label("Paired", systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(Style.mint)
                    }
                    Divider()
                    row("Test sticker", "wave.3.right.circle") { model.read(.check) }
                    if !model.active {
                        row("Replace sticker", "arrow.triangle.2.circlepath") { model.confirmReplace = true }
                    }
                }.plate()
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        RowIcon("square.stack.3d.up.fill")
                        Text("Spare sticker").font(.headline)
                        Spacer()
                        if model.data.spare != nil {
                            Label("Paired", systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(Style.mint)
                        }
                    }
                    Text(model.data.spare == nil ? "Keep a second sticker somewhere safe. It can end a session if you lose your Block." : "This sticker can end a session, but only your main Block can start one.")
                        .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if !model.active {
                        Divider()
                        if model.data.spare == nil {
                            row("Pair a spare", "plus.circle") { model.read(.spare) }
                        } else {
                            row("Remove spare sticker", "minus.circle") { model.confirmRemoveSpare = true }
                        }
                    }
                }.plate()
                VStack(spacing: 8) {
                    Toggle(isOn: $haptics) { Label("Haptics", systemImage: "iphone.radiowaves.left.and.right") }
                        .tint(Style.mint).frame(minHeight: 44)
                    Divider()
                    row("Help & privacy", "questionmark.circle") { model.showHelp = true }
                    if !model.active {
                        Divider()
                        row("Delete Block data", "trash") { model.confirmDelete = true }.foregroundStyle(.red)
                    }
                    #if targetEnvironment(simulator) && DEBUG
                    Button("Simulate revoked access") { model.revoke() }.font(.footnote).tint(.secondary)
                    #endif
                    Divider()
                    row("Lost your Block?", "lock.open") {
                        if model.active { model.confirmUnlock = true }
                        else { model.confirmReplace = true }
                    }
                }.plate()
            }.padding(.horizontal, 18).padding(.bottom, 30)
        }
    }
    func row(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(BlockPress())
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
                Text("Using Block").font(Style.heading(34))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44).charcoalButton()
                }.buttonStyle(BlockPress()).accessibilityLabel("Close")
            }.padding(.vertical, 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Detail("wave.3.right", "Pair one sticker", "Use an NTAG213, 215 or 216. Separate it from other tags. Hold the top back edge of your unlocked iPhone flat against it until you feel the scan.")
                    Detail("pause.fill", "Start and finish", "Open Block, tap Scan to block and touch the sticker. Put it somewhere out of reach. When you’re done, tap Scan to unblock and use the same sticker.")
                    Detail("iphone", "Having trouble?", "Move the sticker away from metal and remove thick cases. Check Screen Time access in Settings. You can test the sticker in Block’s settings without starting a session.")
                    Detail("lock.open", "Lost your Block?", "Scan a paired spare or tap Lost your Block? at the bottom of Settings, then Unblock now. Pair another sticker in Settings. You can always revoke Block’s access in iPhone Settings under Screen Time.")
                    Divider()
                    Text("Privacy").font(Style.heading(30))
                    Text("Block keeps your app choices, sticker IDs and sessions on this phone. Friends uses Cloudflare to store a display name, small profile photo, streak, expiry and friend connections. Requests show your name. Accepted friends see your photo and streak.").foregroundStyle(.secondary)
                    Text("Delete your Friends profile in Edit profile. To erase everything, end the current session and choose Delete Block data in Settings.").foregroundStyle(.secondary)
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
