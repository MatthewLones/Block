import SwiftUI
import FamilyControls
import ManagedSettings
import Combine

struct Session: Identifiable, Codable {
    var id = UUID()
    var start: Date
    var end: Date
    var emergency: Bool
}

struct RecoveryContact: Identifiable, Codable, Equatable {
    let name: String
    let phone: String
    var thumbnail: Data?
    var numberLabel: String?
    var id: String { phone.filter { $0.isNumber } }

    static func validList(_ contacts: [RecoveryContact]) -> Bool {
        (1...10).contains(contacts.count) && Set(contacts.map(\.id)).count == contacts.count
    }

    init?(name: String, number: String) {
        let raw = number.trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.allSatisfy({ "0123456789+().- ".contains($0) || $0.isWhitespace }),
              !raw.dropFirst().contains("+") else { return nil }
        let digits = raw.filter { $0.isNumber }
        guard (5...15).contains(digits.count) else { return nil }
        self.phone = (raw.hasPrefix("+") ? "+" : "") + digits
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmed.isEmpty ? "Contact" : String(trimmed.prefix(64))
    }
}

struct FocusMode: Codable {
    var name: String
    var emoji: String?
    var selection: FamilyActivitySelection
    var groups: [CategoryGroup]?
    #if targetEnvironment(simulator) && DEBUG
    var examples = Set<String>()
    #endif
}

struct PuckData: Codable {
    // Keep the selected list in its original fields for upgrades and shield restoration.
    var modeEmoji: String?
    func symbol(for name: String) -> String {
        let custom = name == mode ? modeEmoji : otherModes?.first(where: { $0.name == name })?.emoji
        if let custom, !custom.isEmpty { return custom }
        switch name.lowercased() {
        case "home": return "🏡"
        case "work": return "💼"
        case "play": return "🎮"
        case "study": return "📚"
        case "sleep": return "🌙"
        default: return "🎯"
        }
    }
    var modeName: String?
    var otherModes: [FocusMode]?
    var mode: String { modeName ?? "Home" }
    var modeNames: [String] { ([mode] + (otherModes ?? []).map(\.name)).sorted() }
    func permits(_ name: String, renaming: Bool = false, original: String? = nil) -> Bool {
        !name.isEmpty && name.count <= 24 && !modeNames.contains {
            !(renaming && $0 == (original ?? mode)) && $0.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    private var snapshot: FocusMode {
        var result = FocusMode(name: mode, emoji: modeEmoji, selection: selection, groups: groups)
        #if targetEnvironment(simulator) && DEBUG
        result.examples = examples
        #endif
        return result
    }

    mutating func beginMode(_ name: String) {
        otherModes = (otherModes ?? []) + [snapshot]
        modeName = name
        modeEmoji = nil
    }

    mutating func activate(_ name: String, discardingCurrent: Bool = false) -> Bool {
        guard started == nil, var saved = otherModes,
              let index = saved.firstIndex(where: { $0.name == name }) else { return false }
        let target = saved.remove(at: index)
        if !discardingCurrent { saved.append(snapshot) }
        modeName = target.name
        modeEmoji = target.emoji
        selection = target.selection
        groups = target.groups
        #if targetEnvironment(simulator) && DEBUG
        examples = target.examples
        #endif
        otherModes = saved
        return true
    }

    var welcomed = false
    var block: Data?
    var paper: Data?
    struct NamedPuck: Codable, Identifiable, Equatable {
        let id: Data
        var name: String
    }
    // block and spare are only read for migration. Every physical Puck is a peer.
    private var namedPucks: [NamedPuck]?
    var pucks: [NamedPuck] {
        get {
            if let namedPucks { return namedPucks }
            var list = [NamedPuck]()
            if let block { list.append(NamedPuck(id: block, name: "My Puck")) }
            if let spare, spare != block { list.append(NamedPuck(id: spare, name: "Spare")) }
            return list
        }
        set { namedPucks = newValue; block = nil; spare = nil }
    }
    var hasKey: Bool { !pucks.isEmpty || paper != nil }
    var reviewPermission: Bool?
    var reviewSelection: Bool?
    var reviewContacts: Bool?
    // Local display choices only. No domain inference or network lookup.
    var websiteIcons: [WebDomainToken:String]?
    mutating func pruneWebsiteIcons() {
        guard let saved = websiteIcons else { return }
        var current = selection.webDomainTokens
        for mode in otherModes ?? [] { current.formUnion(mode.selection.webDomainTokens) }
        let retained = saved.filter { current.contains($0.key) }
        websiteIcons = retained.isEmpty ? nil : retained
    }

    mutating func forgetPairings() {
        guard started == nil else { return }
        pucks = []
        paper = nil
        welcomed = false
        reviewPermission = true
        reviewSelection = true
        reviewContacts = true
    }

    mutating func addPuck(_ id: Data, named name: String) -> Bool {
        guard started == nil, !id.isEmpty, !pucks.contains(where: { $0.id == id }) else { return false }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var defaultName = "My Puck"
        var index = 1
        while pucks.contains(where: { $0.name == defaultName }) {
            index += 1
            defaultName = "Puck \(index)"
        }
        pucks.append(NamedPuck(id: id, name: trimmed.isEmpty ? defaultName : String(trimmed.prefix(24))))
        return true
    }

    mutating func updatePuck(_ id: Data, name: String?) -> Bool {
        guard started == nil, let i = pucks.firstIndex(where: { $0.id == id }) else { return false }
        if let name {
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return false }
            pucks[i].name = String(clean.prefix(24))
        } else { pucks.remove(at: i) }
        return true
    }
    // Legacy friend codes are deliberately ignored. Only explicitly picked phone numbers can be messaged.
    var recoveryContacts: [RecoveryContact]?
    // Optional keys keep the original on-device pairing and history readable.
    var spare: Data?
    var groups: [CategoryGroup]?
    var selection = FamilyActivitySelection(includeEntireCategory: true)
    var started: Date?
    var history: [Session] = []
    #if targetEnvironment(simulator) && DEBUG
    var examples: Set<String> = []
    var access = false
    #endif

    var count: Int {
        #if targetEnvironment(simulator) && DEBUG
        return examples.count
        #else
        return selection.applicationTokens.count + selection.categoryTokens.count + selection.webDomainTokens.count
        #endif
    }

    mutating func end(at now: Date, emergency: Bool) {
        guard let start = started else { return }
        history.insert(Session(start: start, end: max(now, start), emergency: emergency), at: 0)
        started = nil
    }
}

enum Scan: String, Identifiable {
    case pair, start, stop, check
    var id: String { rawValue }
    var confirmation: String {
        switch self {
        case .start: "Focus started"
        case .stop: "Focus ended"
        case .pair: "Puck paired"
        case .check: "Puck recognized"
        }
    }
    var prompt: String {
        switch self {
        case .pair: "Hold the top of your iPhone against one NFC sticker to pair it."
        case .start: "Hold the top of your iPhone against your Puck to pause your apps."
        case .stop: "Scan any paired Puck to open your apps again."
        case .check: "Hold the top of your iPhone against your Puck to test it."
        }
    }
}

@MainActor @Observable final class Model {
    enum Step: Int { case welcome, permission, apps, contacts, pair, ready }
    private(set) var book = DayBook()
    private(set) var data = PuckData() {
        didSet {
            if oldValue.history.count != data.history.count { book = DayBook(data.history) }
        }
    }
    private(set) var scanPulse = 0
    private(set) var completedScan: Session?
    func clearBadge(_ id: UUID) {
        if completedScan?.id == id { completedScan = nil }
    }
    func organize(_ groups: [CategoryGroup]) {
        guard canEditModes else { return }
        var next = data
        let visible = CategoryGroup.resolved(next.groups ?? [], selection: next.selection,
                                             known: (next.otherModes ?? []).flatMap { $0.groups ?? [] })
        let selection = next.selection
        next.groups = groups.reduce(visible) { CategoryGroup.assign($1, in: $0, selection: selection) }
        next.refreshFolders()
        save(next)
    }
    private(set) var allowed = false
    var message: String?
    var working = false
    var picking = false
    var choosingMode = false
    var profile = false
    var printing = false
    var scanningPaper = false
    var macPanel = false
    var accountabilityPanel = false
    var recovery = false
    var showHelp = false
    var offerMac = false
    var offerAfterPrint = false
    private var pairingName = ""
    var confirmDelete = false
    var scan: Scan?
    var feedback = 0
    // Transient only. Restoring a saved session must never replay a turn.
    private(set) var turn: UUID?
    func replayTurn() {
        guard scan == nil, page == .home else { return }
        turn = UUID()
    }
    func consume(_ event: UUID) {
        if turn == event { turn = nil }
    }
    var pendingInvite: String?
    var page = Page.home
    private let reader = Reader()
    private let file: URL
    private var subscription: AnyCancellable?
    #if !(targetEnvironment(simulator) && DEBUG)
    private let store = ManagedSettingsStore(named: .init("BlockSession"))
    #endif
    var active: Bool { data.started != nil }
    var step: Step {
        if !data.welcomed { return .welcome }
        if !allowed || data.reviewPermission == true { return .permission }
        if data.count == 0 || data.reviewSelection == true { return .apps }
        if !active && (data.reviewContacts == true || !RecoveryContact.validList(data.recoveryContacts ?? [])) { return .contacts }
        if !data.hasKey { return .pair }
        return .ready
    }

    init() {
        var directory = URL.applicationSupportDirectory
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        catch { message = "Storage is unavailable. Free up space and restart Puck." }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)
        #if targetEnvironment(simulator) && DEBUG
        let testing = ProcessInfo.processInfo.arguments.contains("-uiTest")
        file = directory.appending(path: testing ? "uitest.json" : "simulation.json")
        if testing && ProcessInfo.processInfo.arguments.contains("-fresh") {
            try? FileManager.default.removeItem(at: file)
        }
        #else
        file = directory.appending(path: "block-v1.json")
        #endif
        if FileManager.default.fileExists(atPath: file.path) {
            do { data = try JSONDecoder().decode(PuckData.self, from: Data(contentsOf: file)) }
            catch {
                message = "Couldn’t restore your setup. Puck has cleared its restrictions. Please set up again."
                clear()
            }
        }
        data.refreshFolders()
        book = DayBook(data.history)
        #if targetEnvironment(simulator) && DEBUG
        if testing && ProcessInfo.processInfo.arguments.contains("-historyFixture") {
            data = PuckData.sampleHistory()
            book = DayBook(data.history)
            page = .metrics
        }
        allowed = data.access
        if testing && ProcessInfo.processInfo.arguments.contains("-previewMacPanel") { offerMac = true }
        #else
        subscription = AuthorizationCenter.shared.$authorizationStatus.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
        refresh()
        #endif
    }

    func refresh() {
        if book.calendar != Calendar.current { book = DayBook(data.history) }
        #if !(targetEnvironment(simulator) && DEBUG)
        let status = AuthorizationCenter.shared.authorizationStatus
        var access = status == .approved
        if #available(iOS 26.4, *), status == .approvedWithDataAccess { access = true }
        allowed = access
        if access {
            if active && data.hasKey && data.count > 0 { shield() }
            else { clear() }
        } else if status == .denied {
            revoke()
        }
        // A cold launch can briefly report notDetermined. Preserve the active
        // session until authorization resolves. Recovery stays available.
        #endif
    }

    func revoke() {
        turn = nil
        allowed = false
        clear()
        picking = false
        page = .home
        var next = data
        next.started = nil
        next.otherModes = nil
        next.modeName = nil
        next.modeEmoji = nil
        profile = false
        choosingMode = false
        next.groups = nil
        next.selection = FamilyActivitySelection(includeEntireCategory: true)
        #if targetEnvironment(simulator) && DEBUG
        next.examples.removeAll()
        next.access = false
        #endif
        save(next, mustRelease: true)
    }

    func keepPermission() {
        guard allowed else { return }
        var next = data
        next.reviewPermission = nil
        save(next)
    }
    func keepSelection() {
        guard canEditModes, data.count > 0 else { return }
        var next = data
        next.reviewSelection = nil
        save(next)
    }
    func requestAccess() async {
        defer { if allowed && data.reviewPermission == true { keepPermission() } }
        guard !working else { return }
        working = true
        defer { working = false }
        #if targetEnvironment(simulator) && DEBUG
        allowed = true
        var next = data
        next.access = true
        save(next)
        #else
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            refresh()
            if !allowed { message = "Allow Screen Time access for Puck in Settings, then return here." }
        } catch {
            refresh()
            if !allowed { message = "Puck needs permission to pause apps. Try again or open Settings and check Screen Time access for Puck." }
        }
        #endif
    }

    func begin() {
        var next = data
        next.welcomed = true
        save(next)
    }

    var canEditModes: Bool { allowed && !active && scan == nil && !working }
    func switchMode(_ name: String, discard: Bool = false) {
        var next = data
        guard canEditModes, next.activate(name, discardingCurrent: discard), next.count > 0 else { return }
        if save(next) { feedback += 1 }
    }

    func renameMode(_ name: String, emoji: String, original: String) {
        guard canEditModes, data.permits(name, renaming: true, original: original) else { return }
        var next = data
        if original == data.mode {
            next.modeName = name
            next.modeEmoji = emoji
        } else if let i = next.otherModes?.firstIndex(where: { $0.name == original }) {
            next.otherModes?[i].name = name
            next.otherModes?[i].emoji = emoji
        } else { return }
        save(next)
    }

    func deleteMode(_ name: String) {
        guard canEditModes, data.modeNames.count > 1 else { return }
        if name == data.mode, let next = data.otherModes?.first {
            switchMode(next.name, discard: true)
        } else {
            var next = data
            next.otherModes?.removeAll { $0.name == name }
            save(next)
        }
    }

    func select(_ choice: FamilyActivitySelection, groups: [CategoryGroup], examples: Set<String> = [],
                creating name: String? = nil, emoji: String? = nil) {
        guard canEditModes else { return }
        var next = data
        if let name {
            guard next.permits(name) else { return }
            next.beginMode(name)
            next.modeEmoji = emoji
        }
        next.reviewSelection = nil
        next.selection = choice
        next.groups = groups
        next.refreshFolders(previous: data.groups ?? [])
        #if targetEnvironment(simulator) && DEBUG
        next.examples = examples
        #endif
        guard next.count > 0 else { return }
        guard choice.applicationTokens.count <= 50, choice.webDomainTokens.count <= 50,
              choice.categoryTokens.count <= 50 else {
            message = "Choose up to 50 apps, 50 categories and 50 websites. Try selecting a whole category instead."
            return
        }
        if save(next) { feedback += 1 }
    }

    func setPaper(_ digest: Data?) -> Bool {
        guard canEditModes else { return false }
        var next = data
        next.paper = digest
        guard save(next) else { return false }
        if !next.hasKey { profile = false; page = .home }
        return true
    }

    func setWebsiteIcon(_ icon: String?, token: WebDomainToken) {
        guard canEditModes, data.selection.webDomainTokens.contains(token) else { return }
        var next = data
        var icons = data.websiteIcons ?? [:]
        icons[token] = icon
        next.websiteIcons = icons
        if save(next) { feedback += 1 }
    }

    func setAccountability(_ contacts: [RecoveryContact]) -> Bool {
        guard canEditModes, RecoveryContact.validList(contacts) else { return false }
        var next = data
        next.reviewContacts = nil
        next.recoveryContacts = contacts
        return save(next)
    }

    func usePaper(_ value: String) -> Bool {
        guard scanningPaper, scan == nil, value.utf8.count < 200,
              let hash = data.paper, PaperKey.verifier(value) == hash else { return false }
        refresh()
        guard allowed, data.count > 0 else { return false }
        if active { end(emergency: false) }
        else {
            var next = data
            next.started = Date()
            guard save(next) else { return false }
            shield()
        }
        scanPulse += 1
        turn = UUID()
        return true
    }

    func read(_ action: Scan, name: String = "") {
        guard scan == nil, allowed, !working else { return }
        turn = nil
        pairingName = name
        scan = action
        #if !(targetEnvironment(simulator) && DEBUG)
        reader.start(message: action.prompt, confirmation: action.confirmation) { [weak self] result in
            guard let self else { return "Reopen Puck to try again." }
            let error = self.finish(result)
            if let error { self.message = error }
            return error
        }
        #endif
    }

    func finish(_ result: Reader.Outcome) -> String? {
        guard let action = scan else { return nil }
        scan = nil
        switch result {
        case .cancelled: return nil
        case .error(let error): return error
        case .read(let uid):
            refresh()
            guard allowed, data.count > 0 else { return "Allow Screen Time and choose your apps again." }
            var next = data
            let now = Date()
            if action == .pair {
                guard !active else { return "Finish your session first." }
                if let existing = data.pucks.first(where: { $0.id == uid }) {
                    return existing.name + " is already paired."
                }
                let firstPairing = !data.hasKey
                guard next.addPuck(uid, named: pairingName), save(next) else { return message ?? "Couldn’t add Puck." }
                if !profile { page = .home }
                if firstPairing && !MacSync.shared.enabled { offerMac = true }
                else { message = (next.pucks.last?.name ?? "Puck") + " is paired." }
            } else {
                guard let puck = data.pucks.first(where: { $0.id == uid }) else { return "This Puck isn’t paired with your iPhone." }
                switch action {
                case .start where !active:
                    next.started = now
                    guard save(next) else { return message }
                    shield()
                case .stop where active:
                    end(emergency: false)
                case .check:
                    message = puck.name + " is paired. Your apps haven’t changed."
                default: return "Your session changed. Please try again."
                }
            }
            if action == .start || action == .stop { scanPulse += 1; turn = UUID() }
            else { feedback += 1 }
            return nil
        }
    }

    func end(emergency: Bool) {
        turn = nil
        clear()
        var next = data
        next.end(at: Date(), emergency: emergency)
        save(next, mustRelease: true)
        completedScan = emergency ? nil : next.history.first
        profile = false
        page = .home
    }

    func editPuck(_ id: Data, name: String?) {
        guard canEditModes else { return }
        var next = data
        guard next.updatePuck(id, name: name), save(next) else { return }
        if !next.hasKey { profile = false; page = .home }
    }

    func deleteData() {
        turn = nil
        guard !active else { return }
        clear()
        if save(PuckData()) {
            LocalProfile.shared.reset()
            profile = false
            page = .home
            #if targetEnvironment(simulator) && DEBUG
            allowed = false
            #endif
        }
    }

    private func clear() {
        #if !(targetEnvironment(simulator) && DEBUG)
        store.clearAllSettings()
        #endif
    }

    private func shield() {
        #if !(targetEnvironment(simulator) && DEBUG)
        let s = data.selection
        store.shield.applications = s.applicationTokens.isEmpty ? nil : s.applicationTokens
        store.shield.webDomains = s.webDomainTokens.isEmpty ? nil : s.webDomainTokens
        store.shield.applicationCategories = s.categoryTokens.isEmpty ? nil : .specific(s.categoryTokens)
        store.shield.webDomainCategories = s.categoryTokens.isEmpty ? nil : .specific(s.categoryTokens)
        #endif
    }

    @discardableResult
    private func save(_ updated: PuckData, mustRelease: Bool = false) -> Bool {
        var next = updated
        next.pruneWebsiteIcons()
        do {
            try JSONEncoder().encode(next).write(to: file, options: [.atomic, .completeFileProtection])
            data = next
            return true
        } catch {
            if mustRelease {
                data = next
                try? FileManager.default.removeItem(at: file)
            }
            message = "Puck couldn’t save your changes. Check your iPhone storage and try again."
            return false
        }
    }
}

#if targetEnvironment(simulator) && DEBUG
private extension PuckData {
    static func sampleHistory() -> PuckData {
        var sample = PuckData()
        sample.welcomed = true
        sample.recoveryContacts = [RecoveryContact(name: "Test", number: "6135550100")!]
        sample.access = true
        sample.examples = ["Social"]
        _ = sample.addPuck(Data([1,2,3,4,5,6,7]), named: "Demo")
        let today = Calendar.current.startOfDay(for: Date())
        for i in 0..<730 where i < 5 || i % 4 != 1 {
            let day = Calendar.current.date(byAdding: .day, value: -i, to: today)!
            let duration = [420, 940, 2460, 3810, 7320][(i * 11 + i / 3) % 5]
            for slot in (0..<(i == 0 ? 14 : 1)).reversed() {
                let start = day + Double(slot * 3600)
                sample.history.append(Session(start: start, end: start + Double(duration), emergency: false))
            }
        }
        return sample
    }
}
#endif
