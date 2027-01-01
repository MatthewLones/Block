import SwiftUI
import PhotosUI
import CoreHaptics

@MainActor @Observable final class LocalProfile {
    static let shared = LocalProfile()
    private let file = URL.applicationSupportDirectory.appending(path: "portrait-v2.json")
    private let legacy = URL.applicationSupportDirectory.appending(path: "portrait.jpg")
    private struct Portrait: Codable {
        let source: Data
        let square: Data
        let crop: Crop
    }
    private(set) var photo: UIImage?
    private(set) var source: UIImage?
    private(set) var crop = Crop()
    private(set) var thumbnail: Data?

    private init() {
        if let data = try? Data(contentsOf: file),
           let value = try? JSONDecoder().decode(Portrait.self, from: data) {
            crop = value.crop
            source = UIImage(data: value.source)
            photo = UIImage(data: value.square)
        } else {
            source = UIImage(contentsOfFile: legacy.path)
            photo = source
        }
        thumbnail = smallImage()
    }

    private func smallImage() -> Data? {
        guard let photo else { return nil }
        let renderer = ImageRenderer(content: Image(uiImage: photo).resizable().scaledToFill()
            .frame(width: 144, height: 144).clipped())
        renderer.scale = 1
        guard let data = renderer.uiImage?.jpegData(compressionQuality: 0.72), data.count <= 32000 else { return nil }
        return data
    }

    func reset() {
        try? save(nil, crop: Crop())
        try? FileManager.default.removeItem(at: URL.applicationSupportDirectory.appending(path: "friends.json"))
        for key in ["cardID","liveSharing","profileName"] { UserDefaults.standard.removeObject(forKey: key) }
    }

    func save(_ image: UIImage?, crop: Crop) throws {
        if let image {
            let renderer = ImageRenderer(content: CropImage(image: image, crop: crop, side: 400))
            renderer.scale = 1
            guard let square = renderer.uiImage?.jpegData(compressionQuality: 0.91),
                  let original = image.jpegData(compressionQuality: 0.9) else { throw CocoaError(.fileWriteUnknown) }
            let value = Portrait(source: original, square: square, crop: crop)
            try JSONEncoder().encode(value).write(to: file, options: [.atomic,.completeFileProtection])
            photo = UIImage(data: square)
        } else {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            photo = nil
        }
        try? FileManager.default.removeItem(at: legacy)
        self.crop = crop
        source = image
        thumbnail = smallImage()
    }
}

struct ProfileButton: View {
    @Environment(Model.self) private var model
    @AppStorage("profileName") private var name = ""
    var body: some View {
        Button { model.profile = true } label: {
            Avatar(name: name, size: 44, photo: LocalProfile.shared.photo).charcoalButton()
        }.buttonStyle(PuckPress()).accessibilityLabel("Profile")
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

struct ProfileDrawer: View {
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduced
    @GestureState private var offset: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            SettingsScreen()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Style.ink.ignoresSafeArea())
                .shadow(color: .black.opacity(0.35), radius: 12, x: -4)
                .offset(x: reduced ? 0 : offset)
                .animation(reduced ? nil : .snappy(duration: 0.18), value: offset == 0)
                .simultaneousGesture(DragGesture(minimumDistance: 12)
                    .updating($offset) { value, state, _ in
                        guard value.startLocation.x <= 48, value.translation.width > abs(value.translation.height) else { return }
                        state = max(0, value.translation.width)
                    }
                    .onEnded { value in
                        guard value.startLocation.x <= 48, value.translation.width > abs(value.translation.height) else { return }
                        if value.translation.width > width * 0.34 || value.predictedEndTranslation.width > width * 0.60 {
                            model.profile = false
                        }
                    })
                .accessibilityAction(.escape) { model.profile = false }
        }
    }
}

private let liveRed = Color(red: 1, green: 0.30, blue: 0.33)

private struct LiveDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var glowing = false
    var body: some View {
        Circle().fill(liveRed).frame(width: 11, height: 11)
            .padding(2.5).background(Style.ink, in: Circle())
            .shadow(color: liveRed.opacity(glowing ? 0.62 : 0.25), radius: glowing ? 6 : 2)
            .animation(reduced ? nil : .easeInOut(duration: 1.45).repeatForever(), value: glowing)
            .onAppear { glowing = true }.accessibilityHidden(true)
    }
}

struct FriendsPage: View {
    @Environment(Model.self) private var model
    @Environment(\.scenePhase) private var phase
    @AppStorage("profileName") private var name = ""
    @State private var store = Friends.shared
    @State private var adding = false
    @AppStorage("haptics") private var haptics = true
    @State private var selected: String?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var friendTap = 0
    @State private var removal: Friend?
    @State private var safety: Friend?
    @State private var reported = false
    @State private var invite = ""
    @State private var now = Date()
    #if DEBUG
    @AppStorage("previewLiveFriend") private var previewFriend = true
    private static let previews: [Friend] = {
        let names = ["Maya", "Noah", "Aria", "Theo", "Jules", "Remy", "Eli", "Zoe", "Kai", "Lina"]
        let streaks = [8, 12, 2, 31, 4, 16, 6, 21, 1, 9]
        return names.enumerated().map { index, name in
            let days = streaks[index]
            let activity = FocusActivity.sample(days: days)
            let seconds = activity.minutes.reduce(0, +) * 60
            let stats = FriendStats(seconds: seconds + days * 28000, days: activity.activeDays + days * 3,
                                    sessions: 145 + days * 5, longest: 5800 + days * 220,
                                    bestWeek: 75000 + days * 1200, streak: 9 + days)
            return Friend(code:"preview-" + String(index), name:name, status:"friend", days:days,
                          photo:nil, activity:activity, stats:stats,
                          liveUntil:[0, 2, 5, 8].contains(index) ? .distantFuture : nil)
        }
    }()
    #endif
    private var friends: [Friend] {
        var rows = store.people.filter { $0.status == "friend" }
        #if DEBUG
        if previewFriend && !ProcessInfo.processInfo.arguments.contains("-uiTest") {
            rows.append(contentsOf: Self.previews)
        }
        #endif
        return rows.filter(live) + rows.filter { !live($0) }
    }
    private func live(_ friend: Friend) -> Bool { (friend.liveUntil ?? .distantPast) > now }
    private var requests: [Friend] { store.people.filter { $0.status != "friend" } }
    private var current: Friend? { friends.first { $0.id == selected } ?? friends.first }
    private var visible: Bool { model.page == .friends && phase == .active }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                Heading("Friends")
                people(current: current?.id)
                if let error = store.message { Text(error).font(.footnote).foregroundStyle(Style.mint) }
                if !requests.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Requests").font(Style.heading(26))
                        ForEach(requests) { person in request(person) }
                    }
                }
                if let friend = current {
                    details(friend).id(friend.id)
                        .transition(reduced ? .opacity : .scale(scale:0.98, anchor:.top).combined(with:.opacity))
                } else if requests.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "person.2.fill").font(.largeTitle).foregroundStyle(Style.mint)
                        Text("Focus together").font(Style.heading(30))
                        Text("Add a friend to see their streak and shared activity.").multilineTextAlignment(.center)
                            .font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.top, 64)
                }
            }.padding(.horizontal, 18).padding(.bottom, 30)
        }.refreshable { await store.refresh(model) }
        .onChange(of: model.pendingInvite, initial: true) { _, handle in
            guard let handle else { return }
            store.message = nil
            invite = "@" + handle
            model.pendingInvite = nil
            adding = true
        }
        .sensoryFeedback(.selection, trigger:friendTap) { _,_ in haptics }
        .sheet(isPresented: $adding) { AddFriend(name: name, code: invite).id(invite).sheetStyle() }
        .confirmationDialog("Block this person?", isPresented: Binding(get:{ safety != nil },set:{ if !$0 { safety = nil } }),
                            titleVisibility:.visible, presenting:safety) { person in
            Button("Block",role:.destructive) {
                Task { if await store.change("block",code:person.code) { selected = nil } }
            }
            Button("Report and block",role:.destructive) {
                Task { if await store.change("report",code:person.code) { selected = nil; reported = true } }
            }
            Button("Cancel",role:.cancel) {}
        } message: { _ in
            Text("Blocking permanently ends this connection and stops new requests between these profiles. Reporting also sends both profile IDs to Puck for review.")
        }
        .alert("Report received",isPresented:$reported) {
            Button("Done",role:.cancel) {}
        } message: { Text("For more details, contact matthew.cooper.lones@gmail.com.") }
        .confirmationDialog("Remove " + (removal?.name ?? "friend") + "?",
            isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
            titleVisibility: .visible, presenting: removal) { person in
                Button("Remove friend", role: .destructive) {
                    Task { if await store.change("remove", code: person.code) { selected = nil } }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in Text("You’ll stop seeing each other’s activity.") }
        .task(id: visible) {
            guard visible else { return }
            while !Task.isCancelled {
                now = Date()
                await store.refresh(model)
                now = Date()
                do { try await Task.sleep(for: .seconds(15)) } catch { break }
            }
        }
    }

    private func people(current: String?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                store.message = nil
                invite = ""
                adding = true
            } label: {
                VStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .frame(width: 52, height: 52)
                        .background(Style.mint.opacity(0.12), in: Circle())
                        .overlay(Circle().strokeBorder(Style.mint.opacity(0.35)))
                        .padding(4)
                    Text("Add").font(.caption.weight(.medium))
                }.frame(width: 68).foregroundStyle(Style.mint).contentShape(Rectangle())
            }.buttonStyle(PuckPress()).accessibilityLabel("Add a new friend")
                .sensoryFeedback(.impact(weight: .medium, intensity: 0.8), trigger: adding) { _, open in haptics && open }
            if !friends.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(friends) { friend in
                            Button {
                                guard current != friend.id else { return }
                                friendTap += 1
                                withAnimation(reduced ? nil : .spring(response:0.28,dampingFraction:0.78)) {
                                    selected = friend.id
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    Avatar(name: friend.name, size: 52, photo: friend.image).padding(4)
                                        .overlay(Circle().strokeBorder(friend.id == current ? Style.mint : .clear, lineWidth: 2))
                                        .scaleEffect(friend.id == current ? 1 : 0.93)
                                        .overlay(alignment: .bottomLeading) {
                                            if live(friend) { LiveDot().padding(2) }
                                        }
                                    Text(friend.name).lineLimit(1).font(.caption)
                                        .foregroundStyle(friend.id == current ? Style.mint : Color.secondary)
                                }.frame(width: 68)
                            }.buttonStyle(PuckPress()).accessibilityLabel(friend.username.map { "@" + $0 } ?? friend.name)
                                .accessibilityValue(live(friend) ? "On Puck" : "")
                                .accessibilityAddTraits(friend.id == current ? .isSelected : [])
                        }
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func details(_ friend: Friend) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(friend.name).font(Style.heading(29)).lineLimit(1).minimumScaleFactor(0.7)
                    HStack(spacing: 6) {
                        if live(friend) {
                            HStack(spacing:4) {
                                Circle().fill(liveRed).frame(width:7,height:7)
                                Text("On Puck").foregroundStyle(liveRed)
                            }.fixedSize()
                        }
                        if let username = friend.username { Text("@" + username) }
                        if friend.code.hasPrefix("preview-") { Text("Preview") }
                    }.font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                StreakPill(days: friend.days, compact: true)
                if !friend.code.hasPrefix("preview-") {
                Menu {
                    Button("Block or report", systemImage:"hand.raised") { safety = friend }
                    Button("Remove friend", systemImage: "person.fill.xmark", role: .destructive) { removal = friend }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 38, height: 44)
                        .contentShape(Rectangle())
                }.accessibilityLabel("Friend options")
                }
            }
            if let activity = friend.activity, (1...91).contains(activity.minutes.count) {
                FriendActivity(activity: activity)
                if let stats = friend.stats { FriendHighlights(stats: stats) }
            } else {
                Label("Activity is private", systemImage: "lock.fill").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func request(_ person: Friend) -> some View {
        let incoming = person.status == "received"
        return VStack(spacing: 16) {
            HStack(spacing: 12) {
                Avatar(name: person.name, size: 48, photo: person.image)
                VStack(alignment: .leading, spacing: 3) {
                    Text(person.name).font(.headline).lineLimit(1)
                    Text(person.username.map { "@" + $0 } ?? "#" + FriendID.short(person.code))
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if incoming {
                    Button { safety = person } label: {
                        Image(systemName:"ellipsis").frame(width:44,height:44)
                    }.accessibilityLabel("Block or report").disabled(store.busy)
                }
                if !incoming { Text("Sent").font(.caption).foregroundStyle(.secondary) }
            }
            HStack(spacing: 10) {
                if incoming {
                    Button {
                        Task {
                            if await store.change("accept", code: person.code) {
                                selected = person.id
                                FriendFeedback.play(.accept)
                            }
                        }
                    } label: {
                        Text("Accept").foregroundStyle(Style.ink).frame(maxWidth: .infinity, minHeight: 46)
                            .background(Style.mint, in: Capsule())
                    }
                }
                Button { Task { if await store.change("remove", code: person.code) { FriendFeedback.play(.decline) } } } label: {
                    Text(incoming ? "Decline" : "Cancel request").frame(maxWidth: .infinity, minHeight: 46).puckGlass()
                }
            }.font(.subheadline.weight(.semibold)).buttonStyle(PuckPress()).disabled(store.busy)
        }.plate()
    }
}

private struct AddFriend: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("profileName") private var saved = ""
    @State private var store = Friends.shared
    @State var name: String
    @State var code: String
    @State private var copied = false
    @State private var desired = ""
    private var handle: String? { FriendID.handle(desired) }
    private var target: String { code.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSend: Bool {
        if let old = FriendID.legacy(target) { return old != store.code }
        guard let user = FriendID.handle(target) else { return false }
        return user != store.username
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PanelHeader(title: "Add friend", simple: true) { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if store.code != nil, let handle = store.username {
                        HStack(spacing: 10) {
                            PuckField(placeholder: "@username", value: $code)
                                .textInputAutocapitalization(.never).keyboardType(.asciiCapable)
                            Button {
                                Task { if await store.change("request", code: target) { FriendFeedback.play(.sent); dismiss() } }
                            } label: {
                                Image(systemName: "paperplane.fill").font(.headline)
                                    .foregroundStyle(canSend ? Style.ink : Style.mint)
                                    .frame(width: 56, height: 56)
                                    .background(Style.mint.opacity(canSend ? 1 : 0.12), in: Circle())
                            }.buttonStyle(PuckPress()).disabled(store.busy || !canSend).accessibilityLabel("Send request")
                        }
                        Divider().padding(.vertical, 6)
                        Button {
                            UIPasteboard.general.string = "@" + handle
                            copied = true
                        } label: {
                            HStack(spacing: 12) {
                                Avatar(name: name, size: 38, photo: LocalProfile.shared.photo)
                                Text("@" + handle).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                                Spacer()
                                Image(systemName: copied ? "checkmark" : "doc.on.doc").foregroundStyle(Style.mint)
                            }.contentShape(Rectangle())
                        }.buttonStyle(PuckPress()).accessibilityLabel("Copy @" + handle)
                        FriendInvitation(handle: handle)
                    } else {
                        PuckField(placeholder: "Display name", value: $name)
                        PuckField(placeholder: "@username", value: $desired)
                            .textInputAutocapitalization(.never).keyboardType(.asciiCapable)
                        Text("Choose a permanent username. Use 3–20 letters, numbers or underscores, starting with a letter.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Text("Requests show your name and username. Accepted friends see your photo and streak. Your profile is tied to this iPhone.")
                            .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Action("Claim username", "person.crop.circle") {
                            guard let handle else { return }
                            saved = name.trimmingCharacters(in: .whitespacesAndNewlines)
                            Task { await store.join(model, username: handle) }
                        }.disabled(store.busy || handle == nil || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if store.busy { ProgressView() }
                    if let error = store.message { Text(error).font(.footnote).foregroundStyle(Style.mint) }
                }
            }
        }.padding(.horizontal, 20).presentationDetents([.height(510), .large])
    }
}

private struct StreakPill: View {
    let days: Int
    var compact = false
    var body: some View {
        HStack(spacing: 5) {
            Text("🔥").accessibilityHidden(true)
            Text("\(days) " + (days == 1 ? "day" : "days")).monospacedDigit()
        }.foregroundStyle(Color(red:1,green:0.79,blue:0.55))
            .font(compact ? .footnote.weight(.semibold) : .subheadline.weight(.semibold))
            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, compact ? 11 : 15).padding(.vertical, compact ? 6 : 8)
            .background(Color.orange.opacity(0.12), in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(days) day streak")
    }
}

@MainActor private enum FriendFeedback {
    enum Cue { case accept, decline, sent }
    private static var engine: CHHapticEngine?
    private static var player: CHHapticPatternPlayer?

    static func play(_ cue: Cue) {
        guard UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true else { return }
        if cue == .sent {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            return
        }
        if cue == .accept {
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.84)
            return
        }
        do {
            if engine == nil {
                engine = try CHHapticEngine()
                engine?.playsHapticsOnly = true
                engine?.isAutoShutdownEnabled = true
            }
            guard let engine else { return }
            try engine.start()
            let events = [0.0, 0.13].map { time in
                CHHapticEvent(eventType: .hapticTransient, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.93),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.62)
                ], relativeTime: time)
            }
            let pattern = try CHHapticPattern(events: events, parameters: [])
            player = try engine.makePlayer(with: pattern)
            try player?.start(atTime: CHHapticTimeImmediate)
        } catch {
            engine = nil
            let impact = UIImpactFeedbackGenerator(style: .rigid)
            impact.impactOccurred()
            if cue == .decline {
                Task {
                    try? await Task.sleep(for: .milliseconds(130))
                    impact.impactOccurred()
                }
            }
        }
    }
}

private struct FriendActivity: View {
    let activity: FocusActivity
    @Environment(Model.self) private var model
    @State private var selected: Int?
    private var today: Int { FocusActivity.number(Date(), calendar: model.book.calendar) }
    private var start: Int { activity.firstDay - (activity.firstDay + 4) % 7 }
    private var day: Int {
        if let selected, (activity.firstDay...activity.endDay).contains(selected) { return selected }
        return activity.endDay
    }

    private func date(_ number: Int) -> Date {
        let book = model.book
        return book.offset(book.calendar.startOfDay(for: Date()), by: number - today)
    }

    private func duration(_ minutes: Int) -> String {
        minutes > 0 ? DayBook.duration(Double(minutes) * 60) : "0m"
    }

    var body: some View {
        let now = Date()
        let mine = FocusActivity.snapshot(model.book.including(model.data.started, now: now), now: now)
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Focus").font(Style.heading(28))
                Spacer()
                Text(date(day).formatted(.dateTime.month(.abbreviated).day())).foregroundStyle(.secondary)
                Text(duration(activity.amount(on: day))).fontWeight(.semibold).foregroundStyle(Style.mint)
            }.font(.subheadline)
            let columns = (activity.endDay - start) / 7 + 1
            Color.clear.aspectRatio(CGFloat(columns + 1) / 7, contentMode: .fit).overlay {
                ActivityMatrix(columns: columns) { index in cell(start + index) }
            }
            Divider()
            HStack(spacing: 6) {
                stat("Last 7 days", duration(activity.lastWeek))
                stat("Active days", String(activity.activeDays))
                stat("Both active", String(activity.together(with: mine)))
            }
        }.plate()
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit()
        }.lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cell(_ number: Int) -> some View {
        let visible = number >= activity.firstDay && number <= activity.endDay
        let minutes = activity.amount(on: number)
        return Button { selected = number } label: {
            DayTile(seconds: Double(minutes) * 60, selected: day == number)
        }.buttonStyle(.plain).opacity(visible ? 1 : 0).disabled(!visible).accessibilityHidden(!visible)
            .accessibilityLabel(date(number).formatted(date: .long, time: .omitted))
            .accessibilityValue(duration(minutes))
            .accessibilityAddTraits(day == number ? .isSelected : [])
    }
}


private struct FriendHighlights: View {
    let stats: FriendStats
    @State private var expanded: MedalTrack?

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 14) {
                Text("All time").font(Style.heading(27))
                HStack {
                    metric("Focus", stats.seconds == 0 ? "0m" : DayBook.duration(Double(stats.seconds)))
                    metric("Active days", String(stats.days))
                    metric("Sessions", String(stats.sessions))
                }
            }.plate()
            if stats.sessions > 0 { RecordGallery(totals: stats) }
            VStack(alignment: .leading, spacing: 14) {
                Text("Milestones").font(Style.heading(27))
                HStack(alignment: .top) {
                    ForEach(MedalTrack.allCases) { item in
                        let awards = stats.awards(item)
                        Button {
                            expanded = expanded == item ? nil : item
                        } label: {
                            VStack(spacing: 8) {
                                Medal(track: item, tier: awards.count).frame(width: 72, height: 72)
                                Text(item.rawValue).font(.footnote.weight(.medium))
                                Text(awards.last.map(item.title) ?? "—").foregroundStyle(item.tint).font(.caption)
                            }.frame(maxWidth: .infinity).lineLimit(1).minimumScaleFactor(0.7)
                        }.buttonStyle(.plain).accessibilityLabel(item.rawValue + " medals")
                    }
                }
                if let expanded {
                    let awards = stats.awards(expanded)
                    if awards.isEmpty {
                        Text("No medals yet").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        ForEach(awards.reversed(), id: \.self) { number in
                            HStack(spacing: 12) {
                                Medal(track: expanded, tier: expanded.tier(for: number)).frame(width: 34, height: 34)
                                Text(expanded.title(number)).font(.subheadline)
                            }
                        }
                    }
                }
            }
        }.padding(.bottom, 18)
    }

    private func metric(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading).lineLimit(1).minimumScaleFactor(0.6)
    }
}
