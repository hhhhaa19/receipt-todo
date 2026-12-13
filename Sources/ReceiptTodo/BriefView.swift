import SwiftUI
import AppKit

extension Layout {
    /// Taller briefs scroll inside the slip so the widget stays on screen.
    static var briefMaxHeight: CGFloat = 250
}

/// "今日简报 DAILY BRIEF" slip between the header and the day sections.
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
        // Title row (click to collapse / expand)
        HStack(spacing: 6) {
            Text("✉︎")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(theme.paper)
                .frame(width: 15, height: 15)
                .background(RoundedRectangle(cornerRadius: 2).fill(theme.ink))
            Text("今日简报 DAILY BRIEF").font(.receipt(12, .bold))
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
            Text("简报日期 FOR \(d)")
                .font(.receipt(9))
                .foregroundStyle(theme.stamp)
        }

        if collapsed {
            Text(summary(b))
                .font(.receipt(10))
                .foregroundStyle(theme.faint)
        } else if b.isEmpty {
            Text("— 今天没有要报的 NOTHING TO REPORT —")
                .font(.receipt(9))
                .foregroundStyle(theme.faint)
                .frame(maxWidth: .infinity)
        } else {
            ScrollView(.vertical) {
                BriefBody(brief: b, store: store, theme: theme)
                    .background(GeometryReader { g in
                        Color.clear.onChange(of: g.size.height, initial: true) { _, h in bodyHeight = h }
                    })
            }
            .scrollIndicators(bodyHeight > Layout.briefMaxHeight ? .automatic : .never)
            .frame(height: min(max(bodyHeight, 1), Layout.briefMaxHeight))
        }

        TearHandle(theme: theme, complete: false, completeLabel: "",
                   onPeel: onPeel, onRelease: onRelease, onTear: onTear)
    }

    private func summary(_ b: Brief) -> String {
        var parts: [String] = []
        if !b.schedule.isEmpty { parts.append("日程 \(b.schedule.count)") }
        if !b.assignments.isEmpty { parts.append("作业 \(b.assignments.count)") }
        let jobs = b.jobs.applied.count + b.jobs.replies.count + b.jobs.leads.count
        if jobs > 0 { parts.append("求职 \(jobs)") }
        if !b.emails.isEmpty { parts.append("邮件 \(b.emails.count)") }
        if !b.news.isEmpty { parts.append("要闻 \(b.news.count)") }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }
}

// MARK: - Body

private struct BriefBody: View {
    let brief: Brief
    @ObservedObject var store: TodoStore
    let theme: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !brief.schedule.isEmpty {
                heading("日程 SCHEDULE")
                ForEach(Array(brief.schedule.enumerated()), id: \.offset) { _, e in
                    BriefLine(theme: theme, store: store,
                              lead: BriefTime.hhmm(e.start) ?? "全天",
                              title: e.title ?? "(无标题)",
                              sub: [e.location, kindLabel(e.kind)].compactMap { $0 }.joined(separator: " · "),
                              strong: e.kind == "deadline",
                              entry: e.entry)
                }
            }

            if !brief.assignments.isEmpty {
                heading("作业 DUE")
                ForEach(Array(sortedAssignments.enumerated()), id: \.offset) { _, a in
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

            if !brief.jobs.isEmpty {
                heading("求职 JOBS")
                Text("投递 \(brief.jobs.applied.count) · 回复 \(brief.jobs.replies.count) · 新机会 \(brief.jobs.leads.count)")
                    .font(.receipt(10, .semibold))
                ForEach(Array(brief.jobs.replies.enumerated()), id: \.offset) { _, j in
                    BriefLine(theme: theme, store: store, lead: "回复",
                              title: j.company ?? "?",
                              sub: [j.summary, j.action.map { "→ \($0)" }].compactMap { $0 }.joined(separator: " "),
                              strong: true, entry: j.entry("reply"))
                }
                ForEach(Array(brief.jobs.applied.enumerated()), id: \.offset) { _, j in
                    BriefLine(theme: theme, store: store, lead: "已投",
                              title: j.company ?? "?",
                              sub: [j.role, BriefTime.monthDay(j.date)].compactMap { $0 }.joined(separator: " · "),
                              entry: j.entry("applied"))
                }
                ForEach(Array(brief.jobs.leads.enumerated()), id: \.offset) { _, j in
                    BriefLine(theme: theme, store: store, lead: "机会",
                              title: j.company ?? "?", sub: j.role ?? "",
                              entry: j.entry("lead"))
                }
            }

            if !brief.emails.isEmpty {
                heading("邮件 MAIL")
                ForEach(Array(sortedEmails.enumerated()), id: \.offset) { _, m in
                    BriefLine(theme: theme, store: store,
                              lead: m.isHigh ? "‼" : "·",
                              leadColor: m.isHigh ? theme.stamp : nil,
                              title: [m.from, m.subject].compactMap { $0 }.joined(separator: "｜"),
                              sub: m.action.map { "→ \($0)" } ?? (m.summary ?? ""),
                              strong: m.isHigh, entry: m.entry)
                }
            }

            if !brief.news.isEmpty {
                heading("要闻 NEWS")
                ForEach(newsGroups, id: \.0) { label, items in
                    Text(label).font(.receipt(9, .bold)).foregroundStyle(theme.faint).padding(.top, 1)
                    ForEach(Array(items.enumerated()), id: \.offset) { _, n in
                        BriefLine(theme: theme, store: store, lead: "·",
                                  title: n.headline ?? "", sub: n.summary ?? "", entry: n.entry)
                    }
                }
            }

            if !brief.notes.isEmpty {
                heading("备注 NOTES")
                ForEach(Array(brief.notes.enumerated()), id: \.offset) { _, n in
                    Text("· \(n)").font(.receipt(10)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.bottom, 2)
    }

    private var sortedAssignments: [BriefAssignment] {
        brief.assignments.enumerated().sorted { a, b in
            let ta = a.element.dueToday == true, tb = b.element.dueToday == true
            if ta != tb { return ta }
            return a.offset < b.offset
        }.map(\.element)
    }

    private var sortedEmails: [BriefEmail] {
        brief.emails.enumerated().sorted { a, b in
            if a.element.isHigh != b.element.isHigh { return a.element.isHigh }
            return a.offset < b.offset
        }.map(\.element)
    }

    private var newsGroups: [(String, [BriefNews])] {
        let known: [(String, String)] = [("economy", "经济 ECONOMY"), ("ai", "AI"), ("ai_infra", "AI INFRA")]
        var out: [(String, [BriefNews])] = []
        for (key, label) in known {
            let items = brief.news.filter { ($0.area ?? "").lowercased() == key }
            if !items.isEmpty { out.append((label, Array(items.prefix(3)))) }
        }
        let other = brief.news.filter { !known.map(\.0).contains(($0.area ?? "").lowercased()) }
        if !other.isEmpty { out.append(("其他 OTHER", Array(other.prefix(3)))) }
        return out
    }

    private func kindLabel(_ k: String?) -> String? {
        switch k {
        case "class": return "课"
        case "deadline": return "截止"
        default: return nil
        }
    }

    private func heading(_ t: String) -> some View {
        HStack(spacing: 6) {
            Text(t).font(.receipt(10, .bold))
            Rule(color: theme.faint, dash: [1, 2])
        }
        .padding(.top, 5)
    }
}

// MARK: - Line

/// One receipt line of the brief: [lead] title / sub ............ [+]
private struct BriefLine: View {
    let theme: Theme
    @ObservedObject var store: TodoStore
    var lead: String
    var leadBadge = false
    var leadColor: Color? = nil
    var title: String
    var sub: String = ""
    var strong = false
    let entry: BriefEntry

    @Local private var hover = false

    var body: some View {
        let added = store.hasTask(from: entry.sourceId)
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
                    .font(.receipt(11, strong ? .bold : .regular))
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

            Text(added ? "✓" : "+")
                .font(.receipt(12, .bold))
                .foregroundStyle(added ? theme.faint : theme.ink)
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { store.add(entry) } }
                .help(added ? "已在待办里 Already on the list" : "加入待办 Add to to-do")
        }
    }
}
