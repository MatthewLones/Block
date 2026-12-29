import AppKit
import ApplicationServices
import SwiftUI

// Read the visible document only. For a blocked YouTube video, look for
// the player's Pause control. Never collect page text or typed addresses.
private final class PageReader: @unchecked Sendable {
    struct Result {
        var rect: CGRect?
        var foundPage = false
        var foundAddress = false
        var video = false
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

    // If a browser withholds its web area, only accept the window's committed
    // document URL. Never infer a URL from typed text or a window title.
    static func region(window:CGRect, page:CGRect?, zen:Bool) -> CGRect? {
        let visible = window.intersection(page ?? window)
        guard !visible.isNull else { return nil }
        // Preserve the toolbar even when a browser reports its entire window
        // as the web area. Keep both screen edges reachable for Zen's flyout.
        let top = max(visible.minY,window.minY + (page == nil ? 104 : 58))
        let margin:CGFloat = zen ? 12 : 0
        let left = max(visible.minX,window.minX+margin)
        let right = min(visible.maxX,window.maxX-margin)
        guard right-left >= 120, visible.maxY-top >= 90 else { return nil }
        return CGRect(x:left,y:top,width:right-left,height:visible.maxY-top)
    }
    static func isPlayer(_ address:String) -> Bool {
        guard let url = URL(string:address), url.scheme == "https",
              let host = url.host?.lowercased(),
              ["youtube.com","www.youtube.com","m.youtube.com"].contains(host) else { return false }
        return url.path == "/watch" || url.path.hasPrefix("/shorts/") || url.path.hasPrefix("/live/")
    }
    static func pauseLabel(_ label:String?) -> Bool {
        guard let label else { return false }
        return ["pause (k)","pause","pause video","pause video (k)"].contains(label.lowercased())
    }
    private func children(_ item:AXUIElement,limit:Int = 24) -> [AXUIElement] {
        var array:CFArray?
        guard AXUIElementCopyAttributeValues(item,kAXChildrenAttribute as CFString,0,limit,&array) == .success else { return [] }
        return array as? [AXUIElement] ?? []
    }
    // Called only by an explicit button press on the shield. Invoke the
    // browser's own unmodified Command-T menu item, never a global keystroke.
    func newTab(_ pid:pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.08)
        guard let bar = element(app,"AXMenuBar") else { return false }
        for title in children(bar).prefix(6) {
            guard let menu = children(title,limit:1).first else { continue }
            for item in children(menu) {
                guard (attribute(item,"AXMenuItemCmdChar") as? String)?.lowercased() == "t",
                      (attribute(item,"AXMenuItemCmdModifiers") as? NSNumber)?.intValue == 0,
                      attribute(item,"AXEnabled") as? Bool == true,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { continue }
                return AXUIElementPerformAction(item,kAXPressAction as CFString) == .success
            }
        }
        return false
    }

    // Bounded, one-shot search for YouTube's player control. Avoid text,
    // comments, links, nested frames, background tabs and global media keys.
    func pauseVideo(pid:pid_t, isCurrent: @escaping @Sendable () -> Bool) -> Bool {
        guard self.pid == pid, let area = page, let current = window,
              let address = url(area,"AXURL") ?? url(area,"AXDocument"),
              Self.isPlayer(address) else { return false }
        let deadline = ProcessInfo.processInfo.systemUptime + 0.36
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.08)
        var stack = Array(children(area).reversed())
        for _ in 0..<150 {
            guard isCurrent(), let node = stack.popLast(),
                  ProcessInfo.processInfo.systemUptime < deadline else { break }
            let role = attribute(node,"AXRole") as? String
            if role == "AXButton" {
                func matches() -> Bool {
                    let label = attribute(node,"AXDescription") as? String ?? attribute(node,"AXTitle") as? String
                    guard Self.pauseLabel(label) else { return false }
                    let classes = attribute(node,"AXDOMClassList") as? [String] ?? []
                    return classes.contains("ytp-play-button") || label?.lowercased() == "pause (k)"
                }
                guard matches(),attribute(node,"AXEnabled") as? Bool == true else { continue }
                guard element(app,"AXFocusedWindow") == current,
                      findPage(current) == area,
                      (url(area,"AXURL") ?? url(area,"AXDocument")) == address,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                      matches(),isCurrent() else { return false }
                return AXUIElementPerformAction(node,kAXPressAction as CFString) == .success
            }
            if ["AXGroup","AXScrollArea","AXUnknown","AXSection","AXLandmark","AXSplitGroup","AXGenericElement"].contains(role ?? "") {
                stack.append(contentsOf:children(node).reversed())
            }
        }
        return false
    }

    func read(pid:pid_t, rules:Rules, rescan:Bool, zen:Bool) -> Result {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.09)
        guard let current = element(app,"AXFocusedWindow") ?? element(app,"AXMainWindow"),
              attribute(current,"AXMinimized") as? Bool != true else { reset(); return Result() }
        if rescan || self.pid != pid || window != current || page == nil {
            self.pid = pid
            window = current
            page = findPage(current)
        }
        guard let win = bounds(current) else { reset(); return Result() }
        let frame = page.flatMap { bounds($0) }
        if frame == nil { page = nil }
        let document = url(current,"AXDocument") ?? url(current,"AXURL")
        let address = page.flatMap { url($0,"AXURL") ?? url($0,"AXDocument") } ?? document
        guard let address, let scheme = URL(string:address)?.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            page = nil
            return Result(foundPage:frame != nil)
        }
        let crop = Self.region(window:win,page:frame,zen:zen)
        let show = rules.matches(address)
        return Result(rect:show ? crop : nil,foundPage:frame != nil,foundAddress:true,
                      video:show && Self.isPlayer(address))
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
        contentView = NSHostingView(rootView:ShieldFace(state:controls,preview:preview))
    }
    let controls = ShieldControls()
}

@MainActor private final class ShieldControls: ObservableObject {
    @Published var message = ""
    @Published var video = false
    var newTab: () -> Void = {}
    var hide: () -> Void = {}
    var pause: () -> Void = {}
}

private struct ShieldFace: View {
    @ObservedObject var state:ShieldControls
    let preview:Bool
    var body:some View {
        GeometryReader { proxy in
            let size = proxy.size
            let roomy = size.height > 270 && size.width > 370
            VStack(spacing:roomy ? 15 : 6) {
                if roomy {
                    Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:86,height:86)
                }
                if size.height > 150 && size.width > 230 {
                    Text(preview ? "Shield preview" : "Blocked by Block")
                        .font(.system(size:roomy ? 36 : 21,weight:.medium,design:.serif)).foregroundStyle(.white)
                }
                if size.height > 125 {
                    Text(state.message.isEmpty ? (preview ? "This preview closes automatically." : "Your tab stays open. Scan to unblock.") : state.message)
                        .font(.system(size:roomy ? 15 : 12)).multilineTextAlignment(.center)
                        .foregroundStyle(Color(red:0.67,green:0.91,blue:0.83))
                }
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:12) { actions }
                    VStack(spacing:4) { actions }
                }.buttonStyle(.bordered).controlSize(roomy ? .large : .regular)
                if roomy { Text("⌃ Tab  ·  Switch tabs").font(.callout).foregroundStyle(.secondary) }
            }.padding(8).frame(width:size.width,height:size.height).preferredColorScheme(.dark)
        }
    }
    @ViewBuilder private var actions:some View {
        Button("New tab") { state.newTab() }
        if state.video { Button("Pause video") { state.pause() } }
        Button("Hide browser") { state.hide() }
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
    private var pauseTask:Progress?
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
        pauseTask?.cancel(); pauseTask = nil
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
        let zen = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "app.zen-browser.zen"
        queue.async { [weak self,reader] in
            let result = reader.read(pid:pid,rules:snapshot,rescan:rescan,zen:zen)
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
    private func bind(_ cover:CoverWindow) {
        let pid = currentPID
        cover.controls.hide = { [weak self] in
            guard self?.currentPID == pid, let app = NSWorkspace.shared.frontmostApplication,
                  app.processIdentifier == pid else { return }
            _ = app.hide()
        }
        cover.controls.newTab = { [weak self, weak cover] in
            guard let self,self.currentPID == pid else { return }
            self.queue.async { [weak self,weak cover,reader] in
                let opened = reader.newTab(pid)
                DispatchQueue.main.async { [weak self,weak cover] in
                    guard let self,let cover,self.panel === cover else { return }
                    if !opened { cover.controls.message = "Press ⌘T for a new tab or ⌃Tab to switch." }
                    self.changed()
                }
            }
        }
        cover.controls.pause = { [weak self, weak cover] in
            guard let self,let cover,self.panel === cover,self.currentPID == pid,
                  !self.testing,self.session,cover.controls.video else { return }
            self.pauseTask?.cancel()
            cover.controls.message = "Looking for YouTube’s pause button…"
            let job = Progress(totalUnitCount:1)
            self.pauseTask = job
            self.queue.async { [weak self,weak cover,reader] in
                let sent = reader.pauseVideo(pid:pid) { !job.isCancelled }
                DispatchQueue.main.async { [weak self,weak cover] in
                    guard let self,let cover,self.panel === cover,!job.isCancelled else { return }
                    cover.controls.message = sent ? "Pause requested. Press play after unblocking." :
                        "Couldn’t confirm a pause. Audio may continue."
                }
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
            pauseTask?.cancel(); pauseTask = nil
            panel?.orderOut(nil); panel = nil
            return
        }
        let bounds = NSRect(x:rect.minX,y:main.frame.maxY-rect.maxY,width:rect.width,height:rect.height).integral
        let cover = panel ?? CoverWindow(preview:testing)
        if panel == nil {
            panel = cover
            bind(cover)
        }
        if cover.controls.video != result.video {
            pauseTask?.cancel()
            cover.controls.video = result.video
            cover.controls.message = ""
            if result.video { cover.controls.pause() }
        }
        if cover.frame != bounds { cover.setFrame(bounds,display:true) }
        if !cover.isVisible { cover.orderFrontRegardless() }
    }
}
