import Cocoa
import ServiceManagement
import UserNotifications
import WebKit

let prefsKey = "prefs"

// Minimize hides the app to the menu bar instead of the Dock.
final class MainWindow: NSWindow {
    var onMinimize: (() -> Void)?
    override func miniaturize(_ sender: Any?) { onMinimize?() }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKScriptMessageHandlerWithReply,
    WKNavigationDelegate, WKUIDelegate, UNUserNotificationCenterDelegate
{
    var window: NSWindow!
    var web: WKWebView!
    var statusItem: NSStatusItem!
    var activity: NSObjectProtocol?
    var allClear = false
    var checkTimer: Timer?
    let confetti = Confetti()
    var trayTitle = ""
    var trayEntries: [[String: Any]] = []
    lazy var ghPath: String? = findGh()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }

        let ucc = WKUserContentController()
        ucc.addScriptMessageHandler(self, contentWorld: .page, name: "native")
        let prefs = UserDefaults.standard.dictionary(forKey: prefsKey) as? [String: String] ?? [:]
        let json = (try? JSONSerialization.data(withJSONObject: prefs)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        ucc.addUserScript(WKUserScript(source: "window.__prefs = \(json);", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let cfg = WKWebViewConfiguration()
        cfg.userContentController = ucc
        if #available(macOS 14.0, *) { cfg.preferences.inactiveSchedulingPolicy = .none }
        web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = self
        web.uiDelegate = self

        let main = MainWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 820),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        main.onMinimize = { [weak self] in self?.hideToMenuBar() }
        window = main
        window.title = "PR radar"
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 420, height: 480)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = web
        window.center()
        window.setFrameAutosaveName("PRRadarMain")

        let url = Bundle.main.url(forResource: "index", withExtension: "html")!
        web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())

        // Keeps the checks on time while the window is hidden.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Checks GitHub")
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            self?.web.evaluateJavaScript("window.prRadar && window.prRadar.tick()", completionHandler: nil)
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = trayImage()
        statusItem.button?.imagePosition = .imageLeading
        rebuildTray()

        if launchedAtLogin() { NSApp.setActivationPolicy(.accessory) } else { showWindow() }
    }

    func launchedAtLogin() -> Bool {
        let e = NSAppleEventManager.shared().currentAppleEvent
        return e?.eventID == kAEOpenApplication
            && e?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func hideToMenuBar() {
        window.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hideToMenuBar()
        return false
    }

    @objc func showWindow() {
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func checkNow() {
        web.evaluateJavaScript("window.prRadar && window.prRadar.load()", completionHandler: nil)
    }

    // MARK: JS bridge

    func userContentController(
        _ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
        replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void
    ) {
        guard let body = message.body as? [String: Any], let op = body["op"] as? String else {
            replyHandler(nil, "bad message")
            return
        }
        switch op {
        case "gh":
            let args = body["args"] as? [String] ?? []
            guard args.first == "api" else {
                replyHandler(nil, "only gh api is allowed")
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let result = self.runGh(args)
                DispatchQueue.main.async { replyHandler(result, nil) }
            }
        case "notify":
            let c = UNMutableNotificationContent()
            c.title = body["title"] as? String ?? "PR radar"
            c.subtitle = body["subtitle"] as? String ?? ""
            c.body = body["body"] as? String ?? ""
            c.sound = UNNotificationSound(named: UNNotificationSoundName("Glass.aiff"))
            var info: [String: String] = [:]
            info["url"] = body["url"] as? String
            info["id"] = body["id"] as? String
            c.userInfo = info
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
            replyHandler(true, nil)
        case "notifState":
            UNUserNotificationCenter.current().getNotificationSettings { s in
                let state: String
                switch s.authorizationStatus {
                case .denied: state = "denied"
                case .notDetermined: state = "notDetermined"
                default: state = "granted"
                }
                DispatchQueue.main.async { replyHandler(state, nil) }
            }
        case "openNotifSettings":
            NSWorkspace.shared.open(
                URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
            replyHandler(true, nil)
        case "badge":
            let t = body["text"] as? String ?? ""
            NSApp.dockTile.badgeLabel = t.isEmpty ? nil : t
            replyHandler(true, nil)
        case "tray":
            trayTitle = body["title"] as? String ?? ""
            trayEntries = body["items"] as? [[String: Any]] ?? []
            allClear = body["allClear"] as? Bool ?? false
            rebuildTray()
            replyHandler(true, nil)
        case "celebrate":
            celebrate()
            replyHandler(true, nil)
        case "pref":
            var prefs = UserDefaults.standard.dictionary(forKey: prefsKey) as? [String: String] ?? [:]
            if let k = body["key"] as? String { prefs[k] = body["value"] as? String }
            UserDefaults.standard.set(prefs, forKey: prefsKey)
            replyHandler(true, nil)
        case "theme":
            let dark = body["dark"] as? Bool ?? false
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.backgroundColor =
                dark
                ? NSColor(srgbRed: 0x12 / 255, green: 0x14 / 255, blue: 0x18 / 255, alpha: 1)
                : NSColor(srgbRed: 0xf9 / 255, green: 0xfa / 255, blue: 0xfb / 255, alpha: 1)
            replyHandler(true, nil)
        default:
            replyHandler(nil, "unknown op \(op)")
        }
    }

    func findGh() -> String? {
        for p in ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"]
        where FileManager.default.isExecutableFile(atPath: p) {
            return p
        }
        let r = run("/bin/zsh", ["-lc", "command -v gh"], timeout: 10)
        let path = (r["stdout"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }

    func runGh(_ args: [String]) -> [String: Any] {
        guard let gh = ghPath else { return ["code": 127, "stdout": "", "stderr": "gh: command not found"] }
        return run(gh, args, timeout: 45)
    }

    func run(_ exe: String, _ args: [String], timeout: Double) -> [String: Any] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
        env["GH_PROMPT_DISABLED"] = "1"
        env["NO_COLOR"] = "1"
        p.environment = env
        let out = Pipe()
        let err = Pipe()
        p.standardOutput = out
        p.standardError = err
        do { try p.run() } catch { return ["code": 127, "stdout": "", "stderr": error.localizedDescription] }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        var errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            errData = err.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        p.waitUntilExit()
        killer.cancel()
        return [
            "code": Int(p.terminationStatus),
            "stdout": String(decoding: outData, as: UTF8.self),
            "stderr": String(decoding: errData, as: UTF8.self),
        ]
    }

    // MARK: Notifications

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let s = response.notification.request.content.userInfo["url"] as? String, let u = URL(string: s),
            u.scheme == "https"
        {
            NSWorkspace.shared.open(u)
            markRead(response.notification.request.content.userInfo["id"] as? String)
        } else {
            showWindow()
        }
        completionHandler()
    }

    // MARK: Links

    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let u = action.request.url else { return decisionHandler(.cancel) }
        if u.isFileURL || u.scheme == "about" { return decisionHandler(.allow) }
        if u.scheme == "https" || u.scheme == "http" { NSWorkspace.shared.open(u) }
        decisionHandler(.cancel)
    }

    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let u = action.request.url, u.scheme == "https" { NSWorkspace.shared.open(u) }
        return nil
    }

    // MARK: Menu bar

    func rebuildTray() {
        statusItem.button?.title = trayTitle.isEmpty ? "" : " \(trayTitle)"
        if checkTimer == nil { showRestingIcon() }
        let menu = NSMenu()
        for e in trayEntries {
            let label = e["label"] as? String ?? ""
            if let url = e["url"] as? String {
                let item = NSMenuItem(title: label, action: #selector(openEntry(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = e
                menu.addItem(item)
            } else if e["celebrate"] as? Bool == true {
                let item = NSMenuItem(title: label, action: #selector(celebrate), keyEquivalent: "")
                item.target = self
                item.image = checkImage(color: turquoise)
                menu.addItem(item)
            } else {
                let item = NSMenuItem(title: label, action: nil, keyEquivalent: "")
                item.isEnabled = false
                menu.addItem(item)
            }
        }
        if !trayEntries.isEmpty { menu.addItem(.separator()) }
        menu.addItem(withTitle: "Check now", action: #selector(checkNow), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Open PR radar", action: #selector(showWindow), keyEquivalent: "").target = self
        let login = NSMenuItem(title: "Open at login", action: #selector(toggleLogin(_:)), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit PR radar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        statusItem.menu = menu
    }

    @objc func openEntry(_ sender: NSMenuItem) {
        let e = sender.representedObject as? [String: Any]
        if let s = e?["url"] as? String, let u = URL(string: s), u.scheme == "https" {
            NSWorkspace.shared.open(u)
            markRead(e?["id"] as? String)
        }
    }

    func markRead(_ id: String?) {
        guard let id else { return }
        web.callAsyncJavaScript(
            "window.prRadar && window.prRadar.markRead(id)", arguments: ["id": id], in: nil, in: .page)
    }

    @objc func toggleLogin(_ sender: NSMenuItem) {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let a = NSAlert()
            a.messageText = "PR radar cannot change the login item"
            a.informativeText = error.localizedDescription
            a.runModal()
        }
        rebuildTray()
    }

    func showRestingIcon() {
        statusItem.button?.image = allClear ? checkImage() : trayImage()
    }

    /// The icon draws itself as a turquoise check while confetti falls from it.
    @objc func celebrate() {
        guard let button = statusItem.button, let host = button.window else { return }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !calm { confetti.burst(from: host.convertToScreen(button.convert(button.bounds, to: nil))) }
        let start = Date()
        checkTimer?.invalidate()
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] t in
            let elapsed = Date().timeIntervalSince(start)
            if elapsed > 5 {
                t.invalidate()
                self?.checkTimer = nil
                self?.showRestingIcon()
            } else if elapsed < 0.8 {
                self?.statusItem.button?.image = checkImage(progress: calm ? 1 : min(1, elapsed / 0.7), color: turquoise)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        checkTimer = timer
    }

    // "open prradar://celebrate" plays the celebration.
    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.host == "celebrate" }) { celebrate() }
    }

    func trayImage() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            let s: CGFloat = 0.5
            let path = NSBezierPath()
            path.lineWidth = 1.6
            path.lineCapStyle = .round
            for (x, y) in [(10.0, 8.0), (10.0, 28.0), (26.0, 28.0)] {
                path.appendOval(in: NSRect(x: (x - 4) * s, y: (y - 4) * s, width: 8 * s, height: 8 * s))
            }
            path.move(to: NSPoint(x: 10 * s, y: 12 * s))
            path.line(to: NSPoint(x: 10 * s, y: 24 * s))
            path.move(to: NSPoint(x: 26 * s, y: 24 * s))
            path.line(to: NSPoint(x: 26 * s, y: 14 * s))
            path.curve(
                to: NSPoint(x: 20 * s, y: 8 * s), controlPoint1: NSPoint(x: 26 * s, y: 10 * s),
                controlPoint2: NSPoint(x: 24 * s, y: 8 * s))
            path.line(to: NSPoint(x: 16 * s, y: 8 * s))
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        img.isTemplate = true
        return img
    }

    func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "About PR radar", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide PR radar", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit PR radar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let viewItem = NSMenuItem()
        let view = NSMenu(title: "View")
        view.addItem(withTitle: "Check Now", action: #selector(checkNow), keyEquivalent: "r").target = self
        viewItem.submenu = view
        main.addItem(viewItem)

        let winItem = NSMenuItem()
        let win = NSMenu(title: "Window")
        win.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
        winItem.submenu = win
        main.addItem(winItem)
        NSApp.windowsMenu = win
        return main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
