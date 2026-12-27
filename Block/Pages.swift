import SwiftUI

struct SettingsScreen: View {
    #if DEBUG
    @AppStorage(RingPreview.key) private var fastRings = RingPreview.enabledByDefault
    #endif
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
                    #if DEBUG
                    Toggle(isOn: $fastRings) {
                        Label("10-second rings", systemImage: "timer")
                    }.tint(Style.mint).frame(minHeight: 44)
                    Divider()
                    #endif
                    row("Help & privacy", "questionmark.circle") { model.showHelp = true }
                    Divider()
                    if model.active {
                        row("Emergency unlock", "lock.open") { model.confirmUnlock = true }
                    } else {
                        row("Delete local data", "trash") { model.confirmDelete = true }.foregroundStyle(.red)
                    }
                    #if targetEnvironment(simulator) && DEBUG
                    Button("Simulate revoked access") { model.revoke() }.font(.footnote).tint(.secondary)
                    #endif
                }.plate()
                Text("Block \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                    .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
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
    @State private var manage = false
    @Environment(\.dismiss) var dismiss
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
                    Detail("lock.open", "Lost your Block?", "Scan a paired spare or tap Lost your Block? on the Home screen, then Unblock now. Pair another sticker in Settings. You can always revoke Block’s access in iPhone Settings under Screen Time.")
                    Divider()
                    Text("Privacy").font(Style.heading(30))
                    Text("Block keeps your paired sticker identifiers, Screen Time selections and session history on this iPhone. The Activity tab measures session time, not app usage. Block never writes to the sticker. Optional Friends profiles use iCloud to share a name, streak and update day. Apple may also show participant identities.").foregroundStyle(.secondary)
                    Text("To erase local data, end any active session and choose Delete local data in Block’s settings. Manage your optional iCloud profile separately.").foregroundStyle(.secondary)
                    Button("Manage iCloud profile") { manage = true }
                        .foregroundStyle(Style.mint).frame(minHeight: 44)
                        .sheet(isPresented: $manage) {
                            let now = Date()
                            FriendsView(streak: model.book.including(model.data.started, now: now).streak(now: now)).sheetStyle()
                        }
                }.padding(.bottom, 32)
            }
        }.padding(.horizontal, 22)
    }
}
