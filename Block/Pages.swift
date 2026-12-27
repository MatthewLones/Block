import SwiftUI

struct Activity: View {
    @Environment(Model.self) var model
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                Heading("Activity")
                TimelineView(.periodic(from: Date(), by: 30)) { tick in
                    let today = tick.date
                    let days = (0...6).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }
                    let totals = days.map { model.data.total(on: $0, now: today) }
                    let peak = max(60, totals.max() ?? 0)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Time blocked today").font(.subheadline).foregroundStyle(.secondary)
                        Text(Session.duration(totals.last ?? 0)).font(Style.heading(40))
                            .contentTransition(.numericText())
                        HStack(spacing: 12) {
                            ForEach(days.indices, id: \.self) { i in
                                VStack(spacing: 9) {
                                    ZStack(alignment: .bottom) {
                                        Capsule().fill(.white.opacity(0.05))
                                        Capsule().fill(i == 6 ? Style.mint : .white.opacity(0.7))
                                            .frame(height: max(3, 96 * totals[i] / peak))
                                    }.frame(width: 20, height: 96)
                                    Text(days[i], format: .dateTime.weekday(.narrow)).font(.caption)
                                        .foregroundStyle(i == 6 ? Style.mint : .secondary)
                                }.frame(maxWidth: .infinity)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel("\(days[i].formatted(date: .long, time: .omitted)), \(Session.duration(totals[i]))")
                            }
                        }.padding(.top, 16)
                    }.plate()
                }
                Text("Sessions").font(Style.heading(29)).padding(.top, 10)
                if let start = model.data.started {
                    HStack {
                        Label("In progress", systemImage: "circle.fill").foregroundStyle(Style.mint)
                        Spacer()
                        Text(start, style: .timer).monospacedDigit().multilineTextAlignment(.trailing)
                    }.plate()
                }
                if model.data.history.isEmpty && !model.active {
                    Detail("clock", "No sessions yet", "Scan your Block to start. Your time here measures how long apps stay paused.")
                }
                ForEach(model.data.history) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.start.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
                            Text(item.emergency ? "Emergency unlock" : "Ended by scan")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Session.duration(item.end.timeIntervalSince(item.start))).font(.headline)
                    }
                    Divider()
                }
            }.padding(.horizontal, 18).padding(.bottom, 24)
        }
    }
}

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
                    Text("Block keeps your paired sticker identifiers, Screen Time selections and up to 500 recent sessions on this iPhone. The Activity tab measures session time, not app usage. Block sends no data to a server and never writes to the sticker.").foregroundStyle(.secondary)
                    Text("To erase your data, end any active session and choose Delete local data in Block’s settings.").foregroundStyle(.secondary)
                }.padding(.bottom, 32)
            }
        }.padding(.horizontal, 22)
    }
}
