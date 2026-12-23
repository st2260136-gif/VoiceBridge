import Cocoa
import Carbon
import ServiceManagement

let dryRun = CommandLine.arguments.contains("--dry-run")
let pressDebug = CommandLine.arguments.contains("--diagnose")
func debug(_ info:Any...) {print(info);fflush(stdout)}
let todesk = "com.youqu.todesk.mac"
let own = ProcessInfo.processInfo.processIdentifier
let stamp: Int64 = 0x56425249444745
var now: Double { ProcessInfo.processInfo.systemUptime }
var front: NSRunningApplication? { NSWorkspace.shared.frontmostApplication }
let modifiers: CGEventFlags = [.maskControl,.maskCommand,.maskShift,.maskSecondaryFn]
let clipboard = NSPasteboard.general
let prefs = UserDefaults.standard
var configuredTitle: String? { prefs.string(forKey: "targetWindowTitle").flatMap(normalizedTitle) }

func attr<T>(_ element: AXUIElement,_ key: String) -> T? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element,key as CFString,&v) == .success else {return nil}
    return v as? T
}

struct Target {
    let app: NSRunningApplication
    let ax: AXUIElement
    let window: AXUIElement
    static func current() -> Target? {
        guard let a = front, a.bundleIdentifier == todesk,
              a.bundleURL?.resolvingSymlinksInPath().path == "/Applications/ToDesk.app" else {return nil}
        let ax = AXUIElementCreateApplication(a.processIdentifier)
        AXUIElementSetMessagingTimeout(ax,0.06)
        guard let w: AXUIElement = attr(ax,"AXFocusedWindow") else {return nil}
        let t = Target(app:a,ax:ax,window:w)
        return t.valid() ? t : nil
    }
    func valid() -> Bool {
        guard !app.isTerminated, !app.isHidden,
              let name: String = attr(window,"AXTitle"), allowedTitle(name, expected:configuredTitle),
              let kind: String = attr(window,"AXSubrole"), kind == "AXStandardWindow",
              attr(window,"AXMinimized") != true, attr(window,"AXModal") != true else {return false}
        let sheets: [AXUIElement] = attr(window,"AXSheets") ?? []
        return sheets.isEmpty
    }
    func matches() -> Bool {
        guard front?.processIdentifier == app.processIdentifier,
              let w: AXUIElement = attr(ax,"AXFocusedWindow"), CFEqual(w,window), valid() else {return false}
        if let field: AXUIElement = attr(ax,"AXFocusedUIElement"),
           let role: String = attr(field,"AXRole"), ["AXTextField","AXTextArea","AXComboBox","AXSearchField"].contains(role) {return false}
        return true
    }
}

final class VoiceWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
final class Capture: NSTextView {
    override func doCommand(by selector: Selector) {
        if selector == #selector(NSResponder.cancelOperation(_:)) { cancelOperation(nil) }
    }
    override func cancelOperation(_ sender: Any?) { bridge.abort("已取消") }
}
func useDoubao() -> Bool {
    func selected() -> Bool {
        guard let obj = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(obj,kTISPropertyInputSourceID) else {return false}
        let name = Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
        return name.hasPrefix("com.bytedance.inputmethod.doubaoime")
    }
    if selected() {return true}
    let q = [kTISPropertyInputSourceID as String:"com.bytedance.inputmethod.doubaoime.pinyin"] as CFDictionary
    let sources = TISCreateInputSourceList(q,false).takeRetainedValue() as NSArray
    guard sources.count > 0 else {return false}
    return TISSelectInputSource((sources[0] as! TISInputSource)) == noErr && selected()
}

final class Bridge: NSObject, NSApplicationDelegate, NSTextViewDelegate, NSMenuDelegate {
    var status: NSStatusItem!
    var menu = NSMenu()
    var tap: CFMachPort?
    var timer: Timer?
    var session = Session()
    var target: Target?
    var candidate: Target?
    var refreshTap = false
    var armAt: Double = 0
    var remoteActive = false
    var remoteRecent: Double = 0
    var heldL = false, heldR = false
    var hw = OptionHardware()
    var fallbackSerial = 0
    var fallbackDown: Set<Int> = []
    var lastInput = 0.0
    var lastUp = 0.0
    var lastDown = 0.0
    var seenCode = 0
    var lastRefresh = 0.0
    func detachHardware() {
        if hw.ready {hw.stop()}
        fallbackSerial += 1
        fallbackDown.removeAll()
        heldL = false
        heldR = false
    }
    var physical = false
    var lastHardwareAttempt = 0.0
    var pendingText: String?
    var activity: NSObjectProtocol?
    var lastWindowCheck = 0.0
    var buttonIsDown = false
    func manageActivity(_ needed: Bool) {
        if needed && activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options:[.userInitiatedAllowingIdleSystemSleep], reason:"接收远程输入快捷键")
        } else if !needed, let a = activity {
            ProcessInfo.processInfo.endActivity(a)
            activity = nil
        }
    }
    var activeSince = 0.0
    var priorityCheck = 0.0
    func checkPriority() {
        guard now >= priorityCheck else {return}
        priorityCheck = now+0.4
        var n: UInt32 = 0
        _ = CGGetEventTapList(0,nil,&n)
        var list = [CGEventTapInformation](repeating:CGEventTapInformation(),count:Int(n))
        _ = CGGetEventTapList(n,&list,&n)
        for t in list where t.enabled && t.tapPoint.rawValue == 0 && t.options.rawValue == 0 && (t.eventsOfInterest & (1<<CGEventType.flagsChanged.rawValue)) != 0 {
            if t.tappingProcess == own {break}
            if NSRunningApplication(processIdentifier:t.tappingProcess)?.bundleIdentifier == "com.bytedance.inputmethod.doubaoime" {
                if now-lastRefresh > 0.65 {refreshTap = true}
                break
            }
        }
    }
    func hardwareEdge(_ code:Int,_ press:Bool) {
        guard !paused, (remoteActive || session.phase != .idle), tap != nil else {return}
        if press {
            if !fallbackDown.insert(code).inserted {return}
        } else {fallbackDown.remove(code)}
        let time = now
        let serial = fallbackSerial
        if pressDebug {debug("Option HID",code,press,session.phase.rawValue,candidate != nil)}
        if press && (session.phase == .syncing || session.phase == .restoring) {
            abort("新听写中止上次粘贴",restore:false)
            if remoteActive {candidate = Target.current();remoteRecent = now}
        }
        // The normal tap may have already handled this exact physical transition.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.024) { [self] in
            guard serial == fallbackSerial, !paused, tap != nil else {return}
            if seenCode == code && (press ? lastDown : lastUp) >= time-0.050 {return}
            if session.phase == .idle && press && remoteActive {
                guard lastInput < time, !buttonIsDown,
                      CGEventSource.flagsState(.hidSystemState).intersection(modifiers).isEmpty,
                      let t = candidate ?? Target.current(), t.matches() else {return}
                target = t
                session.begin(code,at:time)
                physical = true
                lastResult = code == left ? "捕获左键" : "捕获右键"
                show(code == left ? "左键 · 硬件" : "右键 · 硬件")
            } else if session.key == code && session.phase == .deciding && !press {
                if session.shouldOpen(at:time,released:true) {
                    if !physical {up = optionRelease(code)}
                    openPanel()
                } else {reset()}
            } else if session.key == code && session.phase == .opening && !press && code == left {
                if physical {abort("按住时间过短")} else {up = optionRelease(code)}
            } else if session.key == code && session.phase == .listening {
                if code == right && press {secondDown = true}
                if !press && (code == left || secondDown) {finish()}
            }
        }
    }
    func optionRelease(_ code:Int) -> CGEvent? {
        let ev = CGEvent(keyboardEventSource:nil,virtualKey:CGKeyCode(code),keyDown:false)
        ev?.type = .flagsChanged
        ev?.flags = []
        return ev
    }
    func readPhysical() {
        guard !hw.ready, !paused,tap != nil,remoteActive || session.phase != .idle else {return}
        let flags = CGEventSource.flagsState(.hidSystemState)
        let l = optionSide(keyState:CGEventSource.keyState(.hidSystemState,key:58), flags:flags.rawValue, key:left)
        let r = optionSide(keyState:CGEventSource.keyState(.hidSystemState,key:61), flags:flags.rawValue, key:right)
        if l != heldL {heldL=l;hardwareEdge(left,l)}
        if r != heldR {heldR=r;hardwareEdge(right,r)}
    }
    var paused = prefs.bool(forKey:"paused")
    var state = ""
    var action = "等待远控窗口"
    var lastResult = "尚未触发"
    var nextCheck = 0.0
    var delay: Double { prefs.double(forKey:"delay") > 0 ? prefs.double(forKey:"delay") : 1.2 }
    var down: CGEvent?
    var up: CGEvent?
    var sentDown = false
    var releaseToEat: Int?
    var escUp = false
    var stopped = false
    var secondDown = false
    var count = -1
    var focusAt = 0.0
    var panel: VoiceWindow!
    var progress: NSPanel!
    var syncLabel = NSTextField(labelWithString:"")
    func makeProgress() {
        progress = NSPanel(contentRect:NSRect(x:0,y:0,width:270,height:38),styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        progress.level = .floating
        progress.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        progress.hidesOnDeactivate = false
        progress.ignoresMouseEvents = true
        progress.isReleasedWhenClosed = false
        progress.isOpaque = false
        progress.backgroundColor = .clear
        progress.animationBehavior = .none
        let v = NSVisualEffectView(frame:progress.contentView!.bounds)
        v.state = .active
        v.material = .hudWindow
        v.appearance = NSAppearance(named:.darkAqua)
        v.wantsLayer = true
        v.layer?.cornerRadius = 14
        progress.contentView = v
        syncLabel.frame = NSRect(x:8,y:9,width:254,height:20)
        syncLabel.font = NSFont.monospacedDigitSystemFont(ofSize:13,weight:.medium)
        syncLabel.alignment = .center
        v.addSubview(syncLabel)
    }
    func indicate(_ msg:String, dismiss:Bool=false) {
        syncLabel.stringValue = msg
        if !progress.isVisible {
            progress.setFrameOrigin(NSPoint(x:panel.frame.midX-135,y:panel.frame.minY))
            progress.orderFrontRegardless()
        }
        if dismiss {
            let id = session.epoch
            DispatchQueue.main.asyncAfter(deadline:.now()+0.8) { [weak self] in
                guard let self, self.session.epoch == id else {return}
                self.progress.orderOut(nil)
            }
        }
    }
    var editor: Capture!
    let title = NSTextField(labelWithString:"")
    let note = NSTextField(labelWithString:"Esc 取消")
    var statusURL: URL {
        FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("local.voicebridge.todesk.state")
    }
    func applicationDidFinishLaunching(_ n: Notification) {
        status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        status.button?.image = NSImage(systemSymbolName:"waveform.and.mic",accessibilityDescription:"VoiceBridge")
        if status.button?.image == nil {status.button?.title = "语"}
        menu.delegate = self
        status.menu = menu
        hw.receive = { [weak self] key,isDown in self?.hardwareEdge(key,isDown) }
        makePanel()
        makeProgress()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self,selector:#selector(changed(_:)),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.activeSpaceDidChangeNotification,NSWorkspace.screensDidSleepNotification] {
            center.addObserver(self, selector:#selector(interrupt),name:name,object:nil)
        }
        if !pressDebug && !prefs.bool(forKey:"loginConfigured") {
            do {try SMAppService.mainApp.register(); prefs.set(true,forKey:"loginConfigured")} catch {}
        }
        monitor()
        if !pressDebug && !AXIsProcessTrusted() {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
        }
        let t = Timer(timeInterval:0.016,repeats:true){[weak self] _ in self?.tick()}
        timer = t
        RunLoop.main.add(t,forMode:.common)
    }
    func makePanel() {
        panel = VoiceWindow(contentRect:NSRect(x:0,y:0,width:294,height:60),styleMask:[.borderless],backing:.buffered,defer:false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.sharingType = .none
        let view = NSVisualEffectView(frame:panel.contentView!.bounds)
        view.state = .active
        view.material = .hudWindow
        view.appearance = NSAppearance(named:.darkAqua)
        view.wantsLayer = true
        view.layer?.cornerRadius = 14
        panel.contentView = view
        title.font = .systemFont(ofSize:13,weight:.semibold)
        title.frame = NSRect(x:14,y:31,width:204,height:18)
        note.frame = NSRect(x:210,y:31,width:70,height:18)
        note.font = .systemFont(ofSize:11)
        note.textColor = .secondaryLabelColor
        note.alignment = .right
        installEditor(view)
    }
    func installEditor(_ view:NSView) {
        if let previous = editor {previous.delegate = nil;previous.removeFromSuperview()}
        editor = Capture(frame:NSRect(x:10,y:6,width:272,height:21))
        editor.delegate = self
        editor.drawsBackground = false
        editor.isRichText = false
        editor.font = .systemFont(ofSize:13)
        editor.allowsUndo = false
        editor.isAutomaticTextCompletionEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticDataDetectionEnabled = false
        editor.isGrammarCheckingEnabled = false
        editor.isAutomaticLinkDetectionEnabled = false
        if title.superview == nil {view.addSubview(title);view.addSubview(note)}
        view.addSubview(editor)
        panel.initialFirstResponder = editor
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        @discardableResult func item(_ label:String,_ sel:Selector? = nil) -> NSMenuItem {
            let i = menu.addItem(withTitle:label,action:sel,keyEquivalent:"")
            i.target = self
            return i
        }
        item("VoiceBridge  ·  \(action)")
        item("上次操作  ·  \(lastResult)")
        menu.addItem(.separator())
        item("目标  ·  " + (configuredTitle ?? "未设置"))
        item("设置远控窗口…", #selector(chooseWindow))
        item(paused ? "继续使用" : "暂停",#selector(toggle))
        let login = SMAppService.mainApp.status
        let l = item(login == .requiresApproval ? "允许登录时启动…" : "登录时启动",#selector(toggleLogin))
        l.state = login == .enabled ? .on : .off
        let delays = NSMenu()
        for d in [0.6,1.2,2.0,3.0,5.0] {
            let i = delays.addItem(withTitle:"\(d) 秒",action:#selector(setDelay(_:)),keyEquivalent:"")
            i.target = self
            i.representedObject = d
            i.state = delay == d ? .on : .off
        }
        item("剪贴板同步等待").submenu = delays
        item("辅助功能设置…",#selector(settings))
        item("输入监控设置…",#selector(inputSettings))
        menu.addItem(.separator())
        item("退出 VoiceBridge",#selector(quit))
    }
    @objc func chooseWindow() {
        interrupt()
        let alert = NSAlert()
        alert.messageText = "设置 ToDesk 远控窗口"
        alert.informativeText = "选择或输入远控窗口的完整标题。请核对设备，避开主界面、聊天、设置和文件传输。多个窗口同名时请先区分设备。"
        let box = NSComboBox(frame: NSRect(x:0,y:0,width:335,height:27))
        box.isEditable = true
        box.placeholderString = "远程电脑的窗口标题"
        if AXIsProcessTrusted() {
            for a in NSRunningApplication.runningApplications(withBundleIdentifier:todesk)
                where a.bundleURL?.resolvingSymlinksInPath().path == "/Applications/ToDesk.app" {
                let ax = AXUIElementCreateApplication(a.processIdentifier)
                AXUIElementSetMessagingTimeout(ax,0.15)
                if let wins:[AXUIElement] = attr(ax,"AXWindows") {
                    for w in wins {
                        guard let title:String = attr(w,"AXTitle"), normalizedTitle(title) != nil,
                              let kind:String = attr(w,"AXSubrole"), kind == "AXStandardWindow",
                              attr(w,"AXModal") != true else {continue}
                        box.addItem(withObjectValue:title)
                    }
                }
            }
        }
        box.stringValue = configuredTitle ?? ""
        alert.accessoryView = box
        alert.addButton(withTitle:"保存")
        alert.addButton(withTitle:"取消")
        alert.addButton(withTitle:"清除目标")
        alert.window.initialFirstResponder = box
        NSApp.activate(ignoringOtherApps:true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            guard let newTitle = normalizedTitle(box.stringValue) else {
                let error = NSAlert()
                error.messageText = "标题无效，原设置保持不变。"
                error.runModal()
                return
            }
            prefs.set(newTitle,forKey:"targetWindowTitle")
        case .alertThirdButtonReturn:
            prefs.removeObject(forKey:"targetWindowTitle")
        default: return
        }
        candidate = nil
        detachHardware()
        nextCheck = 0
    }
    @objc func toggle() {
        paused.toggle()
        prefs.set(paused,forKey:"paused")
        interrupt()
        nextCheck = 0
    }
    @objc func toggleLogin() {
        do {
            switch SMAppService.mainApp.status {
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            case .enabled: try SMAppService.mainApp.unregister()
            default: try SMAppService.mainApp.register()
            }
            prefs.set(true,forKey:"loginConfigured")
        } catch { SMAppService.openSystemSettingsLoginItems() }
    }
    @objc func settings() { NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!) }
    @objc func inputSettings() { NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!) }
    @objc func setDelay(_ i:NSMenuItem) { prefs.set(i.representedObject,forKey:"delay") }
    @objc func quit() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ n: Notification) {
        interrupt()
        detachHardware()
        try? "已退出".write(to:statusURL,atomically:true,encoding:.utf8)
    }
    func show(_ value:String) {
        action = value
        let snapshot = "\(value) | \(lastResult) | AX=\(AXIsProcessTrusted()) tap=\(tap != nil) HID=\(hw.ready) login=\(SMAppService.mainApp.status.rawValue) delay=\(delay)"
        guard snapshot != state else {return}
        state = snapshot
        if pressDebug {debug(snapshot)}
        status.button?.toolTip = "VoiceBridge · " + value
        status.button?.appearsDisabled = paused || !AXIsProcessTrusted()
        // Only the current state, with no text, audio, key history, or target name.
        try? snapshot.write(to:statusURL,atomically:true,encoding:.utf8)
    }
    func monitor() {
        remoteActive = front?.bundleIdentifier == todesk
        nextCheck = now + (remoteActive ? 0.22 : 0.7)
        candidate = nil
        if remoteActive && tap != nil && !hw.ready {checkPriority()}
        if refreshTap && now >= armAt && !hw.ready {
            refreshTap = false
            lastRefresh = now
            if let t = tap {CFMachPortInvalidate(t);tap = nil}
        }
        manageActivity(remoteActive && !paused && configuredTitle != nil && AXIsProcessTrusted())
        if !AXIsProcessTrusted() || paused || configuredTitle == nil {
            if let t = tap { CFMachPortInvalidate(t); tap = nil }
            detachHardware()
            show(paused ? "已暂停" : (!AXIsProcessTrusted() ? "等待辅助功能授权" : "请设置远控窗口"))
            return
        }
        if !remoteActive {
            if let t = tap {CFMachPortInvalidate(t);tap = nil}
            detachHardware()
            show("等待远控窗口")
            return
        }
        if let t = tap, !CFMachPortIsValid(t) {tap = nil}
        if tap == nil {
            let events: [CGEventType] = [.flagsChanged,.keyDown,.keyUp,.leftMouseDown,.leftMouseUp,.rightMouseDown,.otherMouseDown]
            let mask = events.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
            tap = CGEvent.tapCreate(tap:.cghidEventTap,place:.headInsertEventTap,options:.defaultTap,eventsOfInterest:mask,callback:{ proxy, type, e, _ in
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    bridge.interrupt()
                    if let tap = bridge.tap {CGEvent.tapEnable(tap:tap,enable:true)}
                } else if e.getIntegerValueField(.eventSourceUserData) != stamp && bridge.handle(proxy,type,e) {return nil}
                return Unmanaged.passUnretained(e)
            },userInfo:nil)
            if let t = tap {
                let src = CFMachPortCreateRunLoopSource(nil,t,0)
                CFRunLoopAddSource(CFRunLoopGetMain(),src,.commonModes)
                CGEvent.tapEnable(tap:t,enable:true)
            }
        }
        if tap == nil {show("等待输入监控授权"); return}
        if remoteActive {
            if let t = Target.current(), t.matches() {candidate = t;remoteRecent = now}
            if candidate != nil && !hw.ready && now - lastHardwareAttempt >= 2 {
                lastHardwareAttempt = now
                hw.start()
            }
            if candidate == nil && hw.ready {detachHardware()}
            show(candidate != nil ? "远控窗口已就绪" : "当前窗口未匹配")
        } else {show("等待远控窗口")}
    }
    func send(_ e:CGEvent?, proxy: CGEventTapProxy? = nil) {
        guard let event = e?.copy() else {return}
        event.setIntegerValueField(.eventSourceUserData,value:stamp)
        event.timestamp = mach_absolute_time()
        if let p = proxy { event.tapPostEvent(p) } else { event.post(tap:.cghidEventTap) }
    }
    func paste(_ t:Target) {
        // ToDesk forwards Cmd-V from its session tap. Revalidate immediately before posting.
        let src = CGEventSource(stateID:.hidSystemState)
        let events = [(55,true),(9,true),(9,false),(55,false)].compactMap { code,press -> CGEvent? in
            guard let e = CGEvent(keyboardEventSource:src,virtualKey:CGKeyCode(code),keyDown:press) else {return nil}
            if code == 55 { e.type = .flagsChanged }
            e.flags = CGEventFlags(rawValue:code == 55 && !press ? 0x100 : 0x100108)
            e.setIntegerValueField(.eventSourceUserData,value:stamp)
            return e
        }
        guard events.count == 4, t.matches(), clipboard.changeCount == count else {lastResult = "已阻止粘贴"; return}
        for e in events { e.post(tap:.cghidEventTap) }
        lastResult = session.key == left ? "左键 · 已发出一次粘贴" : "右键 · 已发出一次粘贴"
    }
    func handle(_ proxy:CGEventTapProxy,_ type:CGEventType,_ e:CGEvent) -> Bool {
        let flags = type == .flagsChanged
        let code = Int(e.getIntegerValueField(.keyboardEventKeycode))
        let alt = flags && (code == left || code == right)
        let pressed = e.flags.contains(.maskAlternate)
        if alt && (remoteActive || session.phase != .idle) {
            seenCode = code
            if pressed {lastDown = now} else {lastUp = now}
            if pressDebug && pressed {debug("Option", code, remoteActive, candidate != nil, session.phase.rawValue)}
        }
        if type == .leftMouseDown {buttonIsDown = true}
        if type == .leftMouseUp {buttonIsDown = false;return false}
        if type == .keyUp && code == 53 && escUp {escUp = false; return true}
        if type == .keyDown && code == 53 && escUp && e.getIntegerValueField(.keyboardEventAutorepeat) != 0 {return true}
        if alt && code == releaseToEat {
            releaseToEat = nil
            if !pressed {return true}
        }
        if paused { return false }
        let phase = session.phase
        if alt && physical && code == session.key && phase == .deciding && pressed {return false}
        if flags && (phase == .syncing || phase == .restoring) {
            if pressDebug {debug("modifier",alt,pressed,e.flags.rawValue,phase.rawValue)}
            // Only actual key presses, clicks, loss of focus or a changed pasteboard cancel.
            // A held modifier still blocks the eventual paste.
            if !alt || !pressed {return false}
        }
        if phase == .idle {
            if type == .keyDown || type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown {lastInput = now}
            if type == .leftMouseDown && remoteActive {
                nextCheck = now + 0.045
            }
            guard alt, pressed, e.flags.intersection(modifiers).isEmpty,
                  remoteActive, let t = candidate, now - remoteRecent < 0.9,
                  front?.processIdentifier == t.app.processIdentifier else {return false}
            target = t
            session.begin(code,at:now)
            lastResult = code == left ? "捕获左键" : "捕获右键"
            down = e.copy()
            let token = session.epoch
            DispatchQueue.main.async {
                if self.session.epoch == token && self.session.phase == .deciding {
                    self.show(code == left ? "检测到左键" : "检测到右键")
                }
            }
            return true
        }
        if type == .keyDown && code == 53 {
            escUp = true
            if phase == .deciding {releaseToEat = session.key}
            if front?.processIdentifier == own {
                // Pass Escape to the local IME, while disarming the paste synchronously.
                lastResult = "Esc 已取消"
                let t = target
                reset()
                let epoch = session.epoch
                DispatchQueue.main.asyncAfter(deadline:.now()+0.09) {
                    guard self.session.epoch == epoch else {return}
                    let active = front?.processIdentifier == own
                    self.hidePanel()
                    if active && t?.valid() == true {t?.app.activate(options:[])}
                }
                return false
            }
            abort("Esc 已取消")
            return true
        }
        if phase == .deciding {
            if alt && code == session.key && !pressed {
                if session.shouldOpen(at:now,released:true) {
                    up = e.copy()
                    let token = session.epoch
                    DispatchQueue.main.async {
                        if self.session.epoch == token && self.session.phase == .deciding {self.openPanel()}
                    }
                } else {
                    if session.key == right && front?.processIdentifier == target?.app.processIdentifier { send(down,proxy:proxy) }
                    reset()
                }
                return true
            }
            if type != .keyUp {
                if front?.processIdentifier == target?.app.processIdentifier {send(down,proxy:proxy)}
                reset()
            }
            return false
        }
        if alt && code == session.key && !stopped {
            if physical && !pressed && code == left && phase == .opening {abort("按住时间过短");return false}
            if session.key == left && !pressed {
                up = e.copy()
                if sentDown { finish(); return false }
                return true
            }
            if session.key == right && phase == .listening {
                if pressed {secondDown = true}
                else if secondDown {secondDown = false; finish()}
                return false
            }
        }
        if type == .keyUp {return false}
        // Some IMEs deliver the committed result by synthesizing a paste.
        if (phase == .listening || phase == .finishing) && panel.isKeyWindow && e.getIntegerValueField(.eventSourceUnixProcessID) > 0 {
            let pid = pid_t(e.getIntegerValueField(.eventSourceUnixProcessID))
            if NSRunningApplication(processIdentifier:pid)?.bundleIdentifier == "com.bytedance.inputmethod.doubaoime" {return false}
        }
        if pressDebug {debug("cancel event",type.rawValue,session.phase.rawValue)}
        let click = type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown
        let t = target
        let local = front?.processIdentifier == own
        let shouldRestore = !click && !(flags && code == 55) && local
        lastResult = "其他操作，已取消"
        reset()
        let token = session.epoch
        DispatchQueue.main.async {
            guard self.session.epoch == token && self.panel.isVisible else {return}
            self.hidePanel()
            if shouldRestore && front?.processIdentifier == own && t?.valid() == true {t?.app.activate(options:[])}
        }
        return false
    }
    @objc func changed(_ n:Notification) {
        guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {return}
        candidate = nil
        remoteActive = app.bundleIdentifier == todesk
        buttonIsDown = false
        refreshTap = remoteActive
        activeSince = now
        armAt = now + 0.18
        nextCheck = 0
        guard session.phase != .idle else {return}
        let me = app.processIdentifier == own
        let remote = app.processIdentifier == target?.app.processIdentifier
        switch session.phase {
        case .opening: if me || (remote && focusAt == 0) {return}
        case .deciding,.restoring,.syncing: if remote {return}
        case .listening,.finishing: if me {return}
        default:break
        }
        abort("前台切换，已取消",restore:false)
    }
    @objc func interrupt() {if session.phase != .idle {abort("已中止",restore:false)}}
    func reset() {
        if progress.isVisible {progress.orderOut(nil)}
        session.move(.idle,at:now)
        down = nil
        up = nil
        stopped = false
        sentDown = false
        physical = false
        secondDown = false
        focusAt = 0
        target = nil
        count = -1
        pendingText = nil
        nextCheck = 0
    }
    func hidePanel() {
        editor.inputContext?.discardMarkedText()
        editor.string = ""
        panel.orderOut(nil)
    }
    func abort(_ reason:String,restore:Bool = true) {
        guard session.phase != .idle else {return}
        let t = target
        let local = front?.processIdentifier == own
        if (session.phase == .opening || session.phase == .deciding) && up == nil && !sentDown {releaseToEat = session.key}
        lastResult = reason
        reset()
        if panel.isVisible {
            hidePanel()
            if restore && local && t?.valid() == true {t?.app.activate(options:[])}
        }
    }
    func openPanel() {
        guard target?.matches() == true else {abort("远控窗口已改变"); return}
        progress.orderOut(nil)
        session.move(.opening,at:now)
        if physical && pressDebug {debug("physical path")}
        title.stringValue = session.key == left ? "豆包  ·  松开左 ⌥ 结束" : "豆包  ·  再按右 ⌥ 结束"
        installEditor(panel.contentView!)
        let screen = NSScreen.screens.first{$0.frame.contains(NSEvent.mouseLocation)} ?? NSScreen.main
        if let r = screen?.visibleFrame { panel.setFrameOrigin(NSPoint(x:r.midX-147,y:r.minY+32)) }
        NSApp.activate(ignoringOtherApps:true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(editor)
        show("正在接入豆包")
    }
    func finish() {
        stopped = true
        session.move(.finishing,at:now)
        DispatchQueue.main.async {
            guard self.session.phase == .finishing else {return}
            self.title.stringValue = "豆包  ·  等待识别结果"
            self.show("等待识别结果")
        }
    }
    func textDidChange(_ n:Notification) {
        guard n.object as? NSTextView === editor else {return}
        guard [.listening,.finishing].contains(session.phase) else {return}
        session.edited = now
        session.revision += 1
        show(editor.hasMarkedText() ? "豆包正在组字" : "收到本地文字")
    }
    func tick() {
        readPhysical()
        let phase = session.phase
        if phase == .idle {
            if now >= nextCheck { monitor() }
            return
        }
        let elapsed = now - session.since
        guard let t = target, !t.app.isTerminated, let pid = front?.processIdentifier else {abort("失去焦点",restore:false); return}
        let local = pid == own
        let remote = pid == t.app.processIdentifier
        guard local || remote else {abort("切换应用，已取消",restore:false); return}
        switch phase {
        case .deciding:
            if !remote {abort("焦点改变",restore:false)}
            else if session.shouldOpen(at:now,released:false) {openPanel()}
            else if elapsed > 0.75 {
                if t.matches() {send(down)}
                reset()
            }
        case .opening:
            if elapsed > 2.0 {abort("输入框未能获得焦点"); return}
            guard local, panel.isKeyWindow, panel.firstResponder === editor else {return}
            if focusAt == 0 {
                guard useDoubao() else {abort("豆包输入法不可用"); return}
                editor.inputContext?.activate()
                focusAt = now
                return
            }
            guard now - focusAt > 0.08 else {return}
            session.move(.listening,at:now)
            show(session.key == left ? "左键说话中" : "右键说话中")
            sentDown = true
            if !physical {send(down)}
            let epoch = session.epoch
            if !physical && up != nil {
                DispatchQueue.main.asyncAfter(deadline:.now() + (session.key == right ? 0.075 : 0.24)) {
                    guard self.session.epoch == epoch,self.session.phase == .listening,front?.processIdentifier == own,self.panel.isKeyWindow else {return}
                    self.send(self.up)
                    if self.session.key == left {self.finish()}
                }
            }
        case .listening,.finishing:
            guard local, panel.isKeyWindow, panel.firstResponder === editor else {abort("输入焦点改变",restore:false); return}
            if elapsed > (phase == .listening ? 180 : 12) {abort("等待超时，未粘贴"); return}
            guard session.stable(at:now,marked:editor.hasMarkedText(),hasText:!editor.string.isEmpty) else {return}
            guard t.valid(), let text = singleLine(editor.string) else {abort("内容或窗口无效"); return}
            if dryRun {
                abort(session.key == left ? "左键 · 已取得新文字，仅测试" : "右键 · 已取得新文字，仅测试")
                return
            }
            session.move(.restoring,at:now)
            pendingText = text
            count = clipboard.changeCount
            hidePanel()
            indicate("返回原窗口  ·  Esc 取消")
            show("返回原窗口")
            t.app.activate(options:[])
        case .restoring:
            if elapsed > 1.8 {abort("未能返回原窗口");return}
            if remote && t.matches() {
                guard canWriteResult(originalCount:count,currentCount:clipboard.changeCount,hasFreshText:pendingText != nil,verifiedFocus:t.matches()), let text = pendingText else {abort("剪贴板已变化");return}
                clipboard.clearContents()
                guard clipboard.setString(text,forType:.string) else {abort("剪贴板不可用");return}
                count = clipboard.changeCount
                pendingText = nil
                lastWindowCheck = now
                session.move(.syncing,at:now)
                show("等待剪贴板同步")
            }
        case .syncing:
            guard remote, clipboard.changeCount == count else {abort("窗口或剪贴板改变");return}
            if now-lastWindowCheck > 0.09 {
                guard t.matches() else {abort("窗口已改变");return}
                lastWindowCheck = now
            }
            indicate(String(format:"正在同步  %.1f 秒  ·  Esc 取消",max(0,delay-elapsed)))
            if elapsed > delay + 0.55 {abort("同步超时");return}
            guard elapsed >= delay else {return}
            let clear = CGEventSource.flagsState(.combinedSessionState).intersection(modifiers.union(.maskAlternate)).isEmpty
            if session.consume(id:session.epoch,sameWindow:t.matches(),sameClipboard:clipboard.changeCount == count,clearModifiers:clear,now:now,delay:delay) {
                paste(t)
                reset()
                indicate(lastResult,dismiss:true)
            }
        case .idle: break
        }
    }
}

let bridge = Bridge()
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.delegate = bridge
app.run()
