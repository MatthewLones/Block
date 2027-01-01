import SwiftUI
import FamilyControls

@main
struct PuckApp: App {
    @State private var model = Model()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            Root().environment(model).preferredColorScheme(.dark)
                .onChange(of: phase) { _, phase in
                    if phase == .active { model.refresh() }
                }
                .onChange(of: SyncKey(active: phase == .active, count: model.data.history.count, started: model.data.started), initial: true) { old, new in
                    MacSync.shared.watch(model, visible:new.active)
                    // Don't cancel a transition when the scanner closes or the phone becomes inactive.
                    guard new.active || new.started != old.started else { return }
                    Task { await Friends.shared.publishLive(model) }
                    Task { await MacSync.shared.publish(model, transition: new.started != old.started) }
                }
                .task(id: SyncKey(active: phase == .active, count: model.data.history.count, started: model.data.started)) {
                    guard phase == .active else { return }
                    await Friends.shared.update(model)
                }
                .task(id: phase) {
                    guard phase == .active else { return }
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(20)) } catch { break }
                        await MacSync.shared.retry(model)
                        await Friends.shared.publishLive(model)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                    if phase == .active { Task { await Friends.shared.update(model) } }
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
                    Activity().tag(Page.metrics)
                    FriendsPage().tag(Page.friends)
                }.tabViewStyle(.page(indexDisplayMode: .never))
                    .animation(reduced ? nil : .smooth(duration: 0.225), value: model.page)
                PuckBar(selected: $model.page).padding(.vertical, 8)
            } else if model.step == .contacts {
                AccountabilityPanel(onboarding: true)
            } else {
                Setup(step: model.step).id(model.step)
            }
        }
        .background(Style.ink.ignoresSafeArea())
        .onOpenURL { url in
            guard url.scheme == "puckfocus", url.host == "friend",
                  url.pathComponents.count == 2, let handle = FriendID.handle(url.lastPathComponent) else { return }
            model.pendingInvite = handle
            if model.step == .ready { model.profile = false; model.page = .friends }
        }
        .onChange(of: model.step) { _, step in
            if step == .ready && model.pendingInvite != nil { model.page = .friends }
        }
        .allowsHitTesting(!model.profile)
        .accessibilityHidden(model.profile)
        .overlay {
            if model.profile {
                ProfileDrawer()
                    .transition(reduced ? .opacity : .move(edge: .trailing))
            }
        }
        #if DEBUG
        .modifier(SetupReplay())
        #endif
        .animation(reduced ? nil : .snappy(duration: 0.3), value: model.profile)
        .animation(reduced ? nil : .smooth(duration: 0.25), value: model.step)
        .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: model.scanPulse) { _, _ in haptics }
        .sensoryFeedback(.success, trigger: model.feedback) { _, _ in haptics }
        .sheet(isPresented: $model.choosingMode) { ModeSwitcher().sheetStyle() }
        .sheet(isPresented: $model.printing, onDismiss: {
            if model.offerAfterPrint { model.offerAfterPrint = false; model.offerMac = true }
        }) { PaperPanel().sheetStyle() }
        .fullScreenCover(isPresented: $model.scanningPaper) { ScanPaper() }
        .sheet(isPresented: $model.macPanel) { MacPanel().sheetStyle() }
        .sheet(isPresented: $model.accountabilityPanel) { AccountabilityPanel().sheetStyle() }
        .sheet(isPresented: $model.recovery) { RecoveryPanel().sheetStyle() }
        .fullScreenCover(isPresented: $model.picking) { PickerSheet().preferredColorScheme(.dark) }
        .sheet(isPresented: $model.showHelp) { Help().sheetStyle() }
        .alert("Puck", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") { model.message = nil }
        } message: { Text(model.message ?? "") }
        .fullScreenCover(isPresented: $model.offerMac) {
            MacPanel(onboarding: true).preferredColorScheme(.dark)
        }
        .alert("Delete Puck data?", isPresented: $model.confirmDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete data", role: .destructive) {
                haptics = true
                Task {
                    if await MacSync.shared.disconnect(), await Friends.shared.erase() { model.deleteData() }
                    else { model.message = "Connect to the internet to delete your Friends profile and local data." }
                }
            }
        } message: { Text("Disconnect your Mac and erase your keys, selections, history and Friends profile, including all friendships?") }
        #if targetEnvironment(simulator) && DEBUG
        .alert("Simulate a scan", isPresented: Binding(get: { model.scan != nil }, set: { _ in })) {
            Button("Sticker A") { model.message = model.finish(.read(Data([1,2,3,4,5,6,7]))) ?? model.message }
            Button("Sticker B") { model.message = model.finish(.read(Data([8,2,3,4,5,6,7]))) ?? model.message }
            Button("Cancel", role: .cancel) { _ = model.finish(.cancelled) }
        }
        #endif
    }
}

#if DEBUG
// Keep the walkthrough out of persistent onboarding and session state. Inactive
// is also used for system prompts, so only a real background trip rearms it.
struct SetupWalkthrough {
    private var entering = true
    var step: Model.Step?

    mutating func scene(_ phase: ScenePhase, configured: Bool, busy: Bool) {
        if phase == .background { entering = true }
        guard phase == .active, entering else { return }
        entering = false
        step = configured && !busy ? .welcome : nil
    }

    mutating func advance() {
        switch step {
        case .welcome: step = .permission
        case .permission: step = .apps
        case .apps: step = .contacts
        case .contacts: step = .pair
        default: step = nil
        }
    }
}

private struct SetupReplay: ViewModifier {
    @Environment(Model.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var walkthrough = SetupWalkthrough()
    private var eligible: Bool { model.step == .ready && !model.active }
    private var showing: Bool { eligible && walkthrough.step != nil }

    func body(content: Content) -> some View {
        content.allowsHitTesting(!showing).accessibilityHidden(showing)
            .overlay {
                if let step = walkthrough.step, eligible {
                    Group {
                        if step == .contacts {
                            AccountabilityPanel(onboarding: true, advance: { walkthrough.advance() })
                        } else {
                            Setup(step: step, advance: {
                                walkthrough.advance()
                                if step == .pair { model.offerMac = true }
                            }, skip: { walkthrough.step = nil })
                        }
                    }
                        .background(Style.ink.ignoresSafeArea())
                        .id(step).transition(.opacity)
                }
            }
            .animation(reduced ? nil : .easeInOut(duration: 0.2), value: walkthrough.step)
            .onChange(of: model.pendingInvite) { _, invite in
                if invite != nil { walkthrough.step = nil }
            }
            .onChange(of: eligible) { _, ready in
                if !ready { walkthrough.step = nil }
            }
            .onChange(of: phase, initial: true) { _, next in
                let args = ProcessInfo.processInfo.arguments
                guard !args.contains("-uiTest") || args.contains("-replaySetup") else { return }
                // Screen Time may still be resolving at launch. Arm from saved
                // setup, then wait for actual authorization before displaying.
                let configured = model.data.welcomed && model.data.hasKey && model.data.count > 0
                    && RecoveryContact.validList(model.data.recoveryContacts ?? [])
                walkthrough.scene(next, configured: configured, busy: model.offerMac || model.active || model.scan != nil || model.working)
            }
    }
}
#endif

struct SetupProgress: View {
    let step: Model.Step
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<Model.Step.ready.rawValue, id: \.self) { i in
                Capsule().fill(i <= step.rawValue ? Style.mint : .white.opacity(0.16))
                    .frame(width: i == step.rawValue ? 28 : 10, height: 5)
            }
        }.accessibilityElement().accessibilityLabel("Step \(step.rawValue + 1) of \(Model.Step.ready.rawValue)")
    }
}

struct Setup: View {
    var step: Model.Step
    var advance: (() -> Void)?
    var skip: (() -> Void)?
    @State private var reviewingApps = false
    @State private var puckName = ""
    @Environment(Model.self) private var model
    @Environment(\.openURL) private var openURL

    private var title: String {
        switch step {
        case .welcome: "Meet Puck."
        case .permission: "Screen Time"
        case .apps: "Pick your apps"
        default: advance == nil ? "Pair your Puck" : "You’re ready."
        }
    }
    private var copy: String {
        if step == .permission && model.allowed { return "Screen Time access is on. Puck can pause the apps you choose on this iPhone." }
        if advance != nil {
            switch step {
            case .permission: return "Screen Time access is on. Puck can pause the apps you choose on this iPhone."
            case .apps: return "Try choosing apps for \(model.data.mode). Your saved selection stays the same during this walkthrough."
            case .pair: return model.data.pucks.isEmpty ? "Your paper Puck is ready. Scan it to start and end a session." : "Your Puck is paired. Scan it to start and end a session."
            default: break
            }
        }
        return switch step {
        case .welcome: "Scan a Puck to pause distracting apps. Puck syncs with your Mac to pause selected apps and websites without closing your tabs."
        case .permission: "Allow Puck to pause the apps you choose on this iPhone. Your choices stay private."
        case .apps: "Start with one app you often open out of habit. You can change your list between sessions."
        default: "Scan an NFC sticker or print a paper Puck to use instead."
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
                        SetupProgress(step: step)
                        Spacer()
                        if let skip {
                            Button(action: skip) {
                                Image(systemName: "xmark").font(.subheadline.weight(.medium))
                                    .frame(width: 44, height: 44).charcoalButton()
                            }.buttonStyle(PuckPress()).accessibilityLabel("Skip walkthrough")
                        } else {
                            helpButton
                        }
                    }.padding(.top, 10)
                    Spacer(minLength: 8)

                    PuckFace(size: min(geo.size.width - 40, geo.size.height * 0.425, 340), symbol: symbol)
                    Spacer(minLength: 22)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(title).font(Style.heading(48)).tracking(-1.4).accessibilityAddTraits(.isHeader)
                        Text(copy).font(.title3).foregroundStyle(.secondary).lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 32)
                    Group {
                        if let advance {
                            reviewActions(advance)
                        } else {
                            switch step {
                            case .welcome: Action("Get started", "arrow.right") { model.begin() }
                            case .permission:
                                if model.allowed {
                                    Action("Continue", "checkmark") { model.keepPermission() }
                                } else {
                                    Action("Allow Screen Time", "hourglass") { Task { await model.requestAccess() } }
                                }
                                if model.active {
                                    Button("Emergency unlock") { model.recovery = true }
                                        .buttonStyle(.plain).frame(minHeight: 44)
                                }
                                if !model.allowed { Button("Open Settings") {
                                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                                }.buttonStyle(.plain).frame(minHeight: 48)
                                }
                            case .apps:
                                Action("Choose apps", "square.grid.2x2") { model.picking = true }
                                if model.data.count > 0 {
                                    Button("Keep my selection") { model.keepSelection() }.buttonStyle(.plain).frame(minHeight: 46)
                                }
                            default:
                                PuckField(placeholder: "Puck name (optional)", value: $puckName).padding(.bottom, 12)
                                Action("Scan to pair", "wave.3.right") { model.read(.pair, name: puckName) }
                                Action("Print a paper Puck", "printer", light: false) { model.printing = true }.padding(.top,10)
                                Button("Change app selection") { model.picking = true }
                                    .buttonStyle(.plain).frame(minHeight: 48)
                            }
                        }
                    }.disabled(model.working || model.scan != nil)
                    if step == .welcome || step == .apps {
                        Text(step == .welcome ? "Use a sticker or a printer." : "Nothing is blocked during setup.")
                            .font(.footnote).foregroundStyle(.secondary).padding(.top, 16)
                    }
                }.padding(.horizontal, 24).padding(.bottom, 20)
                    .frame(minHeight: geo.size.height)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }

    private var helpButton: some View {
        Button { model.showHelp = true } label: {
            Image(systemName: "questionmark").font(.headline)
                .frame(width: 44, height: 44).charcoalButton()
        }.buttonStyle(PuckPress()).accessibilityLabel("Help")
    }

    @ViewBuilder private func reviewActions(_ advance: @escaping () -> Void) -> some View {
        switch step {
        case .welcome: Action("Get started", "arrow.right", action: advance)
        case .permission: Action("Continue", "checkmark", action: advance)
        case .apps:
            Action("Choose apps", "square.grid.2x2") { reviewingApps = true }
                .fullScreenCover(isPresented: $reviewingApps) {
                    PickerSheet(previewDone: advance).preferredColorScheme(.dark)
                }
            Button("Keep my selection", action: advance).buttonStyle(.plain).frame(minHeight: 48)
        default:
            Action("Finish", "checkmark", action: advance)
            if !model.data.pucks.isEmpty {
                Button("Test sticker") { model.read(.check) }.buttonStyle(.plain).frame(minHeight: 48)
            }
        }
    }
}

private struct SessionBadge: View {
    let session: Session
    static func duration(_ elapsed: TimeInterval) -> String {
        let seconds = max(1, Int(elapsed))
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m" }
        let remainder = minutes % 60
        return "\(minutes / 60)h" + (remainder == 0 ? "" : " \(remainder)m")
    }
    var body: some View {
        Label("Pucked for " + Self.duration(session.end.timeIntervalSince(session.start)),systemImage:"checkmark.seal.fill")
            .font(.system(.headline,design:.rounded)).monospacedDigit().foregroundStyle(Style.mint)
            .padding(.horizontal,18).padding(.vertical,11)
            .background(Style.mint.opacity(0.1),in:Capsule())
            .overlay(Capsule().stroke(Style.mint.opacity(0.22)))
            .accessibilityIdentifier("session.duration")
    }
}

struct Home: View {
    @State private var badge:Session?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(Model.self) private var model
    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    HStack { Heading("Puck"); ProfileButton().padding(.top, 10) }
                    Spacer(minLength: 6)
                    Button { model.replayTurn() } label: {
                        PuckFace(start: model.data.started, home: true,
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
                    if let badge, !model.active {
                        SessionBadge(session:badge).transition(reduced ? .opacity : .scale(scale:0.85).combined(with:.opacity))
                    }
                    Spacer(minLength: 24)
                    ModeButton(summary: true).padding(.bottom, 12)
                    HStack(spacing: 10) {
                        Action(model.active ? "Scan to unblock" : "Scan to block", model.data.pucks.isEmpty ? "qrcode.viewfinder" : "wave.3.right") {
                            if model.data.pucks.isEmpty { model.scanningPaper = true }
                            else { model.read(model.active ? .stop : .start) }
                        }
                        if !model.data.pucks.isEmpty && model.data.paper != nil {
                            Button { model.scanningPaper = true } label: {
                                Image(systemName:"qrcode.viewfinder").font(.title2).frame(width:56,height:56).charcoalButton()
                            }.buttonStyle(PuckPress()).accessibilityLabel("Scan paper")
                        }
                    }.disabled(model.scan != nil)

                }.padding(.horizontal, 18).padding(.bottom, 16).frame(minHeight: geo.size.height)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .task(id:model.completedScan?.id) {
            badge = nil
            guard let session = model.completedScan else { return }
            defer { model.clearBadge(session.id) }
            do {
                try await Task.sleep(for:.milliseconds(950))
                guard !model.active else { return }
                withAnimation(reduced ? .easeIn : .spring(response:0.38,dampingFraction:0.73)) { badge = session }
                try await Task.sleep(for:.seconds(4))
                withAnimation(.easeOut(duration:0.28)) { badge = nil }
            } catch { return }
        }
    }
}
