import SwiftUI
import CloudKit

struct SettingsScreen: View {
    @Environment(Model.self) var model
    @State private var removingPaper = false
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
                    if model.data.block != nil {
                        row("Test sticker", "wave.3.right.circle") { model.read(.check) }
                    }
                    if !model.active {
                        row(model.data.block == nil ? "Pair sticker" : "Replace sticker", "arrow.triangle.2.circlepath") {
                            if model.data.block == nil { model.read(.pair) } else { model.confirmReplace = true }
                        }
                        Divider()
                        row(model.data.paper == nil ? "Print a paper Block" : "Replace paper Block", "printer") {
                            model.printing = true
                        }
                        if model.data.paper != nil && model.data.block != nil {
                            Divider()
                            row("Remove paper Block", "qrcode") { removingPaper = true }
                                .alert("Stop accepting the paper code?", isPresented: $removingPaper) {
                                    Button("Cancel", role: .cancel) {}
                                    Button("Remove paper", role: .destructive) { _ = model.setPaper(nil) }
                                } message: { Text("All printed copies will stop working. Your sticker will stay paired.") }
                        }
                    }
                    Divider()
                    row("Connect Mac", "laptopcomputer") { model.macPanel = true }
                    if let error = MacSync.shared.message {
                        Text(error).font(.footnote).foregroundStyle(Style.mint)
                    }
                }.plate()
                if model.data.block != nil {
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
                }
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
                        row("Delete Block data", "trash") { model.confirmDelete = true }.foregroundStyle(.red)
                    }
                    #if targetEnvironment(simulator) && DEBUG
                    Button("Simulate revoked access") { model.revoke() }.font(.footnote).tint(.secondary)
                    #endif
                    Divider()
                    row("Lost your Block?", "lock.open") {
                        if model.active {
                            if (model.data.accountability ?? []).isEmpty { model.confirmUnlock = true }
                            else { model.recovery = true }
                        } else if model.data.block == nil { model.printing = true }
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
                    Detail("qrcode", "Prefer paper?", "Choose Print a paper Block during setup or between sessions. Scan the same paper to start and stop. Replacing it invalidates every old copy.")
                    Detail("laptopcomputer", "Connect Mac", "Enter the code from Settings → Connect Mac on your Mac. Keep Block open there. If a session is out of date, reopen Block on your iPhone while online.")
                    Detail("pause.fill", "Start and finish", "Open Block, tap Scan to block and touch the sticker. Put it somewhere out of reach. When you’re done, tap Scan to unblock and use the same sticker.")
                    Detail("iphone", "Having trouble?", "Move the sticker away from metal and remove thick cases. Check Screen Time access in Settings. You can test the sticker in Block’s settings without starting a session.")
                    Detail("lock.open", "Lost your Block?", "Scan a paired spare or tap Lost your Block? at the bottom of Settings, then confirm. If you use Accountability, you can send a fresh photo or choose a private unlock. You can always revoke Block’s access in iPhone Settings under Screen Time.")
                    Divider()
                    Text("Privacy").font(Style.heading(30))
                    Text("Block keeps your app choices, sticker IDs and sessions on this phone. Friends uses Cloudflare to store a display name, small profile photo, streak, expiry and friend connections. Requests show your name. Accepted friends see your photo and streak.").foregroundStyle(.secondary)
                    Text("Mac sync shares the current mode name, session start and connection status through Cloudflare. App and site lists stay local. Disconnect under Connect Mac.").foregroundStyle(.secondary)
                    Text("Accountability sends a photo to consenting Block friends only when you confirm. Photos are available for up to 24 hours. Recipients can keep copies.").foregroundStyle(.secondary)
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
