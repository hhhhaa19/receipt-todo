import SwiftUI
import AppKit
import Combine

// MARK: - Look

extension Theme {
    /// Broadsheet colours: newsprint off-white, or aged / kraft paper.
    static func newspaper(_ t: PaperTheme) -> Theme {
        switch t {
        case .thermal:
            return Theme(paper: Color(red: 0.955, green: 0.94, blue: 0.905),
                         paperShade: Color(red: 0.885, green: 0.865, blue: 0.815),
                         ink: Color(red: 0.11, green: 0.10, blue: 0.09),
                         faint: Color(red: 0.11, green: 0.10, blue: 0.09).opacity(0.62),
                         stamp: Color(red: 0.62, green: 0.13, blue: 0.10),
                         speck: Color.black.opacity(0.06))
        case .kraft:
            return Theme(paper: Color(red: 0.905, green: 0.83, blue: 0.665),
                         paperShade: Color(red: 0.80, green: 0.69, blue: 0.50),
                         ink: Color(red: 0.20, green: 0.13, blue: 0.07),
                         faint: Color(red: 0.20, green: 0.13, blue: 0.07).opacity(0.66),
                         stamp: Color(red: 0.55, green: 0.14, blue: 0.08),
                         speck: Color(red: 0.42, green: 0.28, blue: 0.12).opacity(0.16))
        }
    }
}

enum NP {
    static func head(_ s: CGFloat) -> Font { .custom("Songti SC", size: s).weight(.black) }
    static func bold(_ s: CGFloat) -> Font { .custom("Songti SC", size: s).weight(.bold) }
    static func body(_ s: CGFloat) -> Font { .custom("Songti SC", size: s) }
    static func latin(_ s: CGFloat, _ bold: Bool = false) -> Font {
        .custom(bold ? "Didot-Bold" : "Didot", size: s)
    }
}

// MARK: - Page

/// The daily brief laid out as a one-page broadsheet.
struct NewspaperPage: View {
    let brief: Brief
    @ObservedObject var store: TodoStore
    let kraft: Bool
    var interactive = true
    var onFold: (() -> Void)? = nil

    private var theme: Theme { Theme.newspaper(store.settings.theme).tinted(by: store.activePalette) }

    private static let longDate: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "yyyy年M月d日 EEEE"; return f
    }()
    private static let enDate: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US"); f.dateFormat = "EEEE, MMMM d, yyyy"; return f
    }()

    var body: some View {
        GeometryReader { g in
            let w = g.size.width - 56
            VStack(spacing: 0) {
                masthead
                columns(width: w)
                Rule(color: theme.ink.opacity(0.7), dash: [1, 0]).padding(.top, 6)
                Text("本报由你的机器人们连夜排版 · 只印一份 · 读完即可折起　PRINTED FOR ONE READER · FOLD WHEN DONE")
                    .font(NP.body(9.5))
                    .foregroundStyle(theme.faint)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 14)
        }
        .foregroundStyle(theme.ink)
        .background(
            ZStack {
                PaperFill(theme: theme, kraft: true, seed: kraft ? 77 : 78)
                // fold creases
                HStack(spacing: 0) {
                    Spacer()
                    LinearGradient(colors: [.clear, .black.opacity(0.07), .white.opacity(0.10), .clear],
                                   startPoint: .leading, endPoint: .trailing).frame(width: 14)
                    Spacer()
                }
                VStack(spacing: 0) {
                    Spacer()
                    LinearGradient(colors: [.clear, .black.opacity(0.06), .white.opacity(0.08), .clear],
                                   startPoint: .top, endPoint: .bottom).frame(height: 12)
                    Spacer()
                }
            }
        )
        .overlay(alignment: .topTrailing) {
            if interactive, let onFold {
                Text("折起 FOLD ✕")
                    .font(NP.bold(11))
                    .foregroundStyle(theme.ink)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .overlay(Rectangle().stroke(theme.ink, lineWidth: 0.8))
                    .background(theme.paper)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onFold)
                    .padding(8)
                    .help("折起报纸 (Esc)")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {}   // taps on the page never reach the backdrop
    }

    // MARK: Masthead

    private var masthead: some View {
        let date = brief.date.flatMap(Day.date) ?? Date()
        let no = String(format: "%04d", store.today.number)
        return VStack(spacing: 4) {
            HStack(alignment: .center) {
                ear(["第 \(no) 期", "NO. \(no)"])
                Spacer()
                VStack(spacing: 0) {
                    Text("小步日报").font(NP.head(46)).tracking(14)
                    Text("THE DAILY STRIDE").font(NP.latin(17, true)).tracking(7)
                }
                Spacer()
                ear(["更新于 \(BriefTime.hhmm(brief.generatedAt) ?? "—")", "定价 一小步"])
            }
            VStack(spacing: 2) {
                Rectangle().frame(height: 2.5)
                Rectangle().frame(height: 0.8)
            }
            .padding(.top, 2)
            HStack {
                Text(Self.longDate.string(from: date))
                Spacer()
                Text(Self.enDate.string(from: date).uppercased()).font(NP.latin(11))
                Spacer()
                Text("VOL. I · 今日简报 THE DAILY BRIEF")
            }
            .font(NP.bold(11.5))
            Rectangle().frame(height: 0.8)
        }
    }

    private func ear(_ lines: [String]) -> some View {
        VStack(spacing: 2) {
            ForEach(lines, id: \.self) { Text($0).font(NP.bold(10.5)) }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .frame(width: 128)
        .overlay(Rectangle().stroke(theme.ink, lineWidth: 0.8))
    }

    // MARK: Columns

    private func columns(width w: CGFloat) -> some View {
        let gap: CGFloat = 13
        let inner = w - gap * 6
        return HStack(alignment: .top, spacing: gap) {
            column(width: inner * 0.38) { frontPage(width: inner * 0.38) }
            vRule
            column(width: inner * 0.20) { jobsSection }
            vRule
            column(width: inner * 0.21) { mailSection }
            vRule
            column(width: inner * 0.21) { scheduleSection }
        }
        .padding(.top, 10)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var vRule: some View {
        Rectangle().fill(theme.ink.opacity(0.55)).frame(width: 0.8).frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private func column<C: View>(width: CGFloat, @ViewBuilder _ content: () -> C) -> some View {
        let body = VStack(alignment: .leading, spacing: 7) { content() }
            .frame(width: width, alignment: .leading)
        if interactive {
            ScrollView(.vertical) { body }
                .scrollIndicators(.never)
                .frame(width: width)
                .frame(maxHeight: .infinity, alignment: .top)
        } else {
            body.frame(maxHeight: .infinity, alignment: .top).clipped()
        }
    }

    private func kicker(_ zh: String, _ en: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text(zh).font(NP.head(17))
                Text(en).font(NP.latin(10.5, true)).tracking(2)
            }
            Rectangle().frame(height: 1.6)
        }
    }

    private func subhead(_ t: String) -> some View {
        HStack(spacing: 6) {
            Text(t).font(NP.bold(11)).foregroundStyle(theme.stamp)
            Rectangle().fill(theme.ink.opacity(0.35)).frame(height: 0.6)
        }
        .padding(.top, 2)
    }

    private var thinRule: some View {
        Rectangle().fill(theme.ink.opacity(0.25)).frame(height: 0.5)
    }

    // MARK: Front page (news)

    private static let areas: [(String, String)] = [("economy", "经济 ECONOMY"), ("ai", "AI"), ("ai_infra", "AI INFRA"), ("embodied", "具身 EMBODIED")]

    private func areaLabel(_ a: String?) -> String {
        Self.areas.first { $0.0 == (a ?? "").lowercased() }?.1 ?? "其他 OTHER"
    }

    @ViewBuilder
    private func frontPage(width: CGFloat) -> some View {
        kicker("头版要闻", "FRONT PAGE")
        if brief.news.isEmpty {
            Text("今日无要闻。\nNo news today.").font(NP.body(13)).foregroundStyle(theme.faint)
        } else {
            let lead = brief.news[0]
            NPItem(url: lead.url, entry: lead.entry, store: store, theme: theme, interactive: interactive) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("【\(areaLabel(lead.area))】").font(NP.bold(10.5)).foregroundStyle(theme.stamp)
                    Text(lead.headline ?? "").font(NP.head(27)).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let s = nonEmpty(lead.summary) {
                        Text(s).font(NP.body(13.5)).lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            thinRule
            let groups = newsGroups(excludingFirst: true)
            let (left, right) = split(groups)
            HStack(alignment: .top, spacing: 12) {
                newsColumn(left).frame(width: (width - 13) / 2, alignment: .leading)
                Rectangle().fill(theme.ink.opacity(0.35)).frame(width: 0.6)
                newsColumn(right).frame(width: (width - 13) / 2, alignment: .leading)
            }
        }
    }

    /// Up to 3 stories per area (the lead counts toward its area).
    private func newsGroups(excludingFirst: Bool) -> [(String, [BriefNews])] {
        var out: [(String, [BriefNews])] = []
        let leadArea = (brief.news.first?.area ?? "").lowercased()
        let rest = Array(brief.news.dropFirst(excludingFirst ? 1 : 0))
        var keys = Self.areas.map(\.0)
        keys.append("other")
        for key in keys {
            let items = rest.filter {
                let a = ($0.area ?? "").lowercased()
                return key == "other" ? !Self.areas.map(\.0).contains(a) : a == key
            }
            let cap = (excludingFirst && key == leadArea) ? 2 : 3
            if !items.isEmpty { out.append((areaLabel(key == "other" ? nil : key), Array(items.prefix(cap)))) }
        }
        return out
    }

    private func split(_ groups: [(String, [BriefNews])]) -> ([(String, [BriefNews])], [(String, [BriefNews])]) {
        let total = groups.reduce(0) { $0 + $1.1.count }
        var left: [(String, [BriefNews])] = [], right: [(String, [BriefNews])] = []
        var n = 0
        for g in groups {
            if n < (total + 1) / 2 { left.append(g); n += g.1.count } else { right.append(g) }
        }
        return (left, right)
    }

    private func newsColumn(_ groups: [(String, [BriefNews])]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(groups, id: \.0) { label, items in
                subhead(label)
                ForEach(Array(items.enumerated()), id: \.offset) { _, n in
                    NPItem(url: n.url, entry: n.entry, store: store, theme: theme, interactive: interactive) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.headline ?? "").font(NP.bold(14)).fixedSize(horizontal: false, vertical: true)
                            if let s = nonEmpty(n.summary) {
                                Text(s).font(NP.body(11)).foregroundStyle(theme.faint)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Jobs

    @ViewBuilder
    private var jobsSection: some View {
        kicker("求职版", "CAREERS")
        let j = brief.jobs
        HStack(spacing: 0) {
            stat("投递", j.applied.count)
            Rectangle().frame(width: 0.6)
            stat("回信", j.replies.count)
            Rectangle().frame(width: 0.6)
            stat("新机会", j.leads.count)
        }
        .frame(height: 40)
        .overlay(Rectangle().stroke(theme.ink, lineWidth: 0.8))
        if !j.replies.isEmpty {
            subhead("回信 REPLIES")
            ForEach(Array(j.replies.enumerated()), id: \.offset) { _, r in
                NPItem(url: r.url, entry: r.entry("reply"), store: store, theme: theme, interactive: interactive) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.company ?? "?").font(NP.head(14))
                        if let s = nonEmpty(r.summary) { Text(s).font(NP.body(11)).fixedSize(horizontal: false, vertical: true) }
                        if let a = nonEmpty(r.action) {
                            Text("→ \(a)").font(NP.bold(11)).foregroundStyle(theme.stamp)
                        }
                    }
                }
            }
        }
        if !j.applied.isEmpty {
            subhead("已投递 APPLIED")
            ForEach(Array(j.applied.enumerated()), id: \.offset) { _, a in
                NPItem(url: a.url, entry: a.entry("applied"), store: store, theme: theme, interactive: interactive) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(a.company ?? "?").font(NP.bold(13))
                        Text([nonEmpty(a.role), BriefTime.monthDay(a.date)].compactMap { $0 }.joined(separator: " · "))
                            .font(NP.body(10.5)).foregroundStyle(theme.faint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        if !j.leads.isEmpty {
            subhead("新机会 LEADS")
            ForEach(Array(j.leads.enumerated()), id: \.offset) { _, l in
                NPItem(url: l.url, entry: l.entry("lead"), store: store, theme: theme, interactive: interactive) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(l.company ?? "?").font(NP.bold(13))
                        if let r = nonEmpty(l.role) {
                            Text(r).font(NP.body(10.5)).foregroundStyle(theme.faint)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        if j.isEmpty {
            Text("今日无求职动态。").font(NP.body(11)).foregroundStyle(theme.faint)
        }
    }

    private func stat(_ label: String, _ n: Int) -> some View {
        VStack(spacing: 0) {
            Text("\(n)").font(NP.latin(18, true))
            Text(label).font(NP.bold(9.5))
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Mail

    @ViewBuilder
    private var mailSection: some View {
        kicker("邮件速递", "THE POST")
        if brief.emails.isEmpty {
            Text("今日无新邮件。").font(NP.body(11)).foregroundStyle(theme.faint)
        }
        ForEach(Array(brief.sortedEmails.enumerated()), id: \.offset) { i, m in
            if i > 0 { thinRule }
            NPItem(url: m.url, entry: m.entry, store: store, theme: theme, interactive: interactive) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if m.isHigh {
                            Text("急").font(NP.head(10)).foregroundStyle(theme.paper)
                                .padding(.horizontal, 3)
                                .background(theme.stamp)
                        }
                        Text(m.from ?? "—").font(NP.head(13))
                    }
                    if let s = nonEmpty(m.subject) {
                        Text(s).font(NP.bold(11.5)).fixedSize(horizontal: false, vertical: true)
                    }
                    if let s = nonEmpty(m.summary) {
                        Text(s).font(NP.body(10.5)).foregroundStyle(theme.faint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let a = nonEmpty(m.action) {
                        Text("→ \(a)").font(NP.bold(11)).foregroundStyle(theme.stamp)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    // MARK: Schedule, assignments, notes

    private static func nextDay(_ key: String) -> String? {
        guard let d = Day.date(key), let n = Calendar.current.date(byAdding: .day, value: 1, to: d) else { return nil }
        return Day.key(n)
    }

    private static func weekday(_ key: String) -> String {
        guard let d = Day.date(key) else { return "" }
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "EEEE"
        return f.string(from: d)
    }

    @ViewBuilder
    private var scheduleSection: some View {
        kicker("今日日程", "THE DAY")
        let events = brief.sortedSchedule
        if events.isEmpty {
            Text("今日无日程。").font(NP.body(11)).foregroundStyle(theme.faint)
        }
        let home = brief.date ?? store.today.date
        let multiDay = Set(events.compactMap { BriefTime.dayKey($0.start) }).count > 1
        ForEach(Array(events.enumerated()), id: \.offset) { i, e in
            let day = BriefTime.dayKey(e.start)
            if multiDay, i == 0 || BriefTime.dayKey(events[i - 1].start) != day {
                subhead(day == home ? "今天 TODAY"
                        : (day == Self.nextDay(home) ? "明日 TOMORROW"
                           : "\(BriefTime.monthDay(e.start) ?? "") \(day.map { Self.weekday($0) } ?? "")"))
            }
            NPItem(url: nil, entry: e.entry, store: store, theme: theme, interactive: interactive) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(BriefTime.hhmm(e.start) ?? "全天")
                        .font(NP.latin(13, !e.isReminder))
                        .foregroundStyle(e.isReminder ? theme.faint : theme.ink)
                        .frame(width: 42, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(e.title ?? "").font(e.isReminder ? NP.body(11.5) : NP.bold(12.5))
                            .foregroundStyle(e.isReminder ? theme.faint : theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        let sub = [nonEmpty(e.location), eventKindLabel(e.kind)].compactMap { $0 }.joined(separator: " · ")
                        if !sub.isEmpty {
                            Text(sub).font(NP.body(10)).foregroundStyle(theme.faint)
                        }
                    }
                }
            }
        }
        if !brief.assignments.isEmpty {
            subhead("作业 DUE")
            ForEach(Array(brief.sortedAssignments.enumerated()), id: \.offset) { _, a in
                let today = a.dueToday == true
                NPItem(url: a.url, entry: a.entry, store: store, theme: theme, interactive: interactive) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(a.title ?? "").font(NP.bold(12.5))
                        Text([a.course, today ? "今天 \(BriefTime.hhmm(a.due) ?? "") 截止" : BriefTime.monthDay(a.due).map { "\($0) 截止" }]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(NP.body(10)).foregroundStyle(today ? theme.stamp : theme.faint)
                    }
                }
            }
        }
        if !brief.notes.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("编者按 NOTES").font(NP.head(12))
                ForEach(Array(brief.notes.enumerated()), id: \.offset) { _, n in
                    Text("· \(n)").font(NP.body(10.5)).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(Rectangle().stroke(theme.ink, style: StrokeStyle(lineWidth: 0.8, dash: [3, 2])))
            .padding(.top, 6)
        }
    }
}

/// A story / entry: click opens its link, "+" adds it to the to-do list.
struct NPItem<Content: View>: View {
    let url: String?
    let entry: BriefEntry
    @ObservedObject var store: TodoStore
    let theme: Theme
    let interactive: Bool
    @ViewBuilder let content: () -> Content
    @Local private var hover = false

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { openBriefURL(url) }
                .onHover { h in
                    guard interactive, url != nil else { return }
                    hover = h
                    if h { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                }
                .opacity(hover ? 0.72 : 1)
            if interactive {
                VStack(spacing: 2) {
                    AddChip(store: store, entry: entry, ink: theme.ink, faint: theme.faint, size: 11)
                    if url != nil { Text("↗").font(.system(size: 9)).foregroundStyle(theme.faint) }
                }
            }
        }
    }
}

// MARK: - Unfold overlay

final class NewspaperModel: ObservableObject {
    @Published var open = false
}

/// Two-stage unfold: first the vertical fold opens, then the horizontal one.
struct UnfoldEffect: ViewModifier, Animatable {
    var p: CGFloat
    var animatableData: CGFloat {
        get { p }
        set { p = newValue }
    }

    func body(content: Content) -> some View {
        let p1 = min(1, max(0, p / 0.55))
        let p2 = min(1, max(0, (p - 0.35) / 0.65))
        content
            .overlay(
                ZStack {
                    LinearGradient(colors: [.clear, .black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom)
                        .opacity(Double(1 - p1))
                    LinearGradient(colors: [.clear, .black.opacity(0.3), .clear], startPoint: .leading, endPoint: .trailing)
                        .opacity(Double(1 - p2))
                }
                .allowsHitTesting(false)
            )
            .scaleEffect(x: 0.32 + 0.68 * p2, y: 0.12 + 0.88 * p1)
            .rotation3DEffect(.degrees(Double(70 * (1 - p1))), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
            .rotation3DEffect(.degrees(Double(-35 * (1 - p2))), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .shadow(color: .black.opacity(0.35 * Double(p)), radius: 24, y: 12)
            .opacity(Double(min(1, p * 5)))
    }
}

struct NewspaperOverlay: View {
    @ObservedObject var model: NewspaperModel
    @ObservedObject var store: TodoStore
    let pageSize: CGSize
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(model.open ? 0.28 : 0)
                .contentShape(Rectangle())
                .onTapGesture(perform: onClose)
            if case .loaded(let b) = store.brief {
                NewspaperPage(brief: b, store: store, kraft: store.settings.theme == .kraft,
                              interactive: true, onFold: onClose)
                    .frame(width: pageSize.width, height: pageSize.height)
                    .modifier(UnfoldEffect(p: model.open ? 1 : 0))
            }
        }
    }
}

final class NewspaperPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Owns the large borderless window that shows the unfolded newspaper.
final class NewspaperController {
    /// `--slow-unfold` stretches this for screenshots.
    static var unfoldDuration: Double = 0.75
    private let store: TodoStore
    private let model = NewspaperModel()
    private var panel: NewspaperPanel?
    private var keyMonitor: Any?
    private var closing = false

    var isOpen: Bool { panel != nil }
    var windowNumber: Int? { panel?.windowNumber }

    init(store: TodoStore) { self.store = store }

    func toggle() { isOpen ? fold() : unfold() }

    func unfold() {
        guard panel == nil, case .loaded = store.brief,
              let screen = NSScreen.main else { return }
        let frame = screen.visibleFrame
        let page = CGSize(width: (frame.width * 0.74).rounded(),
                          height: (frame.height * 0.86).rounded())
        let p = NewspaperPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.isReleasedWhenClosed = false
        p.title = "The Daily Stride"
        let host = NSHostingView(rootView: NewspaperOverlay(model: model, store: store, pageSize: page) { [weak self] in
            self?.fold()
        })
        host.sizingOptions = []
        p.contentView = host
        p.setFrame(frame, display: false)
        panel = p
        closing = false
        model.open = false
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53 { self?.fold(); return nil }   // Esc
            return e
        }
        DispatchQueue.main.async { [weak self] in
            withAnimation(.easeOut(duration: Self.unfoldDuration)) { self?.model.open = true }
        }
    }

    func fold() {
        guard let p = panel, !closing else { return }
        closing = true
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        withAnimation(.easeIn(duration: 0.45)) { model.open = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            p.orderOut(nil)
            self?.panel = nil
            self?.closing = false
        }
    }
}
