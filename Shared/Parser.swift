import Foundation

struct Parsed {
    var title = ""
    var date: Day? = nil
    var list: String? = nil
    var labels: [String] = []
    var stretch = false
    var repeatUnit: String? = nil
}

/// Quick add: trailing words set the date, label, list, stretch and repeat.
/// `Apply: MoeGo fri` · `Call Alex /owe` · `Read IRA docs ~` · `Exercise every day` · `Dentist 11/20 #conflict`
enum QuickParser {
    static let wd: [String: Int] = [
        "sun": 0, "sunday": 0, "mon": 1, "monday": 1, "tue": 2, "tues": 2, "tuesday": 2, "wed": 3, "wednesday": 3,
        "thu": 4, "thur": 4, "thurs": 4, "thursday": 4, "fri": 5, "friday": 5, "sat": 6, "saturday": 6,
    ]

    static func parse(_ text: String, settings: AppSettings, today: Day) -> Parsed {
        var toks = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var r = Parsed()
        var dateSet = false
        var changed = true
        while toks.count > 1 && changed {
            changed = false
            let last = toks[toks.count - 1], low = last.lowercased()
            let prev = toks.count >= 2 ? toks[toks.count - 2].lowercased() : ""
            func take(_ n: Int) { toks.removeLast(n); changed = true }
            if low == "~" { r.stretch = true; take(1); continue }
            if last.hasPrefix("#"), Meta.isWord(String(last.dropFirst())), let l = settings.findLabel(String(last.dropFirst())) {
                if !r.labels.contains(l.id) { r.labels.insert(l.id, at: 0) }
                take(1); continue
            }
            if last.hasPrefix("/"), Meta.isWord(String(last.dropFirst())), let l = settings.findList(String(last.dropFirst())) {
                r.list = l.id; take(1); continue
            }
            if dateSet { continue }
            if prev == "every", toks.count > 2, low == "day" || wd[low] != nil {
                r.repeatUnit = low == "day" ? "daily" : "weekly"
                r.date = low == "day" ? today : (Days.weekday(today) == wd[low]! ? today : Days.nextWeekday(wd[low]!, after: today))
                dateSet = true; take(2); continue
            }
            if low == "daily" { r.repeatUnit = "daily"; take(1); continue }
            if low == "weekly" { r.repeatUnit = "weekly"; take(1); continue }
            if prev == "next", low == "week", toks.count > 2 { r.date = Days.nextMonday(after: today); dateSet = true; take(2); continue }
            if low == "today" || low == "tod" { r.date = today; dateSet = true; take(1); continue }
            if low == "tomorrow" || low == "tom" || low == "tmrw" { r.date = Days.add(today, 1); dateSet = true; take(1); continue }
            if let w = wd[low] { r.date = Days.nextWeekday(w, after: today); dateSet = true; take(1); continue }
            let p = low.split(separator: "/", omittingEmptySubsequences: false).map { Int($0) }
            if (p.count == 2 || p.count == 3), !p.contains(where: { $0 == nil }), let mo = p[0], let da = p[1], (1...12).contains(mo), (1...31).contains(da) {
                let ty = Days.parts(today)?.y ?? 2026
                var yr = ty
                if p.count == 3, let y = p[2] { yr = y < 100 ? 2000 + y : y }
                var d = String(format: "%04d-%02d-%02d", yr, mo, da)
                if p.count == 2 && d < today { d = String(format: "%04d-%02d-%02d", yr + 1, mo, da) }
                r.date = d; dateSet = true; take(1); continue
            }
        }
        r.title = toks.joined(separator: " ")
        if r.list != nil { r.date = nil; r.stretch = false; r.repeatUnit = nil }
        else if !dateSet { r.date = today }
        if r.date != today { r.stretch = false }
        return r
    }

    static func describe(_ p: Parsed, settings: AppSettings, today: Day) -> String {
        var parts: [String] = []
        if let d = p.date { parts.append(Days.rel(d, today: today) + (p.stretch ? " (stretch)" : "")) }
        else { parts.append("No date · " + (settings.lists.first { $0.id == p.list }?.name ?? "")) }
        for id in p.labels { parts.append(settings.label(id).name) }
        if let r = p.repeatUnit { parts.append("repeats " + r) }
        return parts.joined(separator: " · ")
    }
}
