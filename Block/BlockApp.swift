import SwiftUI
import FamilyControls
import CloudKit

@main
struct BlockApp: App {
    @UIApplicationDelegateAdaptor(BlockDelegate.self) private var delegate
    @State private var model = Model()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            Root().environment(model).preferredColorScheme(.dark)
                .onChange(of: phase) { _, phase in
                    if phase == .active { model.refresh() }
                }
                .task(id: SyncKey(active: phase == .active, count: model.data.history.count, started: model.data.started)) {
                    guard phase == .active else { return }
                    await Friends.shared.update(model)
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                    if phase == .active { Task { await Friends.shared.update(model) } }
                }
                .onChange(of: Friends.shared.present && model.step == .ready, initial: true) { _, present in
                    if present {
                        Friends.shared.present = false
                        model.profile = true
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged)) { _ in
                    Friends.shared.accountChanged()
                }
        }
    }
}

private struct SyncKey: Equatable {
    let active: Bool
    let count: Int
    let started: Date?
}

struct Root: View {
    @Environment(Model.self) var model
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("haptics") private var haptics = true

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            #if targetEnvironment(simulator) && DEBUG
            Text("Simulator · Sample apps and tags").font(.caption2).foregroundStyle(.secondary)
            #endif
            if model.step == .ready {
                TabView(selection: $model.page) {
                    Home().tag(Page.home)
                    Apps().tag(Page.apps)
                    Activity().tag(Page.activity)
                    SettingsScreen().tag(Page.settings)
                }.tabViewStyle(.page(indexDisplayMode: .never))
                    .animation(reduced ? nil : .smooth(duration: 0.225), value: model.page)
                BlockBar(selected: $model.page).padding(.vertical, 8)
            } else {
                Setup(step: model.step).id(model.step)
            }
        }
        .background(Style.ink.ignoresSafeArea())
        .animation(reduced ? nil : .smooth(duration: 0.25), value: model.step)
        .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: model.scanPulse) { _, _ in haptics }
        .sensoryFeedback(.success, trigger: model.feedback) { _, _ in haptics }
        .sheet(isPresented: $model.creatingMode) { PickerSheet(creating: true).sheetStyle() }
        .sheet(isPresented: $model.profile) { ProfileView().sheetStyle() }
        .sheet(isPresented: $model.picking) { PickerSheet().sheetStyle() }
        .sheet(isPresented: $model.showHelp) { Help().sheetStyle() }
        .alert("Block", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") { model.message = nil }
        } message: { Text(model.message ?? "") }
        .alert("End without your Block?", isPresented: $model.confirmUnlock) {
            Button("Keep blocking", role: .cancel) {}
            Button("Unblock now", role: .destructive) { model.end(emergency: true) }
        } message: { Text("This ends the session immediately. Your sticker will stay paired.") }
        .alert("Replace your Block?", isPresented: $model.confirmReplace) {
            Button("Cancel", role: .cancel) {}
            Button("Scan new sticker") { model.read(.replace) }
        } message: { Text("The old sticker will stop working with this iPhone only after the new one scans successfully.") }
        .alert("Remove your spare?", isPresented: $model.confirmRemoveSpare) {
            Button("Cancel", role: .cancel) {}
            Button("Remove spare", role: .destructive) { model.removeSpare() }
        } message: { Text("Your main Block will stay paired.") }
        .alert("Delete Block data?", isPresented: $model.confirmDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete data", role: .destructive) {
                haptics = true
                model.deleteData()
            }
        } message: { Text("Erase your pairing, selection and history on this iPhone. This stops profile updates. Delete your iCloud profile separately in Profile → Friends.") }
        #if targetEnvironment(simulator) && DEBUG
        .alert("Simulate a scan", isPresented: Binding(get: { model.scan != nil }, set: { _ in })) {
            Button("Sticker A") { model.message = model.finish(.read(Data([1,2,3,4,5,6,7]))) ?? model.message }
            Button("Sticker B") { model.message = model.finish(.read(Data([8,2,3,4,5,6,7]))) ?? model.message }
            Button("Cancel", role: .cancel) { _ = model.finish(.cancelled) }
        }
        #endif
    }
}

struct Setup: View {
    var step: Model.Step
    @Environment(Model.self) private var model
    @Environment(\.openURL) private var openURL

    private var title: String {
        switch step {
        case .welcome: "Meet Block."
        case .permission: "Screen Time"
        case .apps: "Pick your apps"
        default: "Pair your Block"
        }
    }
    private var copy: String {
        switch step {
        case .welcome: "Scan a sticker to pause distracting apps. Leave it somewhere you’ll have to walk back to."
        case .permission: "Allow Block to pause the apps you choose on this iPhone. Your choices stay private."
        case .apps: "Start with one app you often open out of habit. You can change your list between sessions."
        default: "Separate one NFC sticker from the sheet. Tap below, then hold the top of your iPhone against it."
        }
    }
    private var symbol: String? {
        switch step {
        case .permission: "hourglass"
        case .apps: "square.grid.2x2.fill"
        case .pair: "wave.3.right"
        default: nil
        }
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    HStack {
                        HStack(spacing: 5) {
                            ForEach(0..<4, id: \.self) { i in
                                Capsule().fill(i <= step.rawValue ? Style.mint : .white.opacity(0.16))
                                    .frame(width: i == step.rawValue ? 28 : 10, height: 5)
                            }
                        }.accessibilityElement().accessibilityLabel("Step \(step.rawValue + 1) of 4")
                        Spacer()
                        Button { model.showHelp = true } label: {
                            Image(systemName: "questionmark").font(.headline)
                                .frame(width: 44, height: 44).charcoalButton()
                        }.buttonStyle(BlockPress()).accessibilityLabel("Help")
                    }.padding(.top, 10)
                    Spacer(minLength: 8)
                    BlockFace(size: min(geo.size.width - 40, geo.size.height * 0.425, 340), symbol: symbol)
                    Spacer(minLength: 22)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(title).font(Style.heading(48)).tracking(-1.4).accessibilityAddTraits(.isHeader)
                        Text(copy).font(.title3).foregroundStyle(.secondary).lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 32)
                    Group {
                        switch step {
                        case .welcome: Action("Get started", "arrow.right") { model.begin() }
                        case .permission:
                            Action("Allow Screen Time", "hourglass") { Task { await model.requestAccess() } }
                            if model.active {
                                Button("Emergency unlock") { model.confirmUnlock = true }
                                    .buttonStyle(.plain).frame(minHeight: 44)
                            }
                            Button("Open Settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                            }.buttonStyle(.plain).frame(minHeight: 48)
                        case .apps: Action("Choose apps", "square.grid.2x2") { model.picking = true }
                        default:
                            Action("Scan to pair", "wave.3.right") { model.read(.pair) }
                            Button("Change app selection") { model.picking = true }
                                .buttonStyle(.plain).frame(minHeight: 48)
                        }
                    }.disabled(model.working || model.scan != nil)
                    if step == .welcome || step == .apps {
                        Text(step == .welcome ? "You’ll need one NFC sticker." : "Nothing is blocked during setup.")
                            .font(.footnote).foregroundStyle(.secondary).padding(.top, 16)
                    }
                }.padding(.horizontal, 24).padding(.bottom, 20)
                    .frame(minHeight: geo.size.height)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }
}

struct Home: View {
    @Environment(Model.self) private var model
    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    HStack {
                        Heading("Block")
                        ProfileButton()
                    }
                    Spacer(minLength: 6)
                    Button { model.replayTurn() } label: {
                        BlockFace(start: model.data.started, home: true,
                                  size: min(geo.size.width - 48, 306, geo.size.height * 0.4))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(model.active ? "Replay lock animation" : "Replay unlock animation")
                    .accessibilityHint("Leaves the session unchanged")
                    if let start = model.data.started {
                        Spacer(minLength: 12)
                        Text("Apps paused").font(.headline).foregroundStyle(Style.mint)
                        Text(start, style: .timer).monospacedDigit().font(.system(size: 46, weight: .medium, design: .rounded))
                            .multilineTextAlignment(.center).accessibilityIdentifier("clock")
                    }
                    Spacer(minLength: 24)
                    HStack(spacing: 10) {
                        ModeMenu()
                        Button { model.page = .apps } label: {
                            HStack(spacing: 6) {
                                Spacer(minLength: 0)
                                Text(model.data.summary).lineLimit(2).minimumScaleFactor(0.78)
                                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                            }.font(.subheadline.weight(.medium)).padding(.horizontal, 14)
                                .frame(minHeight: 52).charcoalButton()
                        }.buttonStyle(BlockPress())
                    }.padding(.bottom, 12)
                    Action(model.active ? "Scan to unblock" : "Scan to block", "wave.3.right") {
                        model.read(model.active ? .stop : .start)
                    }.disabled(model.scan != nil)
                    if model.active {
                        Button("Lost your Block?") { model.confirmUnlock = true }
                            .buttonStyle(.plain).font(.subheadline).foregroundStyle(.secondary).frame(minHeight: 46)
                    }
                }.padding(.horizontal, 18).padding(.bottom, 16).frame(minHeight: geo.size.height)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }
}
