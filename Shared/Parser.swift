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

/// Turns how people say a task to Siri into the add box's shorthand, then parses it.
/// "Email Victoria on Friday." → "Email Victoria fri"
/// "Call Alex B to my owe list" → "Call Alex B /owe"
/// "Read the IRA guide as a stretch" → "Read the IRA guide ~"
/// "Dentist on November 20th" → "Dentist 11/20"
enum SpokenParser {
    static let months: [String: Int] = [
        "january": 1, "jan": 1, "february": 2, "feb": 2, "march": 3, "mar": 3, "april": 4, "apr": 4, "may": 5,
        "june": 6, "jun": 6, "july": 7, "jul": 7, "august": 8, "aug": 8, "september": 9, "sep": 9, "sept": 9,
        "october": 10, "oct": 10, "november": 11, "nov": 11, "december": 12, "dec": 12,
    ]
    static let preps: Set<String> = ["on", "by", "for", "this", "next", "due", "until", "til"]
    static let filler: Set<String> = ["to", "my", "the", "in", "on", "into", "onto", "for"]

    static func clean(_ s: String) -> String {
        s.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:\"'“”‘’ ")).lowercased()
    }

    static func shorthand(_ text: String, settings: AppSettings) -> String {
        var toks = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        // Drop trailing punctuation Siri adds ("tomorrow." / "list,").
        if let last = toks.last { let t = last.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:")); if t.isEmpty { toks.removeLast() } else { toks[toks.count - 1] = t } }
        var suffix: [String] = []
        var dateTaken = false
        func low(_ i: Int) -> String { i >= 0 && i < toks.count ? clean(toks[i]) : "" }
        var changed = true
        while changed && toks.count > 1 {
            changed = false
            let n = toks.count
            let l1 = low(n - 1), l2 = low(n - 2), l3 = low(n - 3)

            // "… as a stretch", "… as stretch", "… to my stretch tasks", "… stretch task"
            if l1 == "stretch" || ((l1 == "tasks" || l1 == "task" || l1 == "list") && l2 == "stretch") {
                var k = l1 == "stretch" ? 1 : 2
                let before = low(n - k - 1)
                if before == "a" && low(n - k - 2) == "as" { k += 2 }
                else if before == "as" || before == "my" || before == "to" { k += 1; if low(n - k - 1) == "to" && before == "my" { k += 1 } }
                // a bare "stretch" with nothing around it is probably part of the task ("Do a stretch")
                if k > 1 || l1 != "stretch" { toks.removeLast(min(k, n - 1)); suffix.append("~"); changed = true; continue }
            }

            // "… to my owe list", "… on the blockers list", "… to someday", "… in owe"
            var listWords = 0
            var cand = l1
            if l1 == "list" || l1 == "tasks" { cand = l2; listWords = 1 }
            if let l = settings.lists.first(where: { $0.name.lowercased() == cand || $0.id == cand }) {
                var k = listWords + 1
                while k < n - 1, filler.contains(low(n - k - 1)) { k += 1 }
                if k > listWords + 1 || listWords == 1 {
                    toks.removeLast(k); suffix.append("/" + l.id); changed = true; continue
                }
            }

            if dateTaken { continue }
            func takeDate(_ k: Int, _ token: String) {
                toks.removeLast(k)
                while toks.count > 1, preps.contains(low(toks.count - 1)) || low(toks.count - 1) == "the" { toks.removeLast() }
                suffix.append(token); dateTaken = true; changed = true
            }
            // "every day" / "every Sunday" / "daily" / "weekly"
            if l2 == "every", l1 == "day" || QuickParser.wd[l1] != nil { takeDate(2, "every " + l1); continue }
            if l1 == "daily" || l1 == "weekly" { takeDate(1, l1); continue }
            if l2 == "next", l1 == "week" { takeDate(2, "next week"); continue }
            if l1 == "today" || l1 == "tonight" { takeDate(1, "today"); continue }
            if l1 == "tomorrow" { takeDate(1, "tomorrow"); continue }
            if QuickParser.wd[l1] != nil { takeDate(1, l1); continue }
            // "November 20th", "Nov 20", "20th of November"
            let day = Int(l1.replacingOccurrences(of: "(st|nd|rd|th)$", with: "", options: .regularExpression))
            if let d = day, (1...31).contains(d), let m = months[l2] { takeDate(2, "\(m)/\(d)"); continue }
            let day3 = Int(l3.replacingOccurrences(of: "(st|nd|rd|th)$", with: "", options: .regularExpression))
            if let m = months[l1], l2 == "of", let d = day3, (1...31).contains(d) { takeDate(3, "\(m)/\(d)"); continue }
            if l1.range(of: #"^\d{1,2}/\d{1,2}(/\d{2,4})?$"#, options: .regularExpression) != nil { takeDate(1, l1); continue }
        }
        if let last = toks.last { toks[toks.count - 1] = last.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:")) }
        var title = toks.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if let f = title.first, f.isLowercase { title = f.uppercased() + title.dropFirst() }
        return ([title] + suffix.reversed()).joined(separator: " ")
    }

    static func parse(_ text: String, settings: AppSettings, today: Day) -> Parsed {
        QuickParser.parse(shorthand(text, settings: settings), settings: settings, today: today)
    }
}
