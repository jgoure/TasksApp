import Foundation
import SwiftUI

/// A calendar day as "yyyy-MM-dd" (sorts correctly as a string).
typealias Day = String

enum Days {
    static func day(_ d: Date) -> Day {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    static var today: Day { day(Date()) }
    static func parts(_ s: Day) -> (y: Int, m: Int, d: Int)? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? (p[0], p[1], p[2]) : nil
    }
    /// Noon on that day, so day arithmetic never trips over daylight saving.
    static func date(_ s: Day) -> Date {
        guard let p = parts(s) else { return Date() }
        return Calendar.current.date(from: DateComponents(year: p.y, month: p.m, day: p.d, hour: 12)) ?? Date()
    }
    static func add(_ s: Day, _ n: Int) -> Day {
        day(Calendar.current.date(byAdding: .day, value: n, to: date(s)) ?? date(s))
    }
    static func addMonths(_ s: Day, _ n: Int) -> Day {
        day(Calendar.current.date(byAdding: .month, value: n, to: date(s)) ?? date(s))
    }
    /// 0 = Sunday … 6 = Saturday
    static func weekday(_ s: Day) -> Int { Calendar.current.component(.weekday, from: date(s)) - 1 }
    static func nextWeekday(_ wd: Int, after s: Day) -> Day {
        var d = add(s, 1)
        while weekday(d) != wd { d = add(d, 1) }
        return d
    }
    static func nextMonday(after s: Day) -> Day { nextWeekday(1, after: s) }
    static func mondayOf(_ s: Day) -> Day {
        var d = s
        while weekday(d) != 1 { d = add(d, -1) }
        return d
    }
    static func fmt(_ s: Day, _ f: String) -> String {
        let df = DateFormatter()
        df.dateFormat = f
        return df.string(from: date(s))
    }
    static func rel(_ s: Day, today: Day = Days.today) -> String {
        if s == today { return "Today" }
        if s == add(today, 1) { return "Tomorrow" }
        if s == add(today, -1) { return "Yesterday" }
        if s > today && s <= add(today, 6) { return fmt(s, "EEE") }
        return fmt(s, "EEE M/d")
    }
}

/// The extras Reminders has no field for. Stored as the last line of a reminder's notes,
/// e.g. `#linkedin ~stretch ↻2`.
struct Meta: Equatable, Hashable {
    var labels: [String] = []
    var stretch = false
    var slips = 0
    var list: String? = nil       // undated list id: owe, blockers, someday…
    var parent: String? = nil     // parent reminder id (subtask)
    var order: Int? = nil         // manual order within a section
    var repeatToken: String? = nil // "daily" | "weekly": turned into a real Reminders repeat on load

    var line: String? {
        var t: [String] = labels.map { "#" + $0 }
        if stretch { t.append("~stretch") }
        if slips > 0 { t.append("↻\(slips)") }
        if let list { t.append("/" + list) }
        if let parent { t.append("^" + parent) }
        if let order { t.append("=\(order)") }
        if let repeatToken { t.append("*" + repeatToken) }
        return t.isEmpty ? nil : t.joined(separator: " ")
    }

    static func isWord(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    }

    /// A line counts as metadata only if every token on it is one of ours.
    static func parse(line: String) -> Meta? {
        let toks = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard !toks.isEmpty else { return nil }
        var m = Meta()
        for tok in toks {
            guard let first = tok.first else { return nil }
            let body = String(tok.dropFirst())
            switch first {
            case "#":
                guard isWord(body) else { return nil }
                let id = body.lowercased()
                if !m.labels.contains(id) { m.labels.append(id) }
            case "~":
                guard body.isEmpty || body == "stretch" else { return nil }
                m.stretch = true
            case "↻":
                guard let n = Int(body) else { return nil }
                m.slips = n
            case "/":
                guard isWord(body) else { return nil }
                m.list = body.lowercased()
            case "^":
                guard !body.isEmpty else { return nil }
                m.parent = body
            case "=":
                guard let n = Int(body) else { return nil }
                m.order = n
            case "*":
                guard body == "daily" || body == "weekly" else { return nil }
                m.repeatToken = body
            default:
                return nil
            }
        }
        return m
    }

    static func split(_ notes: String?) -> (notes: String, meta: Meta) {
        guard let notes, !notes.isEmpty else { return ("", Meta()) }
        var lines = notes.components(separatedBy: "\n")
        while let l = lines.last, l.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeLast() }
        guard let last = lines.last, let m = parse(line: last) else { return (notes, Meta()) }
        lines.removeLast()
        return (lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines), m)
    }

    static func join(_ notes: String, _ meta: Meta) -> String? {
        let n = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let l = meta.line else { return n.isEmpty ? nil : n }
        return n.isEmpty ? l : n + "\n\n" + l
    }
}

struct RepeatRule: Hashable {
    var unit: String   // daily | weekly | monthly | yearly
    var interval: Int
    var label: String {
        let names = ["daily": "day", "weekly": "week", "monthly": "month", "yearly": "year"]
        if interval == 1 { return unit }
        return "every \(interval) \(names[unit] ?? unit)s"
    }
}

struct TaskItem: Identifiable, Hashable {
    var id: String
    var title: String
    var notes: String = ""
    var due: Day? = nil
    var hour: Int? = nil
    var minute: Int? = nil
    var done = false
    var completedAt: Date? = nil
    var created: Date? = nil
    var meta = Meta()
    var repeatRule: RepeatRule? = nil

    var doneDay: Day? { completedAt.map(Days.day) }
    var timeText: String? {
        guard let h = hour else { return nil }
        let m = minute ?? 0
        let h12 = h % 12 == 0 ? 12 : h % 12
        return m == 0 ? "\(h12)\(h < 12 ? "am" : "pm")" : String(format: "%d:%02d%@", h12, m, h < 12 ? "am" : "pm")
    }
}

/// Where a task can go: a day (today's stretch part included) or an undated list.
enum Where: Hashable {
    case date(Day, stretch: Bool)
    case list(String)
}

/// The rules every way of changing a task follows (the app, drag and drop, Siri).
enum Rules {
    /// A task moved somewhere. Pushing a committed task later counts as a slip; stretch tasks were optional,
    /// so they never do. Only today can hold stretch tasks. Manual order is cleared (the caller re-numbers).
    static func moved(_ t: TaskItem, to w: Where, today: Day) -> TaskItem {
        var n = t
        switch w {
        case .list(let l):
            n.due = nil; n.hour = nil; n.minute = nil; n.meta.list = l; n.meta.stretch = false
        case .date(let d, let stretch):
            if !t.meta.stretch, let old = t.due, old <= today, d > old { n.meta.slips += 1 }
            n.due = d; n.meta.list = nil
            n.meta.stretch = stretch && d == today
        }
        n.meta.order = nil
        return n
    }
}

struct LabelDef: Codable, Hashable, Identifiable { var id: String; var name: String; var color: String }
struct ListDef: Codable, Hashable, Identifiable { var id: String; var name: String }

struct AppSettings: Codable, Equatable {
    var labels: [LabelDef]
    var lists: [ListDef]
    static let `default` = AppSettings(
        labels: [
            LabelDef(id: "conflict", name: "Conflict", color: "red"),
            LabelDef(id: "linkedin", name: "LinkedIn post", color: "violet"),
            LabelDef(id: "insurance", name: "Health insurance", color: "teal"),
        ],
        lists: [
            ListDef(id: "owe", name: "Owe"),
            ListDef(id: "blockers", name: "Blockers"),
            ListDef(id: "someday", name: "Someday"),
        ])

    func label(_ id: String) -> LabelDef {
        if let l = labels.first(where: { $0.id == id }) { return l }
        // A label used on a task but never defined: give it a stable color.
        let n = id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return LabelDef(id: id, name: id, color: Palette.names[n % Palette.names.count])
    }
    func findLabel(_ q: String) -> LabelDef? {
        let s = q.lowercased()
        return labels.first { $0.id == s } ?? labels.first { $0.name.lowercased().hasPrefix(s) || $0.id.hasPrefix(s) }
    }
    func findList(_ q: String) -> ListDef? {
        let s = q.lowercased()
        return lists.first { $0.id == s } ?? lists.first { $0.name.lowercased().hasPrefix(s) || $0.id.hasPrefix(s) }
    }
    static func slug(_ name: String) -> String {
        let s = name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        return String(s).split(separator: "-").joined(separator: "-")
    }
}

// MARK: - Colors

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
    init(light: UInt32, dark: UInt32) {
        #if os(macOS)
        self.init(nsColor: NSColor(name: nil) { ap in
            let isDark = ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let h = isDark ? dark : light
            return NSColor(srgbRed: CGFloat((h >> 16) & 0xFF) / 255, green: CGFloat((h >> 8) & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: 1)
        })
        #else
        self.init(uiColor: UIColor { tc in
            let h = tc.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((h >> 16) & 0xFF) / 255, green: CGFloat((h >> 8) & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: 1)
        })
        #endif
    }
}

/// System colors, so the app follows the platform's light and dark appearance, Increase Contrast and the user's accent.
/// Text uses the system text styles (`.body`, `.subheadline`…), which also follow Dynamic Type.
enum Theme {
    #if os(macOS)
    static let bg = Color(nsColor: .windowBackgroundColor)
    static let surface = Color(nsColor: .controlBackgroundColor)
    static let line = Color(nsColor: .separatorColor)
    static let faint = Color(nsColor: .tertiaryLabelColor)
    #else
    static let bg = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let line = Color(uiColor: .separator)
    static let faint = Color(uiColor: .tertiaryLabel)
    #endif
    static let ink = Color.primary
    static let muted = Color.secondary
    /// The app's tint. Matches the AccentColor asset; spelled out here because the widget has no asset catalog.
    static let accent = Color(light: 0x2F55D4, dark: 0x7C9BFF)
    static let accentInk = Color.white
    static let accentSoft = accent.opacity(0.14)
    static let warn = Color.orange
    static let warnSoft = Color.orange.opacity(0.13)
    /// System orange is too light to read as text on white, so text uses a deeper shade of it.
    static let warnInk = Color(light: 0x9A5800, dark: 0xFFB340)
}

enum Palette {
    static let names = ["red", "orange", "amber", "green", "teal", "blue", "violet", "pink"]
    private static let hex: [String: (UInt32, UInt32)] = [
        "red": (0xD33A35, 0xFF7A70), "orange": (0xDD6B20, 0xFF9D57), "amber": (0xB7860B, 0xE8BE45), "green": (0x2F8A4C, 0x6CCB8A),
        "teal": (0x128A86, 0x4FD1C9), "blue": (0x2C6FD6, 0x74A7FF), "violet": (0x7A4BD6, 0xB394FF), "pink": (0xC93F86, 0xF27DB9),
    ]
    static func color(_ name: String) -> Color {
        let h = hex[name] ?? hex["blue"]!
        return Color(light: h.0, dark: h.1)
    }
}

// MARK: - Board: the tasks arranged the way the screen shows them

struct Board {
    var today: Day
    var leftover: [TaskItem] = []
    var main: [TaskItem] = []
    var stretch: [TaskItem] = []
    var days: [(day: Day, items: [TaskItem])] = []
    var later: [(week: Day, items: [TaskItem])] = []
    var lists: [(list: ListDef, items: [TaskItem])] = []
    var children: [String: [TaskItem]] = [:]
    var doneDays: [(day: Day, items: [TaskItem])] = []

    static func ordered(_ a: [TaskItem]) -> [TaskItem] {
        a.sorted { x, y in
            let ox = x.meta.order ?? Int.max, oy = y.meta.order ?? Int.max
            if ox != oy { return ox < oy }
            let cx = x.created ?? .distantPast, cy = y.created ?? .distantPast
            if cx != cy { return cx < cy }
            return x.title < y.title
        }
    }

    /// The day a task shows under. A reminder with no date and no list (say, from Siri) counts as today.
    static func effectiveDay(_ t: TaskItem, today: Day) -> Day? {
        t.due ?? (t.meta.list == nil ? today : nil)
    }

    init(open: [TaskItem], done: [TaskItem], settings: AppSettings, today: Day, historyDays: Int = 30) {
        self.today = today
        let openIDs = Set(open.map(\.id))
        var kids: [String: [TaskItem]] = [:]
        var top: [TaskItem] = []
        for t in open {
            if let p = t.meta.parent, openIDs.contains(p) { kids[p, default: []].append(t) } else { top.append(t) }
        }
        for t in done { if let p = t.meta.parent, openIDs.contains(p) { kids[p, default: []].append(t) } }
        children = kids.mapValues { Board.ordered($0) }

        let end = Days.add(today, 6)
        var byDay: [Day: [TaskItem]] = [:], byWeek: [Day: [TaskItem]] = [:], byList: [String: [TaskItem]] = [:]
        for t in top {
            guard let d = Board.effectiveDay(t, today: today) else { byList[t.meta.list ?? "", default: []].append(t); continue }
            if d < today { leftover.append(t) }
            else if d == today { if t.meta.stretch { stretch.append(t) } else { main.append(t) } }
            else if d <= end { byDay[d, default: []].append(t) }
            else { byWeek[Days.mondayOf(d), default: []].append(t) }
        }
        leftover = leftover.sorted { ($0.due ?? "") < ($1.due ?? "") }
        main = Board.ordered(main)
        stretch = Board.ordered(stretch)
        days = (1...6).map { i in let d = Days.add(today, i); return (d, Board.ordered(byDay[d] ?? [])) }
        later = byWeek.keys.sorted().map { w in (w, byWeek[w]!.sorted { ($0.due ?? "", $0.meta.order ?? Int.max) < ($1.due ?? "", $1.meta.order ?? Int.max) }) }
        var defs = settings.lists
        for id in byList.keys.sorted() where !defs.contains(where: { $0.id == id }) { defs.append(ListDef(id: id, name: id.capitalized)) }
        lists = defs.map { l in (l, Board.ordered(byList[l.id] ?? [])) }

        let cutoff = Days.add(today, -historyDays)
        var dd: [Day: [TaskItem]] = [:]
        for t in done { if let d = t.doneDay, d >= cutoff { dd[d, default: []].append(t) } }
        doneDays = dd.keys.sorted().map { d in (d, dd[d]!.sorted { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) }) }
    }

    /// Open tasks top to bottom, as the keyboard walks them.
    var flatIDs: [String] {
        var out: [String] = []
        func push(_ a: [TaskItem]) { for t in a { out.append(t.id); for k in children[t.id] ?? [] where !k.done { out.append(k.id) } } }
        push(leftover); push(main); push(stretch)
        days.forEach { push($0.items) }; later.forEach { push($0.items) }; lists.forEach { push($0.items) }
        return out
    }
}
