import Foundation
import Combine

// MARK: - Data types

enum Period: String, Codable, CaseIterable, Identifiable {
    case morning, afternoon, evening
    var id: String { rawValue }

    var zh: String {
        switch self {
        case .morning: return "上午"
        case .afternoon: return "下午"
        case .evening: return "晚上"
        }
    }

    var en: String {
        switch self {
        case .morning: return "MORNING"
        case .afternoon: return "AFTERNOON"
        case .evening: return "EVENING"
        }
    }

    /// Small printed glyph used as a section "department code".
    var code: String {
        switch self {
        case .morning: return "A"
        case .afternoon: return "B"
        case .evening: return "C"
        }
    }
}

struct TodoItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var period: Period
    var time: String?          // "HH:mm" or nil
    var text: String
    var done = false
    var carried = false        // carried over from a previous day
    var sourceId: String? = nil // brief item this task came from ("cal:…", "asg:…")
    var url: String? = nil      // link from the brief item, opened with ↗
    var kind: String? = nil     // brief kind: class/event/deadline/reminder/assignment
    var isReminder: Bool { kind == "reminder" }
    /// Calendar items belong to their own day and are never carried over.
    var isCalendar: Bool { ["class", "event", "deadline", "reminder"].contains(kind ?? "") }
}

struct DayReceipt: Codable, Equatable {
    var date: String           // yyyy-MM-dd
    var number: Int            // receipt number (day count since first use)
    var items: [TodoItem]
    var torn: [Period]
    /// Brief source ids already added today (manually or automatically).
    /// Auto-add never re-adds these, even if the task was deleted.
    var addedSources: [String]? = nil
    /// Identity (generatedAt) of the brief that was torn off today.
    var briefTorn: String? = nil
}

/// Something on the receipt that can be torn off.
enum StripID: Hashable {
    case brief
    case period(Period)
}

struct DaySummary: Codable, Identifiable, Equatable {
    var date: String
    var number: Int
    var total: Int
    var done: Int
    var id: String { date }
}

enum PaperTheme: String, Codable, CaseIterable {
    case thermal, kraft
    var label: String { self == .thermal ? "热敏白纸 Thermal White" : "牛皮黄纸 Kraft" }
}

enum WidgetLevel: String, Codable, CaseIterable {
    case desktop, normal, floating
    var label: String {
        switch self {
        case .desktop: return "贴在桌面 On Desktop (behind windows)"
        case .normal: return "普通窗口 Normal Window"
        case .floating: return "总在最前 Float on Top"
        }
    }
}

struct Settings: Codable, Equatable {
    var theme: PaperTheme = .thermal
    var level: WidgetLevel = .desktop
    var carryOver = true
    var sound = true
    var visible = true
    var autoAddBrief = true
    var briefCollapsed = false
    /// Tint paper / ink / stamps from the current desktop wallpaper.
    var followWallpaper = true
    /// Paper sheet or frosted glass.
    var style: WidgetStyle = .blend

    init() {}

    // Lenient decoding so settings files from older versions keep working.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        theme = (try? c.decodeIfPresent(PaperTheme.self, forKey: .theme)) ?? d.theme
        level = (try? c.decodeIfPresent(WidgetLevel.self, forKey: .level)) ?? d.level
        carryOver = (try? c.decodeIfPresent(Bool.self, forKey: .carryOver)) ?? d.carryOver
        sound = (try? c.decodeIfPresent(Bool.self, forKey: .sound)) ?? d.sound
        visible = (try? c.decodeIfPresent(Bool.self, forKey: .visible)) ?? d.visible
        autoAddBrief = (try? c.decodeIfPresent(Bool.self, forKey: .autoAddBrief)) ?? d.autoAddBrief
        briefCollapsed = (try? c.decodeIfPresent(Bool.self, forKey: .briefCollapsed)) ?? d.briefCollapsed
        followWallpaper = (try? c.decodeIfPresent(Bool.self, forKey: .followWallpaper)) ?? d.followWallpaper
        style = (try? c.decodeIfPresent(WidgetStyle.self, forKey: .style)) ?? d.style
    }
}

struct Persisted: Codable {
    var firstDay: String
    var today: DayReceipt
    var history: [DaySummary]
    var settings: Settings
}

// MARK: - Dates

enum Day {
    static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func key(_ date: Date = Date()) -> String { keyFormatter.string(from: date) }
    static func date(_ key: String) -> Date? { keyFormatter.date(from: key) }

    static func daysBetween(_ a: String, _ b: String) -> Int {
        guard let da = date(a), let db = date(b) else { return 0 }
        let cal = Calendar(identifier: .gregorian)
        return cal.dateComponents([.day], from: cal.startOfDay(for: da), to: cal.startOfDay(for: db)).day ?? 0
    }
}

// MARK: - Store

final class TodoStore: ObservableObject {
    @Published private(set) var today: DayReceipt
    @Published private(set) var history: [DaySummary]
    @Published var settings: Settings { didSet { if settings != oldValue { save() } } }
    /// True while a tear animation is in flight (window keeps extra room for the falling strip).
    @Published var isTearing = false
    /// Ask the view to play the tear animation for a section (menu commands, demo mode).
    let tearRequests = PassthroughSubject<StripID, Never>()
    /// Ask the app to unfold the newspaper page.
    let newspaperRequests = PassthroughSubject<Void, Never>()
    /// The externally written daily brief (read-only input, see BriefWatcher).
    @Published private(set) var brief: BriefState = .missing
    /// Palette of the current desktop wallpaper (set by WallpaperWatcher; not persisted).
    @Published var wallpaper: WallpaperPalette?
    /// The pointer is over the widget window (tracked by WidgetController; not persisted).
    @Published var pointerOver = false
    /// The palette the views should tint with, or nil for the built-in look.
    var activePalette: WallpaperPalette? { settings.followWallpaper ? wallpaper : nil }

    private var firstDay: String
    private let fileURL: URL?
    private let historyLimit = 60

    /// - Parameter directory: where `receipt.json` lives. `nil` = in-memory only (snapshots/tests).
    init(directory: URL?) {
        if let directory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            fileURL = directory.appendingPathComponent("receipt.json")
        } else {
            fileURL = nil
        }

        let todayKey = Day.key()
        if let url = fileURL,
           let data = try? Data(contentsOf: url),
           let p = try? JSONDecoder().decode(Persisted.self, from: data) {
            firstDay = p.firstDay
            today = p.today
            history = p.history
            settings = p.settings
        } else {
            firstDay = todayKey
            today = DayReceipt(date: todayKey, number: 1, items: TodoStore.welcomeItems(), torn: [])
            history = []
            settings = Settings()
        }
        rolloverIfNeeded()
        // "做完一件，撕掉一段": a torn section counts as finished. Receipts torn
        // before that rule existed may still hold unfinished tasks there.
        for p in today.torn { markSectionDone(p) }
        save()
    }

    static func welcomeItems() -> [TodoItem] {
        [
            TodoItem(period: .morning, time: "09:00", text: "喝一杯水 Drink water"),
            TodoItem(period: .afternoon, time: nil, text: "点 + 添加新的待办"),
            TodoItem(period: .evening, time: nil, text: "做完一整段，就把它撕掉 ✂"),
        ]
    }

    // MARK: Derived

    func items(in period: Period) -> [TodoItem] {
        let list = today.items.filter { $0.period == period }
        // Timed items first (sorted by time), then untimed in insertion order.
        let timed = list.filter { $0.time != nil }.sorted { ($0.time ?? "") < ($1.time ?? "") }
        let untimed = list.filter { $0.time == nil }
        return timed + untimed
    }

    func isTorn(_ p: Period) -> Bool { today.torn.contains(p) }
    func isTorn(_ s: StripID) -> Bool {
        switch s {
        case .period(let p): return isTorn(p)
        case .brief: return briefIsTorn
        }
    }
    var visiblePeriods: [Period] { Period.allCases.filter { !isTorn($0) } }
    /// Reminders never count toward totals or the completion rate.
    var countedItems: [TodoItem] { today.items.filter { !$0.isReminder } }
    var totalCount: Int { countedItems.count }
    var doneCount: Int { countedItems.filter(\.done).count }
    var completion: Double { totalCount == 0 ? 0 : Double(doneCount) / Double(totalCount) }

    func isComplete(_ p: Period) -> Bool {
        let list = items(in: p).filter { !$0.isReminder }
        return !list.isEmpty && list.allSatisfy(\.done)
    }

    // MARK: Mutations

    func add(_ raw: String, to period: Period) {
        let (time, text) = TodoStore.parse(raw)
        guard !text.isEmpty else { return }
        today.items.append(TodoItem(period: period, time: time, text: text))
        reopen(period)
        save()
    }

    func update(_ id: UUID, raw: String) {
        guard let i = today.items.firstIndex(where: { $0.id == id }) else { return }
        let (time, text) = TodoStore.parse(raw)
        if text.isEmpty { today.items.remove(at: i) } else {
            today.items[i].time = time
            today.items[i].text = text
        }
        save()
    }

    func toggle(_ id: UUID) {
        guard let i = today.items.firstIndex(where: { $0.id == id }) else { return }
        today.items[i].done.toggle()
        save()
    }

    func delete(_ id: UUID) {
        today.items.removeAll { $0.id == id }
        save()
    }

    func move(_ id: UUID, to period: Period) {
        guard let i = today.items.firstIndex(where: { $0.id == id }) else { return }
        today.items[i].period = period
        if !today.items[i].done && !today.items[i].isReminder { reopen(period) }
        save()
    }

    func tear(_ s: StripID) {
        switch s {
        case .period(let p): tear(p)
        case .brief:
            if case .loaded(let b) = brief { today.briefTorn = b.identity; save() }
        }
    }

    /// Counted (non-reminder) tasks still open in a section.
    func unfinishedCount(_ p: Period) -> Int {
        items(in: p).filter { !$0.isReminder && !$0.done }.count
    }

    /// Tearing a section finishes it: every task in it is marked done.
    func tear(_ p: Period) {
        guard !today.torn.contains(p) else { return }
        markSectionDone(p)
        today.torn.append(p)
        save()
    }

    private func markSectionDone(_ p: Period) {
        for i in today.items.indices where today.items[i].period == p && !today.items[i].isReminder {
            today.items[i].done = true
        }
    }

    /// A torn section means "finished", so new unfinished work landing in one
    /// (a calendar merge, a + chip, a move) brings the section back instead of
    /// hiding the task where it would count as "left" forever.
    private func reopen(_ p: Period) {
        today.torn.removeAll { $0 == p }
    }

    func restoreTorn() {
        today.torn = []
        today.briefTorn = nil
        save()
    }

    /// Archive today and print a brand-new receipt right now.
    func startNewReceipt() {
        archive(today)
        let items = carried(from: today)
        today = DayReceipt(date: Day.key(), number: today.number + 1, items: items, torn: [],
                           addedSources: items.compactMap(\.sourceId))
        applyBriefAutoAdd()
        save()
    }

    func rolloverIfNeeded() {
        let key = Day.key()
        guard today.date != key else { return }
        archive(today)
        let number = max(today.number + 1, Day.daysBetween(firstDay, key) + 1)
        let items = carried(from: today)
        today = DayReceipt(date: key, number: number, items: items, torn: [],
                           addedSources: items.compactMap(\.sourceId))
        applyBriefAutoAdd()
        save()
    }

    private func carried(from day: DayReceipt) -> [TodoItem] {
        guard settings.carryOver else { return [] }
        return day.items
            .filter { !$0.done && !$0.isCalendar && !day.torn.contains($0.period) }
            .map { var c = $0; c.id = UUID(); c.carried = true; return c }
    }

    private func archive(_ day: DayReceipt) {
        guard !day.items.isEmpty else { return }
        let counted = day.items.filter { !$0.isReminder }
        let s = DaySummary(date: day.date, number: day.number,
                           total: counted.count, done: counted.filter(\.done).count)
        history.removeAll { $0.date == s.date }
        history.insert(s, at: 0)
        if history.count > historyLimit { history.removeLast(history.count - historyLimit) }
    }

    /// Replace content wholesale (used by demo / snapshot mode).
    func load(demo items: [TodoItem], torn: [Period] = [], number: Int = 1) {
        today = DayReceipt(date: Day.key(), number: number, items: items, torn: torn)
        save()
    }

    // MARK: Daily brief

    private var briefIsTorn: Bool {
        guard case .loaded(let b) = brief, let t = today.briefTorn else { return false }
        return t == b.identity     // a newer brief brings the slip back
    }

    /// Whether the brief slip is on the receipt (a placeholder line is shown when there's no brief).
    var showsBrief: Bool { !briefIsTorn }

    func setBrief(_ state: BriefState) {
        guard state != brief else { return }
        brief = state
        applyBriefAutoAdd()
    }

    func hasTask(from sourceId: String) -> Bool {
        today.items.contains { $0.sourceId == sourceId }
    }

    /// "+" on a brief line. Manual adds only check the current list, so a
    /// deleted item can be added back on purpose.
    func add(_ entry: BriefEntry) {
        guard !hasTask(from: entry.sourceId) else { return }
        insert(entry)
        save()
    }

    /// True when the brief is for today (a stale brief merges nothing).
    var briefIsCurrent: Bool {
        guard case .loaded(let b) = brief else { return false }
        return b.date == nil || b.date == today.date
    }

    /// Merge today's calendar (and assignments due today) into the sections.
    /// Each source id is merged at most once per day, so deleting a merged
    /// item hides it for the rest of the day.
    func applyBriefAutoAdd() {
        guard settings.autoAddBrief, briefIsCurrent, case .loaded(let b) = brief else { return }
        let done = Set(today.addedSources ?? [])
        var changed = false
        for e in b.autoAddEntries where !done.contains(e.sourceId) && !hasTask(from: e.sourceId) {
            if let i = duplicateIndex(of: e) {
                // Same title + time already on the list (typed by hand, or a
                // recurring event merged under another id): keep one line.
                if today.items[i].sourceId == nil {
                    today.items[i].sourceId = e.sourceId
                    today.items[i].kind = today.items[i].kind ?? e.kind
                    today.items[i].url = today.items[i].url ?? e.url
                }
                markAdded(e.sourceId)
            } else {
                insert(e)
            }
            changed = true
        }
        if changed { save() }
    }

    private func duplicateIndex(of e: BriefEntry) -> Int? {
        let keys = Set([e.matchTitle, e.text].compactMap { $0 }.map(TodoStore.norm))
        return today.items.firstIndex { item in
            item.time == e.time && keys.contains(TodoStore.norm(item.text))
        }
    }

    /// Lowercased, without spaces, punctuation or a leading emoji marker.
    static func norm(_ s: String) -> String {
        var t = s.lowercased()
        if t.hasPrefix("截止 ") { t = String(t.dropFirst(3)) }
        if let at = t.range(of: " @") { t = String(t[..<at.lowerBound]) }
        return String(t.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) && !$0.properties.isEmojiPresentation
        }.map(Character.init))
    }

    private func insert(_ e: BriefEntry) {
        today.items.append(TodoItem(period: e.period, time: e.time, text: e.text,
                                    sourceId: e.sourceId, url: e.url, kind: e.kind))
        if e.kind != "reminder" { reopen(e.period) }
        markAdded(e.sourceId)
    }

    private func markAdded(_ id: String) {
        var s = today.addedSources ?? []
        if !s.contains(id) { s.append(id) }
        today.addedSources = s
    }

    // MARK: Parsing

    /// "9:30 回邮件" → ("09:30", "回邮件"). Accepts ':', '：' or '.' as separator.
    static func parse(_ raw: String) -> (String?, String) {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^([01]?\d|2[0-3])[:：.]([0-5]\d)\s*(.*)$"#
        if let re = try? NSRegularExpression(pattern: pattern),
           let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
           let hR = Range(m.range(at: 1), in: s), let mR = Range(m.range(at: 2), in: s),
           let tR = Range(m.range(at: 3), in: s) {
            let h = Int(s[hR]) ?? 0
            let time = String(format: "%02d:%@", h, String(s[mR]))
            return (time, String(s[tR]).trimmingCharacters(in: .whitespaces))
        }
        return (nil, s)
    }

    // MARK: Persistence

    private func save() {
        guard let url = fileURL else { return }
        let p = Persisted(firstDay: firstDay, today: today, history: history, settings: settings)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(p) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
