import SwiftUI
import AppKit

extension Layout {
    /// A long schedule scrolls inside the slip so the widget stays on screen.
    static var briefMaxHeight: CGFloat = 220
}

/// Slip between the header and the day sections: the combined
/// "日程 · 提醒" list, assignments, and a folded newspaper that unfolds
/// into the full daily brief.
struct BriefStrip: View {
    @ObservedObject var store: TodoStore
    let theme: Theme
    let kraft: Bool
    let peel: CGFloat
    let fall: CGFloat
    let onPeel: (CGFloat) -> Void
    let onRelease: (Bool) -> Void
    let onTear: () -> Void

    @Local private var bodyHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            switch store.brief {
            case .missing:
                placeholder("暂无简报 NO BRIEF YET")
            case .invalid:
                placeholder("简报格式有误 BRIEF UNREADABLE")
            case .loaded(let b):
                loaded(b)
            }
        }
        .padding(.horizontal, Layout.pad)
        .padding(.bottom, 2)
        .modifier(TearableStrip(theme: theme, kraft: kraft, seed: 50, peel: peel, fall: fall))
    }

    private func placeholder(_ text: String) -> some View {
        HStack {
            Text("今日简报 DAILY BRIEF").font(.receipt(10, .bold))
            Spacer()
            Text(text).font(.receipt(9))
        }
        .foregroundStyle(theme.faint)
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private func loaded(_ b: Brief) -> some View {
        let collapsed = store.settings.briefCollapsed
        let events = b.sortedSchedule
        HStack(spacing: 6) {
            Text("⏱")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(theme.paper)
                .frame(width: 15, height: 15)
                .background(RoundedRectangle(cornerRadius: 2).fill(theme.ink))
            Text("日程 · 提醒 SCHEDULE").font(.receipt(12, .bold))
            Spacer()
            if let t = BriefTime.hhmm(b.generatedAt) {
                Text("更新于 \(t)").font(.receipt(9)).foregroundStyle(theme.faint)
            }
            Text(collapsed ? "▸" : "▾").font(.receipt(11)).foregroundStyle(theme.faint)
        }
        .padding(.top, 10)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.22)) { store.settings.briefCollapsed.toggle() }
        }
        .help(collapsed ? "展开 Expand" : "收起 Collapse")

        if let d = b.date, d != store.today.date {
            Text("简报日期 FOR \(d)").font(.receipt(9)).foregroundStyle(theme.stamp)
        }

        if collapsed {
            let r = events.filter(\.isReminder).count
            Text("日程 \(events.count - r) · 提醒 \(r)" + (b.assignments.isEmpty ? "" : " · 作业 \(b.assignments.count)"))
                .font(.receipt(10))
                .foregroundStyle(theme.faint)
        } else if events.isEmpty && b.assignments.isEmpty {
            Text("— 今天没有日程 NOTHING SCHEDULED —")
                .font(.receipt(9))
                .foregroundStyle(theme.faint)
                .frame(maxWidth: .infinity)
        } else {
            ScrollView(.vertical) {
                ScheduleList(brief: b, events: events, store: store, theme: theme)
                    .background(GeometryReader { g in
                        Color.clear.onChange(of: g.size.height, initial: true) { _, h in bodyHeight = h }
                    })
            }
            .scrollIndicators(bodyHeight > Layout.briefMaxHeight ? .automatic : .never)
            .frame(height: min(max(bodyHeight, 1), Layout.briefMaxHeight))
        }

        FoldedPaper(brief: b, store: store, theme: theme)
            .padding(.top, 4)

        TearHandle(theme: theme, complete: false, completeLabel: "",
                   onPeel: onPeel, onRelease: onRelease, onTear: onTear)
    }
}

// MARK: - Schedule list on the receipt

private struct ScheduleList: View {
    let brief: Brief
    let events: [BriefEvent]
    @ObservedObject var store: TodoStore
    let theme: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(events.enumerated()), id: \.offset) { _, e in
                BriefLine(theme: theme, store: store,
                          lead: BriefTime.hhmm(e.start) ?? "全天",
                          title: e.title ?? "(无标题)",
                          sub: [otherDay(e), nonEmpty(e.location), eventKindLabel(e.kind)].compactMap { $0 }.joined(separator: " · "),
                          strong: e.kind == "deadline",
                          light: e.isReminder,
                          entry: e.entry)
            }
            if !brief.assignments.isEmpty {
                HStack(spacing: 6) {
                    Text("作业 DUE").font(.receipt(10, .bold))
                    Rule(color: theme.faint, dash: [1, 2])
                }
                .padding(.top, 4)
                ForEach(Array(brief.sortedAssignments.enumerated()), id: \.offset) { _, a in
                    let today = a.dueToday == true
                    BriefLine(theme: theme, store: store,
                              lead: today ? (BriefTime.hhmm(a.due) ?? "今天") : (BriefTime.monthDay(a.due) ?? "—"),
                              leadBadge: today,
                              title: a.title ?? "(无标题)",
                              sub: [a.course, today ? "今天截止" : nil].compactMap { $0 }.joined(separator: " · "),
                              strong: today,
                              entry: a.entry)
                }
            }
        }
        .padding(.bottom, 2)
    }

    /// "12/14" for events that aren't on the brief's own day.
    private func otherDay(_ e: BriefEvent) -> String? {
        guard let day = BriefTime.dayKey(e.start), day != (brief.date ?? store.today.date) else { return nil }
        return BriefTime.monthDay(e.start)
    }
}

func eventKindLabel(_ k: String?) -> String? {
    switch k {
    case "class": return "课"
    case "deadline": return "截止"
    case "reminder": return "提醒"
    default: return nil
    }
}

func nonEmpty(_ s: String?) -> String? {
    guard let t = s?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return nil }
    return t
}

extension Brief {
    var sortedAssignments: [BriefAssignment] {
        assignments.enumerated().sorted { a, b in
            let ta = a.element.dueToday == true, tb = b.element.dueToday == true
            return ta != tb ? ta : a.offset < b.offset
        }.map(\.element)
    }

    var sortedEmails: [BriefEmail] {
        emails.enumerated().sorted { a, b in
            a.element.isHigh != b.element.isHigh ? a.element.isHigh : a.offset < b.offset
        }.map(\.element)
    }
}

// MARK: - Folded newspaper entry

/// A slim folded-newspaper strip; clicking it unfolds the full brief.
private struct FoldedPaper: View {
    let brief: Brief
    @ObservedObject var store: TodoStore
    let theme: Theme
    @Local private var hover = false

    private static let md: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M月d日"; return f
    }()

    private var countLine: String {
        let c = brief.counts
        var bits: [String] = []
        if c.applied > 0 { bits.append("投递 \(c.applied)") }
        if c.replies > 0 { bits.append("回信 \(c.replies)") }
        if c.emails > 0 { bits.append("邮件 \(c.emails)") }
        if c.news > 0 { bits.append("要闻 \(c.news)") }
        return bits.isEmpty ? "展开阅读 UNFOLD TO READ" : bits.joined(separator: " · ")
    }

    var body: some View {
        let date = brief.date.flatMap(Day.date) ?? Date()
        HStack(spacing: 7) {
            // tiny folded-paper glyph
            VStack(alignment: .leading, spacing: 2) {
                Rectangle().frame(width: 10, height: 2)
                Rectangle().frame(width: 10, height: 1)
                Rectangle().frame(width: 6, height: 1)
                Rectangle().frame(width: 10, height: 1)
            }
            .foregroundStyle(theme.ink)
            .frame(width: 16, height: 19)
            .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(theme.ink, lineWidth: 1.2))

            VStack(alignment: .leading, spacing: 1) {
                Text("今日简报 THE DAILY BRIEF · \(Self.md.string(from: date))")
                    .font(.custom("Songti SC", size: 11).weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(countLine)
                    .font(.receipt(9))
                    .foregroundStyle(theme.faint)
            }
            Spacer(minLength: 2)
            Text("▸").font(.receipt(12, .bold))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(theme.ink.opacity(hover ? 0.09 : 0.05))
        .overlay(Rectangle().stroke(theme.ink.opacity(0.55), lineWidth: 0.8))
        .contentShape(Rectangle())
        .onTapGesture { store.newspaperRequests.send() }
        .onHover { h in
            hover = h
            if h { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .help("展开报纸 Unfold the newspaper")
    }
}

// MARK: - Line

/// One receipt line of the brief: [lead] title / sub ............ [+]
struct BriefLine: View {
    let theme: Theme
    @ObservedObject var store: TodoStore
    var lead: String
    var leadBadge = false
    var leadColor: Color? = nil
    var title: String
    var sub: String = ""
    var strong = false
    var light = false
    let entry: BriefEntry

    @Local private var hover = false

    var body: some View {
        let link = entry.url != nil
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Group {
                if leadBadge {
                    Text(lead)
                        .font(.receipt(9, .bold))
                        .foregroundStyle(theme.paper)
                        .padding(.horizontal, 2)
                        .background(RoundedRectangle(cornerRadius: 2).fill(theme.ink))
                } else {
                    Text(lead)
                        .font(.receipt(10, leadColor != nil ? .heavy : .regular))
                        .foregroundStyle(leadColor ?? theme.faint)
                }
            }
            .frame(width: 38, alignment: .leading)

            VStack(alignment: .leading, spacing: 1) {
                Text(title + (link ? " ↗" : ""))
                    .font(.receipt(light ? 10 : 11, strong ? .bold : .regular))
                    .foregroundStyle(light ? theme.faint : theme.ink)
                    .underline(hover && link, color: theme.ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if !sub.isEmpty {
                    Text(sub)
                        .font(.receipt(9))
                        .foregroundStyle(theme.faint)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { openBriefURL(entry.url) }
            .onHover { h in
                guard link else { return }
                hover = h
                if h { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }

            Spacer(minLength: 2)
            AddChip(store: store, entry: entry, ink: theme.ink, faint: theme.faint)
        }
    }
}

/// "+" that turns into "✓" once the item is on the to-do list.
struct AddChip: View {
    @ObservedObject var store: TodoStore
    let entry: BriefEntry
    let ink: Color
    let faint: Color
    var size: CGFloat = 12

    var body: some View {
        let added = store.hasTask(from: entry.sourceId)
        Text(added ? "✓" : "+")
            .font(.receipt(size, .bold))
            .foregroundStyle(added ? faint : ink)
            .frame(width: size + 4, height: size + 4)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { store.add(entry) } }
            .help(added ? "已在待办里 Already on the list" : "加入待办 Add to to-do")
    }
}
