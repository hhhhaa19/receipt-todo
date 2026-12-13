import Foundation
import AppKit

// MARK: - brief.json (schema version 1)
//
// Written by any external script or agent; the app only reads it. Every field is optional,
// unknown fields are ignored, and a malformed array element is skipped rather
// than invalidating the whole file.

struct Brief: Decodable, Equatable {
    var version: Int?
    var date: String?
    var generatedAt: String?
    var schedule: [BriefEvent] = []
    var assignments: [BriefAssignment] = []
    var jobs = BriefJobs()
    var emails: [BriefEmail] = []
    var news: [BriefNews] = []
    var notes: [String] = []

    enum CodingKeys: String, CodingKey {
        case version, date, generatedAt, schedule, assignments, jobs, emails, news, notes
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try? c.decodeIfPresent(Int.self, forKey: .version)
        date = try? c.decodeIfPresent(String.self, forKey: .date)
        generatedAt = try? c.decodeIfPresent(String.self, forKey: .generatedAt)
        schedule = c.lossy(.schedule)
        assignments = c.lossy(.assignments)
        jobs = (try? c.decodeIfPresent(BriefJobs.self, forKey: .jobs)) ?? BriefJobs()
        emails = c.lossy(.emails)
        news = c.lossy(.news)
        notes = c.lossy(.notes)
    }

    /// Identity used to decide whether a torn-off brief should come back.
    var identity: String { generatedAt ?? date ?? "brief" }

    var isEmpty: Bool {
        schedule.isEmpty && assignments.isEmpty && jobs.isEmpty && emails.isEmpty && news.isEmpty && notes.isEmpty
    }
}

struct BriefEvent: Decodable, Equatable {
    var id: String?
    var start: String?
    var end: String?
    var title: String?
    var location: String?
    var kind: String?          // class | event | deadline | reminder
    var isReminder: Bool { kind == "reminder" }
}

struct BriefAssignment: Decodable, Equatable {
    var id: String?
    var course: String?
    var title: String?
    var due: String?
    var url: String?
    var dueToday: Bool?
}

struct BriefJob: Decodable, Equatable {
    var company: String?
    var role: String?
    var date: String?
    var summary: String?
    var action: String?
    var url: String?
}

struct BriefJobs: Decodable, Equatable {
    var applied: [BriefJob] = []
    var replies: [BriefJob] = []
    var leads: [BriefJob] = []

    enum CodingKeys: String, CodingKey { case applied, replies, leads }
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        applied = c.lossy(.applied)
        replies = c.lossy(.replies)
        leads = c.lossy(.leads)
    }
    var isEmpty: Bool { applied.isEmpty && replies.isEmpty && leads.isEmpty }
}

struct BriefEmail: Decodable, Equatable {
    var id: String?
    var from: String?
    var subject: String?
    var summary: String?
    var action: String?
    var priority: String?      // high | normal
    var url: String?
    var isHigh: Bool { priority?.lowercased() == "high" }
}

struct BriefNews: Decodable, Equatable {
    var area: String?          // economy | ai | ai_infra | embodied
    var headline: String?
    var summary: String?
    var url: String?
}

enum BriefState: Equatable {
    case missing
    case invalid
    case loaded(Brief)
}

// MARK: - Lossy decoding

private struct Skip: Decodable { init(from decoder: Decoder) throws {} }

extension KeyedDecodingContainer {
    /// Decode an optional array, dropping elements that fail to decode.
    func lossy<T: Decodable>(_ key: Key) -> [T] {
        guard var arr = try? nestedUnkeyedContainer(forKey: key) else { return [] }
        var out: [T] = []
        while !arr.isAtEnd {
            if let v = try? arr.decode(T.self) { out.append(v) }
            else if (try? arr.decode(Skip.self)) == nil { break }
        }
        return out
    }
}

// MARK: - Time helpers

enum BriefTime {
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let localNoTZSec: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"; return f
    }()
    private static let localNoTZMin: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"; return f
    }()
    private static let hm: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()
    private static let md: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "M/d"; return f
    }()

    static func parse(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return iso.date(from: s) ?? isoFrac.date(from: s)
            ?? localNoTZSec.date(from: s) ?? localNoTZMin.date(from: s)
    }

    /// True if the string carries a clock time (not just a date).
    static func hasTime(_ s: String?) -> Bool { s?.contains("T") ?? false }

    static func hhmm(_ s: String?) -> String? {
        guard hasTime(s), let d = parse(s) else { return nil }
        return hm.string(from: d)
    }

    static func monthDay(_ s: String?) -> String? {
        if let d = parse(s) { return md.string(from: d) }
        if let s, let d = Day.date(String(s.prefix(10))) { return md.string(from: d) }
        return nil
    }

    static func dayKey(_ s: String?) -> String? {
        if let d = parse(s) { return Day.key(d) }
        if let s, s.count >= 10 { return String(s.prefix(10)) }
        return nil
    }

    static func period(_ s: String?) -> Period {
        guard hasTime(s), let d = parse(s) else { return .afternoon }
        let h = Calendar.current.component(.hour, from: d)
        return h < 12 ? .morning : (h < 18 ? .afternoon : .evening)
    }
}

/// Opens http(s)/mailto links in the default browser / mail app.
func openBriefURL(_ s: String?) {
    guard let s, let url = URL(string: s), let scheme = url.scheme?.lowercased(),
          ["http", "https", "mailto"].contains(scheme) else { return }
    NSWorkspace.shared.open(url)
}

// MARK: - Brief item → to-do

struct BriefEntry {
    var sourceId: String
    var text: String
    var time: String?
    var period: Period
    var url: String?
    var kind: String? = nil        // schedule kind, or "assignment"
    var matchTitle: String? = nil  // bare title used to find a hand-typed duplicate
}

extension BriefEvent {
    var sourceId: String { id ?? "cal:\(title ?? "")@\(start ?? "")" }
    var entry: BriefEntry {
        let t = title ?? "(无标题)"
        let loc = location?.trimmingCharacters(in: .whitespaces)
        let text: String
        switch kind {
        case "deadline": text = "截止 \(t)"
        case "reminder": text = t.first.map { $0.isEmojiLike } == true ? t : "⏰ \(t)"
        default: text = (loc?.isEmpty == false) ? "\(t) @\(loc!)" : t
        }
        return BriefEntry(sourceId: sourceId, text: text, time: BriefTime.hhmm(start),
                          period: BriefTime.period(start), url: nil, kind: kind ?? "event", matchTitle: t)
    }
}

extension BriefAssignment {
    var sourceId: String { id ?? "asg:\(course ?? ""):\(title ?? "")" }
    var entry: BriefEntry {
        let t = [title, course].compactMap { $0 }.joined(separator: " · ")
        let today = dueToday == true
        return BriefEntry(sourceId: sourceId, text: "作业 \(t)",
                          time: today ? BriefTime.hhmm(due) : nil,
                          period: today ? BriefTime.period(due) : .afternoon, url: url,
                          kind: "assignment", matchTitle: title)
    }
}

extension BriefJob {
    func entry(_ kind: String) -> BriefEntry {
        let c = company ?? "?"
        let text: String
        switch kind {
        case "applied": text = "跟进 \(c) \(role ?? "")"
        case "reply": text = "回复 \(c)：\(action ?? summary ?? "")"
        default: text = "投递 \(c) \(role ?? "")"
        }
        return BriefEntry(sourceId: "job:\(kind):\(c):\(role ?? summary ?? "")",
                          text: text.trimmingCharacters(in: .whitespaces),
                          time: nil, period: .afternoon, url: url)
    }
}

extension BriefEmail {
    var sourceId: String { id ?? "mail:\(from ?? ""):\(subject ?? "")" }
    var entry: BriefEntry {
        let what = action ?? subject ?? summary ?? ""
        return BriefEntry(sourceId: sourceId, text: from.map { "\($0)：\(what)" } ?? what,
                          time: nil, period: .afternoon, url: url)
    }
}

extension BriefNews {
    var entry: BriefEntry {
        BriefEntry(sourceId: "news:\(headline ?? "")", text: "读 \(headline ?? "")",
                   time: nil, period: .afternoon, url: url)
    }
}

extension Brief {
    /// Combined schedule + reminders, ordered by start time (untimed last).
    var sortedSchedule: [BriefEvent] {
        schedule.enumerated().sorted { a, b in
            let da = BriefTime.parse(a.element.start), db = BriefTime.parse(b.element.start)
            switch (da, db) {
            case let (x?, y?): return x == y ? a.offset < b.offset : x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.offset < b.offset
            }
        }.map(\.element)
    }

    var counts: (applied: Int, replies: Int, leads: Int, emails: Int, news: Int) {
        (jobs.applied.count, jobs.replies.count, jobs.leads.count, emails.count, news.count)
    }

    /// Schedule items that fall on the brief's own date (recurring copies on
    /// other days are left to the newspaper).
    var ownDaySchedule: [BriefEvent] {
        sortedSchedule.filter { e in
            guard let d = date, let k = BriefTime.dayKey(e.start) else { return true }
            return k == d
        }
    }

    /// Items merged into the day's sections: every schedule item (class,
    /// event, deadline, reminder) on the brief's date, plus assignments due today.
    var autoAddEntries: [BriefEntry] {
        ownDaySchedule.map(\.entry) + assignments.filter { $0.dueToday == true }.map(\.entry)
    }

    /// Assignments not due today (shown as a compact line on the receipt).
    var upcomingAssignments: [BriefAssignment] { assignments.filter { $0.dueToday != true } }
}

// MARK: - Watcher

/// Watches `brief.json` for changes: a vnode source on the containing folder
/// (the writer puts a temp file next to it and renames it in) plus a 60 s fallback poll.
/// Reloads only when size / mtime / inode change, so idle cost is ~0.
final class BriefWatcher {
    private let url: URL
    private weak var store: TodoStore?
    private var source: DispatchSourceFileSystemObject?
    private var timer: Timer?
    private var stamp: String?
    private var pending: DispatchWorkItem?

    init(url: URL, store: TodoStore) {
        self.url = url
        self.store = store
    }

    func start() {
        reload()
        let dir = url.deletingLastPathComponent()
        let fd = open(dir.path, O_EVTONLY)
        if fd >= 0 {
            let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
            src.setEventHandler { [weak self] in self?.scheduleReload() }
            src.setCancelHandler { close(fd) }
            src.resume()
            source = src
        }
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.reload() }
        t.tolerance = 20
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func scheduleReload() {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.reload() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
    }

    func reload(force: Bool = false) {
        guard let store else { return }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            stamp = nil
            store.setBrief(.missing)
            return
        }
        let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let s = "\(attrs[.size] ?? 0)-\(mtime)-\(attrs[.systemFileNumber] ?? 0)"
        if !force, s == stamp { return }
        stamp = s
        guard let data = try? Data(contentsOf: url),
              let brief = try? JSONDecoder().decode(Brief.self, from: data) else {
            store.setBrief(.invalid)
            return
        }
        store.setBrief(.loaded(brief))
    }
}

extension Character {
    /// Rough "starts with an emoji" check for reminder titles like "💊 …".
    var isEmojiLike: Bool {
        unicodeScalars.first.map { $0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x238C) } ?? false
    }
}
