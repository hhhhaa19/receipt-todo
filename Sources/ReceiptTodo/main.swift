import AppKit
import SwiftUI
import Combine
import ServiceManagement

// MARK: - Command line options (mostly for demos / screenshots)

struct Options {
    var dataDir: URL?
    var demo = false
    var theme: PaperTheme?
    var level: WidgetLevel?
    var printWindowID = false
    var demoTear: String?
    var demoTearAfter: Double = 1.5
    var slowTear: Double?
    var topLeft: CGPoint?
    var writeSound: String?
    var writeIcon: String?
    var openNewspaper = false
    var wallpaperPalette: [String]?

    static func parse(_ args: [String]) -> Options {
        var o = Options()
        var i = 1
        func next() -> String? { i += 1; return i < args.count ? args[i] : nil }
        while i < args.count {
            switch args[i] {
            case "--data-dir": if let v = next() { o.dataDir = URL(fileURLWithPath: v) }
            case "--demo": o.demo = true
            case "--theme": o.theme = next().flatMap(PaperTheme.init(rawValue:))
            case "--level": o.level = next().flatMap(WidgetLevel.init(rawValue:))
            case "--print-window-id": o.printWindowID = true
            case "--demo-tear": o.demoTear = next()
            case "--demo-tear-after": o.demoTearAfter = next().flatMap(Double.init) ?? 1.5
            case "--slow-tear": o.slowTear = next().flatMap(Double.init)
            case "--position":
                if let v = next() {
                    let parts = v.split(separator: ",").compactMap { Double($0) }
                    if parts.count == 2 { o.topLeft = CGPoint(x: parts[0], y: parts[1]) }
                }
            case "--write-sound": o.writeSound = next()
            case "--write-icon": o.writeIcon = next()
            case "--open-newspaper": o.openNewspaper = true
            case "--wallpaper-palette":   // ids / image paths to analyse, or none for the current wallpaper
                o.wallpaperPalette = Array(args[(i + 1)...]); i = args.count
            case "--slow-unfold": NewspaperController.unfoldDuration = next().flatMap(Double.init) ?? 0.75
            default: break
            }
            i += 1
        }
        if o.dataDir == nil, let env = ProcessInfo.processInfo.environment["RECEIPT_TODO_DATA_DIR"] {
            o.dataDir = URL(fileURLWithPath: env)
        }
        return o
    }

    static func defaultDataDir() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("ReceiptTodo", isDirectory: true)
    }
}

let demoItems: [TodoItem] = [
    TodoItem(period: .morning, time: "07:30", text: "晨跑 3km", done: true),
    TodoItem(period: .morning, time: "09:00", text: "回复项目邮件", done: true),
    TodoItem(period: .morning, time: "11:00", text: "整理周报 weekly notes", done: true),
    TodoItem(period: .afternoon, time: "14:00", text: "组会 group meeting", done: true),
    TodoItem(period: .afternoon, time: "16:30", text: "取快递 + 买咖啡豆", done: false),
    TodoItem(period: .afternoon, time: nil, text: "读论文第 3 节", done: false, carried: true),
    TodoItem(period: .evening, time: "19:00", text: "做饭：番茄炒蛋", done: false),
    TodoItem(period: .evening, time: "21:30", text: "背 20 个单词", done: false),
    // Typed by hand; the sample brief has the same 21:00 calendar event, which should merge into this line.
    TodoItem(period: .evening, time: "21:00", text: "Reading club（读书会）", done: false),
]

// MARK: - Window

final class WidgetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class WidgetController: NSObject, NSWindowDelegate {
    let panel: WidgetPanel
    private let store: TodoStore
    private var contentHeight: CGFloat = 400
    private var shrinkWork: DispatchWorkItem?
    private var bag = Set<AnyCancellable>()
    private let posKey = "widgetTopLeft"
    /// Called when the widget moves or its content height changes.
    var onFrameChange: (() -> Void)?
    var receiptHeight: CGFloat { contentHeight }

    init(store: TodoStore, topLeft: CGPoint?) {
        self.store = store
        panel = WidgetPanel(contentRect: NSRect(x: 0, y: 0, width: Layout.windowWidth, height: 500),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.title = "Receipt Todo"
        panel.delegate = self

        installContent(vibrant: store.settings.style == .vibrant)

        // Position: explicit > remembered > top-right of the main screen.
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var tl = CGPoint(x: screen.maxX - Layout.windowWidth - 24, y: screen.maxY - 24)
        if let s = UserDefaults.standard.string(forKey: posKey) {
            let p = NSPointFromString(s)
            if NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -50, dy: -50).contains(p) }) { tl = p }
        }
        if let t = topLeft {   // given in top-left-origin screen coords
            let full = NSScreen.screens.first?.frame ?? screen
            tl = CGPoint(x: t.x, y: full.maxY - t.y)
        }
        panel.setFrameTopLeftPoint(tl)

        applyLevel(store.settings.level)
        store.$settings.map(\.style).removeDuplicates().dropFirst()
            .sink { [weak self] in self?.installContent(vibrant: $0 == .vibrant) }.store(in: &bag)
        store.$wallpaper.combineLatest(store.$settings.map(\.style))
            .sink { [weak self] _ in DispatchQueue.main.async { self?.updateVibrantAppearance() } }.store(in: &bag)
        store.$settings.map(\.level).removeDuplicates().dropFirst()
            .sink { [weak self] in self?.applyLevel($0) }.store(in: &bag)
        store.$isTearing.removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.resize(); self?.updateVibrantMask() } }.store(in: &bag)
    }

    private var vibrantContainer: VibrantContainer?

    /// Plain SwiftUI host, or (融合·系统) the host inside a vibrancy container.
    private func installContent(vibrant: Bool) {
        let make: (CGFloat) -> Void = { [weak self] h in self?.contentHeightChanged(h) }
        let root = WidgetRoot(store: store, onHeight: make)
        let frame = panel.contentView?.frame ?? NSRect(x: 0, y: 0, width: Layout.windowWidth, height: 500)
        if vibrant {
            let host = VibrantHostingView(rootView: root)
            host.sizingOptions = []
            host.frame = frame
            let c = VibrantContainer(content: host)
            vibrantContainer = c
            panel.contentView = c
            updateVibrantAppearance()
        } else {
            let host = NSHostingView(rootView: root)
            host.sizingOptions = []
            vibrantContainer = nil
            panel.contentView = host
        }
    }

    private func updateVibrantAppearance() {
        guard let c = vibrantContainer else { return }
        c.setDark(store.receiptTheme.glass?.dark ?? false)
        updateVibrantMask()
    }

    /// Mask the vibrancy backdrop to the receipt; open it up while a strip is falling.
    private func updateVibrantMask() {
        guard let c = vibrantContainer else { return }
        if store.isTearing { c.receiptRect = nil; return }
        let h = max(0, contentHeight - Layout.margin * 2)
        c.receiptRect = CGRect(x: Layout.margin, y: Layout.margin, width: Layout.receiptWidth, height: h)
    }

    func applyLevel(_ level: WidgetLevel) {
        switch level {
        case .desktop:
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        case .normal:
            panel.level = .normal
            panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenNone]
        case .floating:
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]
        }
        if panel.isVisible { panel.orderFrontRegardless() }
    }

    private func contentHeightChanged(_ h: CGFloat) {
        contentHeight = ceil(h)
        resize()
        updateVibrantMask()
        onFrameChange?()
    }

    /// Grow immediately; shrink a moment later so closing-up animations aren't clipped.
    private func resize() {
        let target = contentHeight + (store.isTearing ? 360 : 0)
        shrinkWork?.cancel()
        if target >= panel.frame.height {
            setHeight(target)
        } else {
            let work = DispatchWorkItem { [weak self] in self?.setHeight(target) }
            shrinkWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
        }
    }

    private func setHeight(_ h: CGFloat) {
        var f = panel.frame
        guard abs(f.height - h) > 0.5 else { return }
        let top = f.maxY
        f.size.height = h
        f.origin.y = top - h
        panel.setFrame(f, display: true)
    }

    func windowDidMove(_ notification: Notification) {
        let tl = CGPoint(x: panel.frame.minX, y: panel.frame.maxY)
        UserDefaults.standard.set(NSStringFromPoint(tl), forKey: posKey)
        onFrameChange?()
    }
}

struct WidgetRoot: View {
    @ObservedObject var store: TodoStore
    let onHeight: (CGFloat) -> Void

    var body: some View {
        ReceiptView(store: store)
            .fixedSize(horizontal: false, vertical: true)
            .background(
                GeometryReader { g in
                    Color.clear.onChange(of: g.size.height, initial: true) { _, h in onHeight(h) }
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - App delegate (menu bar)

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let options: Options
    var store: TodoStore!
    var widget: WidgetController!
    var briefWatcher: BriefWatcher!
    var wallpaperWatcher: WallpaperWatcher!
    var newspaper: NewspaperController!
    private var bag = Set<AnyCancellable>()
    var statusItem: NSStatusItem!

    init(options: Options) { self.options = options }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let s = options.slowTear { TearTiming.fall = s }
        store = TodoStore(directory: options.dataDir ?? Options.defaultDataDir())
        if options.demo { store.load(demo: demoItems, number: 42) }
        if let t = options.theme { store.settings.theme = t }
        if let l = options.level { store.settings.level = l }

        let dataDir = options.dataDir ?? Options.defaultDataDir()
        briefWatcher = BriefWatcher(url: dataDir.appendingPathComponent("brief.json"), store: store)
        briefWatcher.start()

        newspaper = NewspaperController(store: store)
        store.newspaperRequests.sink { [weak self] in self?.newspaper.toggle() }.store(in: &bag)

        widget = WidgetController(store: store, topLeft: options.topLeft)
        wallpaperWatcher = WallpaperWatcher(store: store)
        wallpaperWatcher.placement = { [weak self] in
            guard let p = self?.widget.panel, let screen = p.screen ?? NSScreen.main else { return nil }
            // The receipt itself, without the transparent shadow margin / tear room.
            let f = p.frame
            let h = max(40, (self?.widget.receiptHeight ?? f.height) - Layout.margin * 2)
            let r = CGRect(x: f.minX + Layout.margin, y: f.maxY - Layout.margin - h,
                           width: Layout.receiptWidth, height: h)
            return (r, screen.frame)
        }
        widget.onFrameChange = { [weak self] in self?.wallpaperWatcher.widgetMoved() }
        wallpaperWatcher.start()
        if store.settings.visible || options.demo { widget.panel.orderFrontRegardless() }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = statusItem.button {
            let img = NSImage(systemSymbolName: "scroll", accessibilityDescription: "Receipt Todo")
                ?? NSImage(systemSymbolName: "list.bullet.rectangle", accessibilityDescription: "Receipt Todo")
            img?.isTemplate = true
            b.image = img
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        // New day → fresh receipt.
        let nc = NotificationCenter.default
        nc.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            self?.store.rolloverIfNeeded()
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.store.rolloverIfNeeded()
        }

        if options.printWindowID {
            print("WINDOW_ID=\(widget.panel.windowNumber)")
            fflush(stdout)
        }
        if options.openNewspaper {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.newspaper.unfold()
                if let n = self?.newspaper.windowNumber { print("NEWS_WINDOW_ID=\(n)"); fflush(stdout) }
            }
        }
        if let name = options.demoTear {
            let strip: StripID? = name == "brief" ? .brief : Period(rawValue: name).map { .period($0) }
            DispatchQueue.main.asyncAfter(deadline: .now() + options.demoTearAfter) { [weak self] in
                if let strip { self?.store.tearRequests.send(strip) }
            }
        }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        store.rolloverIfNeeded()
        menu.removeAllItems()
        let s = store.settings

        let visible = widget.panel.isVisible
        menu.addItem(item(visible ? "隐藏小票 Hide Receipt" : "显示小票 Show Receipt", #selector(toggleVisible), key: ""))
        let paper = item(newspaper.isOpen ? "折起今日简报 Fold Daily Brief" : "展开今日简报 Unfold Daily Brief",
                         #selector(toggleNewspaper))
        if case .loaded = store.brief {} else { paper.isEnabled = false }
        menu.addItem(paper)
        menu.addItem(.separator())

        menu.addItem(header("纸张 Paper"))
        for t in PaperTheme.allCases {
            let i = item(t.label, #selector(setTheme(_:)))
            i.representedObject = t.rawValue
            i.state = s.theme == t ? .on : .off
            menu.addItem(i)
        }
        menu.addItem(header("样式 Style"))
        for st in WidgetStyle.allCases {
            let i = item(st.label, #selector(setStyle(_:)))
            i.representedObject = st.rawValue
            i.state = s.style == st ? .on : .off
            menu.addItem(i)
        }
        let follow = item("跟随壁纸配色 Match Wallpaper Colors", #selector(toggleFollowWallpaper))
        follow.state = s.followWallpaper ? .on : .off
        menu.addItem(follow)
        menu.addItem(header("位置 Window"))
        for l in WidgetLevel.allCases {
            let i = item(l.label, #selector(setLevel(_:)))
            i.representedObject = l.rawValue
            i.state = s.level == l ? .on : .off
            menu.addItem(i)
        }
        menu.addItem(.separator())

        let completed = Period.allCases.filter { store.isComplete($0) && !store.isTorn($0) }
        let tearAll = item("撕掉已完成的段 Tear Completed Sections", #selector(tearCompleted))
        tearAll.isEnabled = !completed.isEmpty
        menu.addItem(tearAll)
        let restore = item("恢复撕掉的段 Restore Torn Sections", #selector(restoreTorn))
        restore.isEnabled = !store.today.torn.isEmpty || store.today.briefTorn != nil
        menu.addItem(restore)
        menu.addItem(item("打印新小票 Start New Receipt", #selector(newReceipt)))

        // History
        let histItem = NSMenuItem(title: "历史小票 History", action: nil, keyEquivalent: "")
        let hist = NSMenu()
        if store.history.isEmpty {
            let e = NSMenuItem(title: "还没有历史 No history yet", action: nil, keyEquivalent: "")
            e.isEnabled = false
            hist.addItem(e)
        } else {
            for h in store.history.prefix(30) {
                let pct = h.total == 0 ? 0 : Int(Double(h.done) / Double(h.total) * 100)
                let e = NSMenuItem(title: "\(h.date)  NO.\(String(format: "%04d", h.number))   \(h.done)/\(h.total)  \(pct)%",
                                   action: nil, keyEquivalent: "")
                e.isEnabled = false
                hist.addItem(e)
            }
        }
        histItem.submenu = hist
        menu.addItem(histItem)
        menu.addItem(.separator())

        let carry = item("未完成的带到明天 Carry Over Unfinished", #selector(toggleCarry))
        carry.state = s.carryOver ? .on : .off
        menu.addItem(carry)
        let auto = item("合并日历到今天 Merge Calendar into Day", #selector(toggleAutoAdd))
        auto.state = s.autoAddBrief ? .on : .off
        menu.addItem(auto)
        let sound = item("撕纸音效 Tear Sound", #selector(toggleSound))
        sound.state = s.sound ? .on : .off
        menu.addItem(sound)
        let login = item("开机启动 Launch at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(item("打开数据文件夹 Show Data Folder", #selector(showData)))
        menu.addItem(item("退出 Quit", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.target = self
        return i
    }

    private func header(_ title: String) -> NSMenuItem {
        if #available(macOS 14.0, *) { return NSMenuItem.sectionHeader(title: title) }
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: ""); i.isEnabled = false; return i
    }

    @objc func toggleVisible() {
        if widget.panel.isVisible { widget.panel.orderOut(nil) } else { widget.panel.orderFrontRegardless() }
        store.settings.visible = widget.panel.isVisible
    }
    @objc func setTheme(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let t = PaperTheme(rawValue: raw) { store.settings.theme = t }
    }
    @objc func setLevel(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let l = WidgetLevel(rawValue: raw) { store.settings.level = l }
    }
    @objc func tearCompleted() {
        let completed = Period.allCases.filter { store.isComplete($0) && !store.isTorn($0) }
        for (n, p) in completed.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(n) * 0.35) { [weak self] in
                self?.store.tearRequests.send(.period(p))
            }
        }
    }
    @objc func restoreTorn() { store.restoreTorn() }
    @objc func newReceipt() { store.startNewReceipt() }
    @objc func toggleCarry() { store.settings.carryOver.toggle() }
    @objc func toggleSound() { store.settings.sound.toggle() }
    @objc func setStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let st = WidgetStyle(rawValue: raw) else { return }
        withAnimation(.easeInOut(duration: 0.6)) { store.settings.style = st }
    }
    @objc func toggleFollowWallpaper() {
        withAnimation(.easeInOut(duration: 0.8)) { store.settings.followWallpaper.toggle() }
        if store.settings.followWallpaper { wallpaperWatcher.refresh() }
    }
    @objc func toggleNewspaper() { newspaper.toggle() }
    @objc func toggleAutoAdd() {
        store.settings.autoAddBrief.toggle()
        store.applyBriefAutoAdd()
    }
    @objc func toggleLogin() {
        let svc = SMAppService.mainApp
        do {
            if svc.status == .enabled { try svc.unregister() } else { try svc.register() }
        } catch {
            let a = NSAlert()
            a.messageText = "无法设置开机启动 Couldn't change Launch at Login"
            a.informativeText = "\(error.localizedDescription)\n\n请把 ReceiptTodo.app 放到“应用程序”文件夹后再试，或在 系统设置 › 通用 › 登录项 中手动添加。\nMove ReceiptTodo.app into /Applications and try again, or add it in System Settings › General › Login Items."
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
        }
    }
    @objc func showData() {
        NSWorkspace.shared.open(options.dataDir ?? Options.defaultDataDir())
    }
    @objc func quit() { NSApp.terminate(nil) }
}

// MARK: - Entry point

let options = Options.parse(CommandLine.arguments)
if let path = options.writeSound {
    // --write-sound out.wav [count]: count > 1 writes out-1.wav … out-N.wav (the in-app variants)
    let count = CommandLine.arguments.firstIndex(of: "--write-sound").flatMap {
        $0 + 2 < CommandLine.arguments.count ? Int(CommandLine.arguments[$0 + 2]) : nil } ?? 1
    for k in 0..<count {
        let out = count == 1 ? path : path.replacingOccurrences(of: ".wav", with: "-\(k + 1).wav")
        try? TearSound.makeWAV(seed: 0x7EA2 &+ UInt64(k) &* 0x9E37).write(to: URL(fileURLWithPath: out))
    }
    exit(0)
}
if let targets = options.wallpaperPalette {
    MainActor.assumeIsolated { printWallpaperPalettes(targets) }
    exit(0)
}
if let dir = options.writeIcon {
    MainActor.assumeIsolated { writeIconset(to: dir) }
    exit(0)
}
let app = NSApplication.shared
let delegate = AppDelegate(options: options)
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
