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
}

struct DayReceipt: Codable, Equatable {
    var date: String           // yyyy-MM-dd
    var number: Int            // receipt number (day count since first use)
    var items: [TodoItem]
    var torn: [Period]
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
    let tearRequests = PassthroughSubject<Period, Never>()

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
    var visiblePeriods: [Period] { Period.allCases.filter { !isTorn($0) } }
    var totalCount: Int { today.items.count }
    var doneCount: Int { today.items.filter(\.done).count }
    var completion: Double { totalCount == 0 ? 0 : Double(doneCount) / Double(totalCount) }

    func isComplete(_ p: Period) -> Bool {
        let list = items(in: p)
        return !list.isEmpty && list.allSatisfy(\.done)
    }

    // MARK: Mutations

    func add(_ raw: String, to period: Period) {
        let (time, text) = TodoStore.parse(raw)
        guard !text.isEmpty else { return }
        today.items.append(TodoItem(period: period, time: time, text: text))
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
        save()
    }

    func tear(_ p: Period) {
        guard !today.torn.contains(p) else { return }
        today.torn.append(p)
        save()
    }

    func restoreTorn() {
        today.torn = []
        save()
    }

    /// Archive today and print a brand-new receipt right now.
    func startNewReceipt() {
        archive(today)
        today = DayReceipt(date: Day.key(), number: today.number + 1,
                           items: carried(from: today), torn: [])
        save()
    }

    func rolloverIfNeeded() {
        let key = Day.key()
        guard today.date != key else { return }
        archive(today)
        let number = max(today.number + 1, Day.daysBetween(firstDay, key) + 1)
        today = DayReceipt(date: key, number: number, items: carried(from: today), torn: [])
        save()
    }

    private func carried(from day: DayReceipt) -> [TodoItem] {
        guard settings.carryOver else { return [] }
        return day.items
            .filter { !$0.done && !day.torn.contains($0.period) }
            .map { var c = $0; c.id = UUID(); c.carried = true; return c }
    }

    private func archive(_ day: DayReceipt) {
        guard !day.items.isEmpty else { return }
        let s = DaySummary(date: day.date, number: day.number,
                           total: day.items.count, done: day.items.filter(\.done).count)
        history.removeAll { $0.date == s.date }
        history.insert(s, at: 0)
        if history.count > historyLimit { history.removeLast(history.count - historyLimit) }
    }

    /// Replace content wholesale (used by demo / snapshot mode).
    func load(demo items: [TodoItem], torn: [Period] = [], number: Int = 1) {
        today = DayReceipt(date: Day.key(), number: number, items: items, torn: torn)
        save()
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
