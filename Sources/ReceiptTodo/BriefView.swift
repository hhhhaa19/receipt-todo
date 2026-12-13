import SwiftUI
import AppKit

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

    /// Today's calendar lives inside the day sections (merged as to-dos), so
    /// the slip itself stays small: upcoming assignments in one line, and the
    /// folded newspaper.
    @ViewBuilder
    private func loaded(_ b: Brief) -> some View {
        let current = store.briefIsCurrent
        VStack(alignment: .leading, spacing: 5) {
            if current, !b.upcomingAssignments.isEmpty {
                DueLine(brief: b, store: store, theme: theme)
            }
            FoldedPaper(brief: b, store: store, theme: theme, stale: !current)
        }
        .padding(.top, 10)

        TearHandle(theme: theme, complete: false, completeLabel: "",
                   onPeel: onPeel, onRelease: onRelease, onTear: onTear)
    }
}

/// "作业 DUE  Lab 5 writeup 12/16 · …" on one line; tap to open the newspaper.
private struct DueLine: View {
    let brief: Brief
    @ObservedObject var store: TodoStore
    let theme: Theme

    var body: some View {
        let items = brief.upcomingAssignments.map { a in
            [a.title, BriefTime.monthDay(a.due)].compactMap { $0 }.joined(separator: " ")
        }
        HStack(spacing: 6) {
            Text("作业 DUE").font(.receipt(10, .bold))
            Text(items.joined(separator: " · "))
                .font(.receipt(10))
                .foregroundStyle(theme.faint)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { store.newspaperRequests.send() }
        .help(items.joined(separator: "\n"))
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
    var stale = false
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
                (Text("今日简报 THE DAILY BRIEF · ")
                 + Text(Self.md.string(from: date)).foregroundColor(stale ? theme.stamp : theme.ink))
                    .font(.custom("Songti SC", size: 11).weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .help(stale ? "简报不是今天的，日程未合并 Stale brief: nothing merged" : "")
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
