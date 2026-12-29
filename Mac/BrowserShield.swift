import AppKit
import ApplicationServices
import SwiftUI

// The reader runs on a single utility queue. Stop at the web area. Never
// collect page text, window titles, typed addresses or background tabs.
private final class PageReader: @unchecked Sendable {
    struct Result {
        var rect: CGRect?
        var foundPage = false
        var foundAddress = false
    }
    private var pid: pid_t = 0
    private var page: AXUIElement?
    private var window: AXUIElement?

    private func attribute(_ item:AXUIElement, _ name:String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item,name as CFString,&value) == .success else { return nil }
        return value
    }
    private func element(_ item:AXUIElement, _ name:String) -> AXUIElement? {
        guard let raw = attribute(item,name), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }
    private func bounds(_ item:AXUIElement) -> CGRect? {
        var position = CGPoint.zero
        var size = CGSize.zero
        guard let p = attribute(item,"AXPosition"), CFGetTypeID(p) == AXValueGetTypeID(),
              let s = attribute(item,"AXSize"), CFGetTypeID(s) == AXValueGetTypeID(),
              AXValueGetValue(p as! AXValue,.cgPoint,&position),
              AXValueGetValue(s as! AXValue,.cgSize,&size),
              position.x.isFinite, position.y.isFinite, size.width.isFinite, size.height.isFinite,
              size.width >= 90, size.height >= 70 else { return nil }
        return CGRect(origin:position,size:size)
    }

    private func findPage(_ root:AXUIElement) -> AXUIElement? {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.35
        var queue = [root], index = 0
        while index < queue.count && index < 85 && ProcessInfo.processInfo.systemUptime < deadline {
            let item = queue[index]
            index += 1
            let role = attribute(item,"AXRole") as? String ?? ""
            if role == "AXWebArea" {
                if bounds(item) != nil { return item }
                continue
            }
            guard ["AXWindow","AXGroup","AXScrollArea","AXSplitGroup","AXTabGroup","AXUnknown","AXLayoutArea"].contains(role) else { continue }
            var children:CFArray?
            guard AXUIElementCopyAttributeValues(item,kAXChildrenAttribute as CFString,0,32,&children) == .success,
                  let list = children as? [AXUIElement] else { continue }
            queue.append(contentsOf:list)
        }
        return nil
    }
    private func url(_ item:AXUIElement,_ key:String) -> String? {
        let value = attribute(item,key)
        if let address = value as? URL { return address.absoluteString }
        return value as? String
    }

    func read(pid:pid_t, rules:Rules, rescan:Bool) -> Result {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.09)
        guard let current = element(app,"AXFocusedWindow") ?? element(app,"AXMainWindow"),
              attribute(current,"AXMinimized") as? Bool != true else { reset(); return Result() }
        if rescan || self.pid != pid || window != current || page == nil {
            self.pid = pid
            window = current
            page = findPage(current)
        }
        guard let area = page, let frame = bounds(area), let win = bounds(current) else {
            page = nil
            return Result()
        }
        let address = url(area,"AXURL") ?? url(area,"AXDocument") ?? url(current,"AXDocument")
        guard let address, let scheme = URL(string:address)?.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            page = nil
            return Result(foundPage:true)
        }
        let crop = frame.intersection(win)
        let show = !crop.isNull && rules.matches(address)
        return Result(rect:show ? crop : nil,foundPage:true,foundAddress:true)
    }
    func reset() { page = nil; window = nil; pid = 0 }
}

private final class CoverWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    init(preview:Bool) {
        super.init(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovable = false
        hasShadow = false
        level = .floating
        collectionBehavior = [.fullScreenAuxiliary,.canJoinAllSpaces,.ignoresCycle,.stationary]
        backgroundColor = NSColor(srgbRed:0.105,green:0.111,blue:0.123,alpha:1)
        contentView = NSHostingView(rootView: VStack(spacing:12) {
            Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:92,height:92)
            Text(preview ? "Shield preview" : "Blocked by Block")
                .font(.system(size:36,weight:.medium,design:.serif)).foregroundStyle(.white)
            Text(preview ? "This preview closes automatically." : "Your tab stays open. Scan to unblock.")
                .font(.system(size:15)).foregroundStyle(Color(red:0.67,green:0.91,blue:0.83))
        }.frame(maxWidth:.infinity,maxHeight:.infinity))
    }
}

@MainActor final class BrowserShield: ObservableObject {
    @Published private(set) var trusted = AXIsProcessTrusted()
    @Published private(set) var accessHint:String?
    @Published private(set) var testing = false
    @Published private(set) var testResult: String?
    @Published var enabled = UserDefaults.standard.object(forKey:"nativeTabShield") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled,forKey:"nativeTabShield"); restart() }
    }
    private var session = false
    private var rules = Rules()
    private var browsers = Set<String>()
    private var testID:String?
    private var timer:Timer?
    private var observer:AXObserver?
    private var workspace:[NSObjectProtocol] = []
    private var panel:CoverWindow?
    private var currentPID:pid_t = 0
    private var generation = 0
    private var busy = false
    private var pending = false
    private var count = 0
    private var delayed:Task<Void,Never>?
    private var testTimeout:Task<Void,Never>?
    private var accessWait:Task<Void,Never>?
    private let reader = PageReader()
    private let queue = DispatchQueue(label:"Block visible browser",qos:.utility)
    private var active:Bool { enabled && trusted && (testing || (session && !rules.domains.isEmpty && !rules.browsers)) }

    func configure(_ rules:Rules, browsers:Set<String>, session:Bool) {
        if testing && session { endTest() }
        self.rules = rules
        self.browsers = browsers
        self.session = session
        trusted = AXIsProcessTrusted()
        restart()
    }
    func refreshTrust() {
        let now = AXIsProcessTrusted()
        guard now != trusted else { return }
        trusted = now
        if now { accessHint = nil }
        restart()
    }
    func allowed(_ id:String) -> Bool {
        if #available(macOS 27.3, *) {
            let key = kAXTrustedCheckOptionTargetBundleIdentifier as String
            return AXIsProcessTrustedWithOptions([key:id] as CFDictionary)
        }
        return AXIsProcessTrusted()
    }
    func openSettings() {
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
    func requestAccess(_ id:String) {
        var options:[String:Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true]
        if #available(macOS 27.3, *) {
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = id
        }
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        accessWait?.cancel()
        if #available(macOS 27.3, *), !allowed(id) {
            let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier:id)?.deletingPathExtension().lastPathComponent ?? "your browser"
            accessHint = "In System & App Protection Override, choose + → Block for Mac → Choose Apps → " + name + "."
            openSettings()
        }
        accessWait = Task { [weak self] in
            for _ in 0..<30 {
                do { try await Task.sleep(for:.seconds(2)) } catch { return }
                guard let self else { return }
                if self.allowed(id) {
                    self.accessHint = nil
                    self.trusted = AXIsProcessTrusted()
                    self.restart()
                    break
                }
            }
        }
    }
    func preview(_ id:String) {
        refreshTrust()
        guard trusted, enabled, !session, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:id) else { return }
        guard allowed(id) else { requestAccess(id); return }
        testTimeout?.cancel()
        testing = true
        testID = id
        testResult = "Opening example.org for a 25-second preview…"
        restart()
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([URL(string:"https://example.org/")!],withApplicationAt:url,configuration:config) { [weak self] _,error in
            if error != nil { Task { @MainActor in self?.testResult = "Couldn’t open this browser."; self?.endTest() } }
        }
        testTimeout = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(25)) } catch { return }
            self?.endTest()
        }
    }
    func endTest() {
        testTimeout?.cancel()
        testing = false
        testID = nil
        restart()
    }
    private func restart() {
        let center = NSWorkspace.shared.notificationCenter
        workspace.forEach { center.removeObserver($0) }
        workspace.removeAll()
        stopWatching()
        guard active else { return }
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            workspace.append(center.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in
                Task { @MainActor in self?.frontChanged() }
            })
        }
        frontChanged()
    }
    private func stopWatching() {
        generation += 1
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes)
        }
        observer = nil
        timer?.invalidate(); timer = nil
        delayed?.cancel(); delayed = nil
        pending = false
        currentPID = 0
        panel?.orderOut(nil); panel = nil
        queue.async { [reader] in reader.reset() }
    }
    private func frontChanged() {
        stopWatching()
        guard active, let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier,
              testing ? id == testID : (browsers.contains(id) && !rules.apps.contains(id)) else { return }
        guard allowed(id) else { return }
        currentPID = front.processIdentifier
        let app = AXUIElementCreateApplication(currentPID)
        AXUIElementSetMessagingTimeout(app,0.08)
        var ax: AXObserver?
        if AXObserverCreate(currentPID,{ _,_,_,pointer in
            guard let pointer else { return }
            let owner = Unmanaged<BrowserShield>.fromOpaque(pointer).takeUnretainedValue()
            Task { @MainActor in owner.changed() }
        }, &ax) == .success, let ax {
            observer = ax
            for key in ["AXFocusedWindowChanged","AXMainWindowChanged","AXTitleChanged","AXWindowMoved","AXWindowResized","AXFocusedUIElementChanged","AXSelectedChildrenChanged"] {
                AXObserverAddNotification(ax,app,key as CFString,Unmanaged.passUnretained(self).toOpaque())
            }
            CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(ax),.commonModes)
        }
        // Browsers differ in which notifications they provide. One slow fallback
        // while a browser is frontmost, with a single outstanding read at most.
        count = 0
        let fallback = Timer(timeInterval:1.5,repeats:true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.refreshTrust()
                self.count += 1
                self.inspect(rescan:self.count % 4 == 0 || self.panel != nil)
            }
        }
        fallback.tolerance = 0.25
        timer = fallback
        RunLoop.main.add(fallback,forMode:.common)
        inspect(rescan:true)
    }
    private func changed() {
        guard delayed == nil, currentPID != 0 else { return }
        delayed = Task { [weak self] in
            do { try await Task.sleep(for:.milliseconds(160)) } catch { return }
            self?.delayed = nil
            self?.inspect(rescan:true)
        }
    }
    private func inspect(rescan:Bool) {
        guard active, currentPID != 0 else { return }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == currentPID else { frontChanged(); return }
        if busy { pending = true; return }
        busy = true
        let pid = currentPID, stamp = generation
        var target = rules
        if testing { target.domains = ["example.org"] }
        let snapshot = target
        queue.async { [weak self,reader] in
            let result = reader.read(pid:pid,rules:snapshot,rescan:rescan)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = false
                if self.generation == stamp, self.active, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid {
                    self.display(result)
                }
                if self.pending { self.pending = false; self.inspect(rescan:true) }
            }
        }
    }
    private func display(_ result:PageReader.Result) {
        if testing && testResult != "Preview worked. The tab stayed open." {
            let message = result.rect != nil ? "Preview worked. The tab stayed open." :
                !result.foundPage ? "Waiting for a visible browser page…" :
                !result.foundAddress ? "Waiting for a readable page address…" : "Waiting for example.org…"
            if message != testResult { testResult = message }
        }
        guard let rect = result.rect, let main = NSScreen.screens.first else {
            panel?.orderOut(nil); panel = nil
            return
        }
        let bounds = NSRect(x:rect.minX,y:main.frame.maxY-rect.maxY,width:rect.width,height:rect.height).integral
        let cover = panel ?? CoverWindow(preview:testing)
        panel = cover
        if cover.frame != bounds { cover.setFrame(bounds,display:true) }
        if !cover.isVisible { cover.orderFrontRegardless() }
    }
}
