import SwiftUI
import AppKit

enum Layout {
    static let receiptWidth: CGFloat = 292
    static let margin: CGFloat = 18          // transparent room for the shadow
    static let pad: CGFloat = 16             // inner text padding
    static var windowWidth: CGFloat { receiptWidth + margin * 2 }
}

enum TearTiming {
    /// Duration of the fall; `--slow-tear` stretches it for screenshots.
    static var fall: Double = 0.8
}

// MARK: - Receipt

struct ReceiptView: View {
    @ObservedObject var store: TodoStore
    @Local private var peel: [StripID: CGFloat] = [:]
    @Local private var fall: [StripID: CGFloat] = [:]

    private var theme: Theme { store.receiptTheme }
    private var kraft: Bool { store.settings.theme == .kraft }

    var body: some View {
        VStack(spacing: 0) {
            HeaderStrip(store: store, theme: theme, kraft: kraft)
            if store.showsBrief {
                BriefStrip(store: store, theme: theme, kraft: kraft,
                           peel: peel[.brief] ?? 0, fall: fall[.brief] ?? 0,
                           onHover: { hoverTear(.brief, $0) },
                           onTear: { animateTear(.brief) })
                    .zIndex(lifted(.brief) ? 10 : 0)
                    .transition(.opacity)
            }
            ForEach(store.visiblePeriods) { p in
                let id = StripID.period(p)
                SectionStrip(
                    store: store, period: p, theme: theme, kraft: kraft,
                    peel: peel[id] ?? 0, fall: fall[id] ?? 0,
                    onHover: { hoverTear(id, $0) },
                    onTear: { animateTear(id) }
                )
                .zIndex(lifted(id) ? 10 : 0)
                .transition(.opacity)
            }
            if store.visiblePeriods.isEmpty {
                AllClearStrip(theme: theme, kraft: kraft)
                    .transition(.opacity)
            }
            FooterStrip(store: store, theme: theme, kraft: kraft)
        }
        .foregroundStyle(theme.ink)
        .frame(width: Layout.receiptWidth)
        .modifier(SheetShadow(glass: theme.glass != nil, none: theme.glass?.blend == true || theme.glass?.vibrant == true))
        .padding(Layout.margin)
        .onReceive(store.tearRequests) { animateTear($0) }
    }

    private func lifted(_ id: StripID) -> Bool { (fall[id] ?? 0) > 0 || (peel[id] ?? 0) > 0 }

    /// Hovering the tear line lifts the strip a hair, as a hint that a click tears it.
    private func hoverTear(_ id: StripID, _ on: Bool) {
        guard fall[id] == nil else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { peel[id] = on ? 0.12 : 0 }
    }

    private func springBack(_ id: StripID) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { peel[id] = 0 }
    }

    /// A torn section counts as finished, so tearing one with open tasks asks first.
    private func confirmTear(_ p: Period) -> Bool {
        let n = store.unfinishedCount(p)
        guard n > 0 else { return true }
        let alert = NSAlert()
        alert.messageText = "还有 \(n) 项没完成，撕掉就算完成？"
        alert.informativeText = "\(p.zh) \(p.en): \(n) unfinished. Tearing marks them done."
        alert.addButton(withTitle: "撕掉算完成")
        alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func animateTear(_ id: StripID) {
        guard fall[id] == nil, !store.isTorn(id) else { return }
        if case .period(let p) = id, !confirmTear(p) {
            springBack(id)
            return
        }
        store.isTearing = true
        if store.settings.sound { TearSound.play() }
        if peel[id] == nil { peel[id] = 0 }
        fall[id] = 0
        // Let the window grow for the falling strip before it starts moving.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
            withAnimation(.easeIn(duration: TearTiming.fall)) {
                peel[id] = 1
                fall[id] = 1
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + TearTiming.fall + 0.05) {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
                store.tear(id)
                peel[id] = nil
                fall[id] = nil
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                if fall.isEmpty { store.isTearing = false }
            }
        }
    }
}

// MARK: - Tear effect

/// Peel (hover hint, then the start of the tear) and fall. Animatable so the
/// non-linear fall curve is evaluated every frame.
struct TearEffect: ViewModifier, Animatable {
    var peel: CGFloat
    var fall: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(peel, fall) }
        set { peel = newValue.first; fall = newValue.second }
    }

    func body(content: Content) -> some View {
        let fadeStart: CGFloat = 0.72
        let opacity = fall < fadeStart ? 1 : max(0, 1 - (fall - fadeStart) / (1 - fadeStart))
        content
            .rotation3DEffect(.degrees(Double(peel * 24 + fall * 48)),
                              axis: (x: 1, y: Double(0.15 + fall * 0.5), z: 0),
                              anchor: .top, perspective: 0.5)
            .rotationEffect(.degrees(Double(-2.5 * peel + 15 * fall)), anchor: .topLeading)
            .offset(x: 22 * fall, y: 5 * peel + 330 * fall * fall)
            .scaleEffect(1 - 0.06 * fall)
            .shadow(color: .black.opacity(peel + fall > 0 ? 0.25 : 0),
                    radius: 4 + 10 * fall, x: 0, y: 3 + 10 * fall)
            .opacity(Double(opacity))
    }
}

// MARK: - Tearable strip pieces

/// Paper background, perforation and peel/fall transform shared by every
/// strip that can be torn off (day sections and the daily brief).
struct TearableStrip: ViewModifier {
    let theme: Theme
    let kraft: Bool
    let seed: UInt64
    let peel: CGFloat
    let fall: CGFloat

    func body(content: Content) -> some View {
        let detached = fall > 0
        content
            .modifier(TextHalo(theme: theme))
            .background {
                let shape = PaperShape(top: detached ? .ragged : .straight,
                                       bottom: detached ? .ragged : .straight,
                                       notchTop: !detached, notchBottom: !detached,
                                       seed: 7 + seed)
                ZStack {
                    SheetFill(theme: theme, kraft: kraft, seed: 100 + seed, shape: shape, solid: detached)
                    // curl shading while peeling / falling
                    LinearGradient(colors: [.clear, .black.opacity(Double(0.10 * peel + 0.12 * fall))],
                                   startPoint: .center, endPoint: .bottom)
                        .clipShape(shape)
                }
            }
            .overlay(alignment: .bottom) {
                if !detached { Perforation(color: theme.faint).padding(.horizontal, 7) }
            }
            .modifier(TearEffect(peel: peel, fall: fall))
    }
}

/// The full-width row that sits on a strip's perforation: one click tears the
/// strip off. It is its own row below the tasks and the add line, so clicking a
/// task never reaches it.
struct TearHandle: View {
    let theme: Theme
    let complete: Bool
    let completeLabel: String
    let onHover: (Bool) -> Void
    let onTear: () -> Void
    @Local private var hover = false

    var body: some View {
        Button(action: onTear) {
            HStack(spacing: 4) {
                if complete {
                    Text(completeLabel)
                        .font(.receipt(9, .semibold))
                } else if hover {
                    Text("点击沿虚线撕下 CLICK TO TEAR")
                        .font(.receipt(9))
                        .foregroundStyle(theme.faint)
                }
                Spacer()
                Text("✂︎")
                    .font(.system(size: complete || hover ? 13 : 11))
                    .foregroundStyle(complete || hover ? theme.ink : theme.faint)
                    .rotationEffect(.degrees(-90))
            }
            // Tall enough to reach down over the perforation itself.
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("撕下 TEAR")
        .onHover { h in
            hover = h
            onHover(h)
            if h { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
    }
}

// MARK: - Header

struct HeaderStrip: View {
    @ObservedObject var store: TodoStore
    let theme: Theme
    let kraft: Bool

    private static let dateF: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy/MM/dd"; return f
    }()
    private static let enDay: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US"); f.dateFormat = "EEE"; return f
    }()
    private static let zhDay: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "EEEE"; return f
    }()

    var body: some View {
        let date = Day.date(store.today.date) ?? Date()
        let doy = Calendar.current.ordinality(of: .day, in: .year, for: date) ?? 1
        VStack(spacing: 5) {
            VStack(spacing: 3) {
                Text("✦ LITTLE STEPS STORE ✦")
                    .font(.receipt(13, .bold))
                    .tracking(1)
                Text("小 步 商 店")
                    .font(.system(size: 17, weight: .heavy, design: .serif))
                    .tracking(4)
                Text("今日待办 · TO-DO RECEIPT")
                    .font(.receipt(10))
                    .foregroundStyle(theme.faint)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 14)

            Rule(color: theme.faint).padding(.vertical, 3)

            VStack(spacing: 2) {
                row("NO. \(String(format: "%04d", store.today.number))", Self.dateF.string(from: date))
                row("\(Self.enDay.string(from: date).uppercased()) \(Self.zhDay.string(from: date))",
                    "DAY \(doy)")
                row("收银 CASHIER", "你自己 YOU")
            }
            .font(.receipt(11))

            Rule(color: theme.faint).padding(.vertical, 3)
            HStack {
                Text("ITEM 项目")
                Spacer()
                Text("STATUS")
            }
            .font(.receipt(10))
            .foregroundStyle(theme.faint)
            .padding(.bottom, 4)
        }
        .padding(.horizontal, Layout.pad)
        .padding(.top, PaperShape.tooth)
        .padding(.bottom, 4)
        // The whole header drags the widget (it has no other controls); the ⋯ menu sits above.
        .overlay(WindowDragArea())
        .overlay(alignment: .topTrailing) {
            WidgetMenu(store: store, theme: theme).offset(x: 6 - Layout.pad, y: 6 + PaperShape.tooth)
        }
        .modifier(TextHalo(theme: theme))
        .background(
            SheetFill(theme: theme, kraft: kraft, seed: 11, shape: PaperShape(top: .zigzag, bottom: .straight, notchBottom: true))
        )
        .overlay(alignment: .bottom) { Perforation(color: theme.faint).padding(.horizontal, 7) }
    }

    private func row(_ l: String, _ r: String) -> some View {
        HStack { Text(l); Spacer(); Text(r) }
    }
}

// MARK: - Section strip

struct SectionStrip: View {
    @ObservedObject var store: TodoStore
    let period: Period
    let theme: Theme
    let kraft: Bool
    let peel: CGFloat
    let fall: CGFloat
    let onHover: (Bool) -> Void
    let onTear: () -> Void

    @Local private var adding = false
    @Local private var draft = ""
    @FocusState private var addFocused: Bool

    var body: some View {
        let items = store.items(in: period)
        let complete = store.isComplete(period)
        VStack(alignment: .leading, spacing: 5) {
            // Section title
            HStack(spacing: 6) {
                Text(period.code)
                    .font(.receipt(10, .bold))
                    .foregroundStyle(theme.paper)
                    .frame(width: 15, height: 15)
                    .background(RoundedRectangle(cornerRadius: 2).fill(theme.ink))
                Text("\(period.zh) \(period.en)").font(.receipt(12, .bold))
                Spacer()
                let counted = items.filter { !$0.isReminder }
                Text("\(counted.filter(\.done).count)/\(counted.count)")
                    .font(.receipt(11))
                    .foregroundStyle(theme.faint)
            }
            .padding(.top, 10)

            if items.isEmpty && !adding {
                Text("— 空 EMPTY —")
                    .font(.receipt(10))
                    .foregroundStyle(theme.faint)
                    .frame(maxWidth: .infinity)
            }

            ForEach(items) { item in
                TodoRow(item: item, theme: theme, store: store)
            }

            // Add line
            if adding {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("[+]").font(.receipt(12)).foregroundStyle(theme.faint)
                    TextField("", text: $draft, prompt: Text("09:30 新待办…").foregroundStyle(theme.faint))
                        .textFieldStyle(.plain)
                        .font(.receipt(12))
                        .focused($addFocused)
                        .onSubmit(commitAdd)
                        .onExitCommand { adding = false; draft = "" }
                }
            } else {
                Text("+ 添加 ADD")
                    .font(.receipt(10))
                    .foregroundStyle(theme.faint)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        adding = true
                        focusWidgetWindow()
                        DispatchQueue.main.async { addFocused = true }
                    }
            }

            TearHandle(theme: theme, complete: complete,
                       completeLabel: "本段完成 · 点击撕下 TEAR",
                       onHover: onHover, onTear: onTear)
        }
        .padding(.horizontal, Layout.pad)
        .modifier(TearableStrip(theme: theme, kraft: kraft,
                                seed: UInt64(period.code.utf8.first!), peel: peel, fall: fall))
        .onChange(of: addFocused) { _, focused in
            if !focused && draft.isEmpty { adding = false }
        }
    }

    private func commitAdd() {
        let text = draft.trimmingCharacters(in: .whitespaces)
        if text.isEmpty {
            adding = false
        } else {
            store.add(text, to: period)
            draft = ""
            DispatchQueue.main.async { addFocused = true }   // keep typing the next one
        }
    }

}

// MARK: - Row

struct TodoRow: View {
    let item: TodoItem
    let theme: Theme
    @ObservedObject var store: TodoStore

    @Local private var editing = false
    @Local private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(item.isReminder ? (item.done ? "(×)" : "( )") : (item.done ? "[×]" : "[ ]"))
                .font(.receipt(item.isReminder ? 11 : 12, .semibold))
                .foregroundStyle(item.isReminder ? theme.faint : theme.ink)
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(.easeOut(duration: 0.18)) { store.toggle(item.id) } }
            Text(item.time ?? "--:--")
                .font(.receipt(11))
                .foregroundStyle(theme.faint)
            if editing {
                TextField("", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.receipt(12))
                    .focused($focused)
                    .onSubmit { store.update(item.id, raw: draft); editing = false }
                    .onExitCommand { editing = false }
                    .onChange(of: focused) { _, f in if !f { editing = false } }
            } else {
                Text(item.text)
                    .font(.receipt(item.isReminder ? 11 : 12))
                    .strikethrough(item.done, color: theme.ink)
                    .foregroundStyle(item.done || item.isReminder ? theme.faint : theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .onTapGesture(count: 2) { beginEdit() }
            }
            Spacer(minLength: 4)
            if let url = item.url {
                Text("↗")
                    .font(.receipt(10))
                    .foregroundStyle(theme.faint)
                    .contentShape(Rectangle())
                    .onTapGesture { openBriefURL(url) }
                    .help(url)
            }
            Text(item.isReminder ? "提醒" : (item.done ? "OK" : (item.carried ? "↻" : "··")))
                .font(.receipt(item.isReminder ? 8 : 10, item.done && !item.isReminder ? .bold : .regular))
                .foregroundStyle(item.done && !item.isReminder ? theme.ink : theme.faint)
                .help(item.isReminder ? "提醒，不计入完成率 Reminder, not counted"
                      : (item.carried ? "昨天带过来的 carried over" : ""))
        }
        .contextMenu {
            Button(item.done ? "标为未完成 Mark Undone" : "标为完成 Mark Done") { store.toggle(item.id) }
            Button("编辑 Edit") { beginEdit() }
            Menu("移到 Move to") {
                ForEach(Period.allCases.filter { $0 != item.period }) { p in
                    Button("\(p.zh) \(p.en)") { store.move(item.id, to: p) }
                }
            }
            Divider()
            Button("删除 Delete", role: .destructive) { store.delete(item.id) }
        }
    }

    private func beginEdit() {
        draft = (item.time.map { $0 + " " } ?? "") + item.text
        editing = true
        focusWidgetWindow()
        DispatchQueue.main.async { focused = true }
    }
}

// MARK: - All clear

struct AllClearStrip: View {
    let theme: Theme
    let kraft: Bool
    var body: some View {
        VStack(spacing: 4) {
            Text("全部撕完 ALL CLEAR")
                .font(.receipt(13, .bold))
            Text("今天的小票只剩票根啦")
                .font(.receipt(10))
                .foregroundStyle(theme.faint)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .overlay(WindowDragArea())   // no controls here: the whole strip drags the widget
        .modifier(TextHalo(theme: theme))
        .background(
            SheetFill(theme: theme, kraft: kraft, seed: 300, shape: PaperShape(notchTop: true, notchBottom: true))
        )
        .overlay(alignment: .bottom) { Perforation(color: theme.faint).padding(.horizontal, 7) }
    }
}

// MARK: - Footer

struct FooterStrip: View {
    @ObservedObject var store: TodoStore
    let theme: Theme
    let kraft: Bool

    var body: some View {
        let total = store.totalCount, done = store.doneCount
        let pct = Int((store.completion * 100).rounded())
        VStack(spacing: 4) {
            Rule(color: theme.faint, dash: [1, 0], double: true).padding(.top, 12)
            VStack(spacing: 2) {
                line("合计 ITEMS", "\(total)")
                line("已完成 DONE", "\(done)")
                line("待完成 LEFT", "\(total - done)")
                if !store.today.torn.isEmpty {
                    line("已撕下 TORN", "\(store.today.torn.count)/3 段")
                }
            }
            .font(.receipt(11))
            Rule(color: theme.faint).padding(.vertical, 2)
            HStack {
                Text("完成率 RATE").font(.receipt(12, .bold))
                Spacer()
                Text(bar(store.completion)).font(.receipt(10)).foregroundStyle(theme.faint)
                Text("\(pct)%").font(.receipt(12, .bold))
            }
            .overlay {
                if total > 0 && done == total {
                    Text("已结清 · ALL DONE")
                        .font(.receipt(13, .heavy))
                        .foregroundStyle(theme.stamp)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(theme.stamp, lineWidth: 2))
                        .rotationEffect(.degrees(-9))
                        .opacity(0.82)
                        .offset(x: -18, y: 4)
                        .allowsHitTesting(false)
                }
            }

            Barcode(value: "\(store.today.date)-\(store.today.number)", color: theme.ink.opacity(0.85))
                .frame(height: 34)
                .padding(.horizontal, 26)
                .padding(.top, 10)
            Text("*\(store.today.date.replacingOccurrences(of: "-", with: ""))·\(String(format: "%04d", store.today.number))*")
                .font(.receipt(9))
                .tracking(2)
                .foregroundStyle(theme.faint)

            VStack(spacing: 2) {
                Text("做完一件，撕掉一段。").font(.receipt(11, .semibold))
                Text("ONE TASK DONE, ONE STRIP GONE.").font(.receipt(9))
                Text("本票据不可退换 · 时间也是").font(.receipt(9)).foregroundStyle(theme.faint)
            }
            .padding(.top, 6)
            .padding(.bottom, 12)
        }
        .padding(.horizontal, Layout.pad)
        .padding(.bottom, PaperShape.tooth)
        .overlay(WindowDragArea())   // no controls here: the whole strip drags the widget
        .modifier(TextHalo(theme: theme))
        .background(
            SheetFill(theme: theme, kraft: kraft, seed: 999, shape: PaperShape(top: .straight, bottom: .zigzag, notchTop: true))
        )
    }

    private func line(_ l: String, _ r: String) -> some View {
        HStack { Text(l); Spacer(); Text(r) }
    }

    private func bar(_ v: Double) -> String {
        let n = 8, f = Int((v * Double(n)).rounded())
        return String(repeating: "■", count: f) + String(repeating: "□", count: n - f)
    }
}

// MARK: - Small widget menu

struct WidgetMenu: View {
    @ObservedObject var store: TodoStore
    let theme: Theme
    var body: some View {
        Menu {
            Picker("纸张 Paper", selection: $store.settings.theme) {
                ForEach(PaperTheme.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
            Picker("样式 Style", selection: Binding(
                get: { store.settings.style },
                set: { v in withAnimation(.easeInOut(duration: 0.6)) { store.settings.style = v } })) {
                ForEach(WidgetStyle.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
            Toggle("撕纸音效 Tear Sound", isOn: $store.settings.sound)
            Toggle("跟随壁纸配色 Match Wallpaper", isOn: Binding(
                get: { store.settings.followWallpaper },
                set: { v in withAnimation(.easeInOut(duration: 0.8)) { store.settings.followWallpaper = v } }))
            Divider()
            Button("恢复撕掉的段 Restore Torn") { withAnimation { store.restoreTorn() } }
            Button("打印新小票 New Receipt") { withAnimation { store.startNewReceipt() } }
        } label: {
            Text("⋯").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.faint)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("纸张 / 菜单")
    }
}

/// Typing needs the widget to be the key window. It is a non-activating panel,
/// so clicks alone don't always hand it keyboard focus (e.g. at desktop level).
func focusWidgetWindow() {
    NSApp.activate(ignoringOtherApps: true)
    NSApp.windows.first { $0 is WidgetPanel }?.makeKey()
}

// MARK: - Window drag

/// Transparent AppKit view that lets the borderless widget be dragged.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Paper casts a drop shadow from the flattened sheet. Glass can't be flattened
/// (the backdrop blur is a live AppKit view), so it gets a soft shadow shape behind it.
struct SheetShadow: ViewModifier {
    let glass: Bool
    var none = false
    func body(content: Content) -> some View {
        if none {
            content
        } else if glass {
            content.background(
                // Shadow only outside the sheet: draw a shadowed slab, then punch its body out.
                ZStack {
                    Rectangle().fill(Color.black).shadow(color: .black.opacity(0.30), radius: 12, x: 0, y: 6)
                    Rectangle().fill(Color.black).blendMode(.destinationOut)
                }
                .compositingGroup()
                .padding(.vertical, PaperShape.tooth)
                .allowsHitTesting(false)
            )
        } else {
            content
                .compositingGroup()
                .shadow(color: .black.opacity(0.22), radius: 7, x: 0, y: 4)
        }
    }
}
