import Foundation
import EventKit
import SwiftUI
import WidgetKit
import os

let tasksLog = Logger(subsystem: "com.jgoure.tasks", category: "store")

/// Reminders helpers shared by the app and the widget.
enum RK {
    static let listName = "Tasks"
    /// One completed reminder holds the label and list definitions, so they follow iCloud to every device.
    static let settingsTitle = "⚙︎ Tasks app settings"

    static func hasAccess() -> Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    static func calendar(_ ek: EKEventStore, create: Bool) -> EKCalendar? {
        if let c = ek.calendars(for: .reminder).first(where: { $0.title == listName }) { return c }
        guard create, let src = ek.defaultCalendarForNewReminders()?.source ?? ek.sources.first(where: { $0.sourceType == .calDAV || $0.sourceType == .local }) else { return nil }
        let c = EKCalendar(for: .reminder, eventStore: ek)
        c.title = listName
        c.source = src
        do { try ek.saveCalendar(c, commit: true); return c } catch { return nil }
    }

    static func fetchAll(_ ek: EKEventStore, _ cal: EKCalendar) async -> [EKReminder] {
        await withCheckedContinuation { c in
            ek.fetchReminders(matching: ek.predicateForReminders(in: [cal])) { c.resume(returning: $0 ?? []) }
        }
    }

    static func rule(_ r: EKReminder) -> RepeatRule? {
        guard let x = r.recurrenceRules?.first else { return nil }
        let unit: String
        switch x.frequency {
        case .daily: unit = "daily"
        case .weekly: unit = "weekly"
        case .monthly: unit = "monthly"
        case .yearly: unit = "yearly"
        @unknown default: unit = "weekly"
        }
        return RepeatRule(unit: unit, interval: max(1, x.interval))
    }

    static func item(_ r: EKReminder) -> TaskItem {
        let (notes, meta) = Meta.split(r.notes)
        var t = TaskItem(id: r.calendarItemIdentifier, title: r.title ?? "")
        t.notes = notes
        t.meta = meta
        if let c = r.dueDateComponents, let y = c.year, let m = c.month, let d = c.day {
            t.due = String(format: "%04d-%02d-%02d", y, m, d)
            t.hour = c.hour
            t.minute = c.minute
        }
        t.done = r.isCompleted
        t.completedAt = r.completionDate
        t.created = r.creationDate
        t.repeatRule = rule(r)
        return t
    }

    static func setRepeat(_ unit: String?, on r: EKReminder) {
        for x in r.recurrenceRules ?? [] { r.removeRecurrenceRule(x) }
        guard let unit else { return }
        let f: EKRecurrenceFrequency = unit == "daily" ? .daily : unit == "monthly" ? .monthly : unit == "yearly" ? .yearly : .weekly
        r.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: f, interval: 1, end: nil))
    }

    /// Copies a task's fields onto its reminder. Does not save.
    static func write(_ t: TaskItem, to r: EKReminder) {
        if r.title != t.title { r.title = t.title }
        let oldDay = item(r).due
        if let d = t.due, let p = Days.parts(d) {
            var c = DateComponents(year: p.y, month: p.m, day: p.d)
            if let h = t.hour { c.hour = h; c.minute = t.minute ?? 0 }
            r.startDateComponents = nil
            r.dueDateComponents = c
            // Timed reminders carry an alarm at a fixed moment: move it along with the day.
            if let old = oldDay, old != d, let alarms = r.alarms {
                let delta = Days.date(d).timeIntervalSince(Days.date(old))
                for a in alarms { if let abs = a.absoluteDate { a.absoluteDate = abs.addingTimeInterval(delta) } }
            }
        } else if r.dueDateComponents != nil {
            setRepeat(nil, on: r)
            for a in r.alarms ?? [] { r.removeAlarm(a) }
            r.startDateComponents = nil
            r.dueDateComponents = nil
        }
        if t.done {
            if !r.isCompleted { r.isCompleted = true }
            if let c = t.completedAt, r.completionDate != c { r.completionDate = c }
        } else if r.isCompleted {
            r.isCompleted = false
        }
        let n = Meta.join(t.notes, t.meta)
        if r.notes != n { r.notes = n }
    }

    static func nextOccurrence(_ base: Day, rule: RepeatRule, doneOn: Day, today: Day) -> Day {
        func step(_ d: Day) -> Day {
            switch rule.unit {
            case "daily": return Days.add(d, rule.interval)
            case "monthly": return Days.addMonths(d, rule.interval)
            case "yearly": return Days.addMonths(d, 12 * rule.interval)
            default: return Days.add(d, 7 * rule.interval)
            }
        }
        if rule.unit == "daily" && rule.interval == 1 { return max(Days.add(max(base, doneOn), 1), today) }
        var n = step(base)
        var guardCount = 0
        while (n <= doneOn || n < today) && guardCount < 2000 { n = step(n); guardCount += 1 }
        return n
    }

    /// Marks a reminder done. A repeating one is logged as a finished copy and moved to its next date,
    /// the same result as ticking it in Reminders. Returns the id of the copy, if one was made.
    @discardableResult
    static func complete(_ r: EKReminder, on day: Day?, ek: EKEventStore, today: Day) throws -> String? {
        let t = item(r)
        let when = (day == nil || day == today) ? Date() : Days.date(day!)
        if let rule = t.repeatRule, t.meta.parent == nil, let cal = r.calendar {
            let copy = EKReminder(eventStore: ek)
            copy.calendar = cal
            copy.title = t.title
            var m = t.meta
            m.order = nil
            copy.notes = Meta.join(t.notes, m)
            if let d = t.due, let p = Days.parts(d) { copy.dueDateComponents = DateComponents(year: p.y, month: p.m, day: p.d) }
            copy.isCompleted = true
            copy.completionDate = when
            try ek.save(copy, commit: false)
            var n = t
            n.due = nextOccurrence(t.due ?? today, rule: rule, doneOn: day ?? today, today: today)
            n.meta.slips = 0
            n.meta.stretch = false
            write(n, to: r)
            try ek.save(r, commit: false)
            try ek.commit()
            return copy.calendarItemIdentifier
        }
        r.isCompleted = true
        r.completionDate = when
        try ek.save(r, commit: true)
        return nil
    }
}

struct Toast: Identifiable {
    let id = UUID()
    var text: String
    var undo: (() -> Void)? = nil
}

enum AccessState { case unknown, granted, denied }

@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    let ek = EKEventStore()

    @Published var open: [TaskItem] = []
    @Published var done: [TaskItem] = []
    @Published var settings = AppSettings.default
    @Published var access: AccessState = .unknown
    @Published var today: Day = Days.today
    @Published var toast: Toast? = nil
    @Published var loaded = false
    @Published var lastError: String? = nil

    private var cal: EKCalendar?
    private var refs: [String: EKReminder] = [:]
    private var settingsRef: EKReminder?
    private var observer: NSObjectProtocol?
    private var reloadWork: Task<Void, Never>?
    private var toastWork: Task<Void, Never>?
    private var started = false

    var board: Board { Board(open: open, done: done, settings: settings, today: today) }

    /// Called when the open tasks' titles change (the app refreshes Siri's task names here).
    static var titlesChanged: (() -> Void)?

    func start() async {
        if started { await reload(); return }
        started = true
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.scheduleReload() }
        }
        do { access = try await ek.requestFullAccessToReminders() ? .granted : .denied } catch { access = .denied }
        tasksLog.notice("access granted=\(self.access == .granted, privacy: .public)")
        await reload()
    }

    /// Asks the system to fetch from iCloud. The Mac can sit on changes made on another device until
    /// something asks. Anything that arrives triggers the store-changed notification and a reload.
    func pull() {
        guard access == .granted else { return }
        ek.refreshSourcesIfNecessary()
        scheduleReload()
    }

    func scheduleReload() {
        reloadWork?.cancel()
        reloadWork = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            if Task.isCancelled { return }
            await self?.reload()
        }
    }

    func reload() async {
        if access != .granted {
            guard RK.hasAccess() else { return }
            access = .granted
        }
        if cal == nil { ek.refreshSourcesIfNecessary(); cal = RK.calendar(ek, create: true) }
        guard let cal else { lastError = "Couldn't find or create the Tasks list in Reminders."; return }
        let all = await RK.fetchAll(ek, cal)
        var o: [TaskItem] = [], d: [TaskItem] = [], map: [String: EKReminder] = [:]
        var dirty = false
        var sref: EKReminder? = nil
        let now = Days.today
        for r in all {
            if r.title == RK.settingsTitle { sref = r; continue }
            var t = RK.item(r)
            if let tok = t.meta.repeatToken {
                // A repeat written as text (by Claude or the old web page): make it a real Reminders repeat.
                if !r.isCompleted && !r.hasRecurrenceRules {
                    if t.due == nil { t.due = now; t.meta.list = nil }
                    t.meta.repeatToken = nil
                    RK.write(t, to: r)
                    RK.setRepeat(tok, on: r)
                } else {
                    t.meta.repeatToken = nil
                    r.notes = Meta.join(t.notes, t.meta)
                }
                if (try? ek.save(r, commit: false)) != nil { dirty = true }
                t = RK.item(r)
            }
            map[t.id] = r
            if t.done { d.append(t) } else { o.append(t) }
        }
        if dirty { try? ek.commit() }
        refs = map
        settingsRef = sref
        let changed = o != open || now != today
        let titlesMoved = Set(o.map(\.title)) != Set(open.map(\.title))
        if o != open { open = o }
        if d != done { done = d }
        if now != today { today = now }
        var s = AppSettings.default
        if let json = sref?.notes?.data(using: .utf8), let dec = try? JSONDecoder().decode(AppSettings.self, from: json) { s = dec }
        if s != settings { settings = s }
        loaded = true
        tasksLog.notice("reload open=\(o.count, privacy: .public) done=\(d.count, privacy: .public) settings=\(sref != nil, privacy: .public) migrated=\(dirty, privacy: .public)")
        if changed { WidgetCenter.shared.reloadAllTimelines() }
        if titlesMoved { Store.titlesChanged?() }
    }

    // MARK: Lookups

    func item(_ id: String) -> TaskItem? { open.first { $0.id == id } ?? done.first { $0.id == id } }
    func effectiveDay(_ t: TaskItem) -> Day? { Board.effectiveDay(t, today: today) }
    func kids(of id: String) -> [TaskItem] { (open + done).filter { $0.meta.parent == id } }
    /// Labels defined in settings plus any others found on tasks.
    var allLabels: [LabelDef] {
        var out = settings.labels
        var seen = Set(out.map(\.id))
        for t in open { for l in t.meta.labels where !seen.contains(l) { seen.insert(l); out.append(settings.label(l)) } }
        return out
    }

    // MARK: Saving

    private func fail(_ e: Error) { tasksLog.error("error \(e.localizedDescription, privacy: .public)"); lastError = e.localizedDescription; say("Reminders error: " + e.localizedDescription) }

    private func setLocal(_ t: TaskItem) {
        open.removeAll { $0.id == t.id }
        done.removeAll { $0.id == t.id }
        if t.done { done.append(t) } else { open.append(t) }
    }

    @discardableResult
    private func save(_ items: [TaskItem]) -> Bool {
        var touched = false
        for t in items {
            guard let r = refs[t.id] else { continue }
            RK.write(t, to: r)
            do { try ek.save(r, commit: false); touched = true } catch { fail(error); ek.reset(); scheduleReload(); return false }
        }
        if touched { do { try ek.commit() } catch { fail(error); ek.reset(); scheduleReload(); return false } }
        items.forEach(setLocal)
        WidgetCenter.shared.reloadAllTimelines()
        scheduleReload()
        return true
    }
    @discardableResult private func save(_ t: TaskItem) -> Bool { save([t]) }

    /// What Undo needs to put tasks back, including the repeat and alerts Reminders keeps outside TaskItem.
    /// (Moving a task to an undated list clears both, so saving the old TaskItem alone can't restore them.)
    struct Snap {
        var item: TaskItem
        var rules: [EKRecurrenceRule]
        var alarms: [EKAlarm]
    }

    func snapshot(_ ids: [String]) -> [Snap] {
        ids.compactMap { id in
            guard let t = item(id), let r = refs[id] else { return nil }
            return Snap(item: t,
                        rules: (r.recurrenceRules ?? []).compactMap { $0.copy() as? EKRecurrenceRule },
                        alarms: (r.alarms ?? []).compactMap { $0.copy() as? EKAlarm })
        }
    }

    private static func apply(_ s: Snap, to r: EKReminder) {
        for x in r.recurrenceRules ?? [] { r.removeRecurrenceRule(x) }
        for x in s.rules { r.addRecurrenceRule(x.copy() as! EKRecurrenceRule) }
        for a in r.alarms ?? [] { r.removeAlarm(a) }
        for a in s.alarms { r.addAlarm(a.copy() as! EKAlarm) }
    }

    /// Puts tasks back exactly as they were when snapshotted.
    func restore(_ snaps: [Snap]) {
        var after: [TaskItem] = []
        for s in snaps {
            guard let r = refs[s.item.id] else { continue }
            RK.write(s.item, to: r)
            Store.apply(s, to: r)
            do { try ek.save(r, commit: false) } catch { fail(error); ek.reset(); scheduleReload(); return }
            after.append(RK.item(r))
        }
        do { try ek.commit() } catch { fail(error); ek.reset(); scheduleReload(); return }
        after.forEach(setLocal)
        WidgetCenter.shared.reloadAllTimelines()
        scheduleReload()
    }

    private func create(_ t: TaskItem, repeatUnit: String? = nil, like snap: Snap? = nil) -> TaskItem? {
        guard let cal else { return nil }
        let r = EKReminder(eventStore: ek)
        r.calendar = cal
        RK.write(t, to: r)
        if let repeatUnit, t.due != nil { RK.setRepeat(repeatUnit, on: r) }
        if let snap { Store.apply(snap, to: r) }
        do { try ek.save(r, commit: true) } catch { fail(error); return nil }
        refs[r.calendarItemIdentifier] = r
        var n = RK.item(r)
        if n.created == nil { n.created = Date() }
        setLocal(n)
        WidgetCenter.shared.reloadAllTimelines()
        scheduleReload()
        return n
    }

    private func remove(_ ids: [String]) {
        for id in ids {
            if let r = refs[id] { try? ek.remove(r, commit: false) }
            refs[id] = nil
            open.removeAll { $0.id == id }
            done.removeAll { $0.id == id }
        }
        do { try ek.commit() } catch { fail(error) }
        WidgetCenter.shared.reloadAllTimelines()
        scheduleReload()
    }

    // MARK: Toast

    func say(_ text: String, undo: (() -> Void)? = nil) {
        let t = Toast(text: text, undo: undo)
        toast = t
        toastWork?.cancel()
        toastWork = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if Task.isCancelled { return }
            if self?.toast?.id == t.id { self?.toast = nil }
        }
    }

    // MARK: Actions

    @discardableResult
    func add(_ p: Parsed, parent: String? = nil) -> TaskItem? {
        let title = p.title.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        var t = TaskItem(id: "", title: title)
        t.due = parent == nil ? p.date : nil
        t.meta.labels = p.labels
        t.meta.stretch = p.stretch
        t.meta.list = parent == nil ? p.list : nil
        t.meta.parent = parent
        return create(t, repeatUnit: parent == nil ? p.repeatUnit : nil)
    }

    func addText(_ text: String) -> TaskItem? {
        addParsed(QuickParser.parse(text, settings: settings, today: today))
    }

    /// Adds a task and says where it went, with Undo.
    @discardableResult
    func addParsed(_ p: Parsed) -> TaskItem? {
        guard let t = add(p) else { return nil }
        say("Added · " + QuickParser.describe(p, settings: settings, today: today)) { [weak self] in self?.remove([t.id]) }
        return t
    }

    func toggleDone(_ id: String, on day: Day? = nil) {
        guard let t = item(id) else { return }
        if t.done {
            var n = t
            n.done = false
            n.completedAt = nil
            save(n)
            return
        }
        guard let r = refs[id] else { return }
        do {
            let copyID = try RK.complete(r, on: day, ek: ek, today: today)
            let after = RK.item(r)
            setLocal(after)
            WidgetCenter.shared.reloadAllTimelines()
            scheduleReload()
            let next = copyID != nil ? after.due.map { " · next " + Days.rel($0, today: today) } ?? "" : ""
            say("Done: " + t.title + next) { [weak self] in
                guard let self else { return }
                if let copyID { Task { @MainActor in await self.reload(); self.remove([copyID]); self.save(t) } } else { self.save(t) }
            }
        } catch { fail(error); ek.reset(); scheduleReload() }
    }

    func sectionItems(_ w: Where) -> [TaskItem] {
        let b = board
        switch w {
        case .date(let d, let stretch):
            if d == today { return stretch ? b.stretch : b.main }
            if let x = b.days.first(where: { $0.day == d }) { return x.items }
            return Board.ordered(open.filter { $0.due == d && $0.meta.parent == nil })
        case .list(let l):
            return b.lists.first { $0.list.id == l }?.items ?? []
        }
    }

    /// Where a task sits now, as a drop target.
    func place(of t: TaskItem) -> Where {
        if let d = effectiveDay(t) { return .date(max(d, today), stretch: t.meta.stretch && d == today) }
        return .list(t.meta.list ?? settings.lists.first?.id ?? "someday")
    }

    func move(_ id: String, to w: Where, before: String? = nil, quiet: Bool = false) {
        move([id], to: w, before: before, quiet: quiet)
    }

    /// Moves several tasks as one change with one Undo. With `before`, they land in order just ahead of that task.
    func move(_ ids: [String], to w: Where, before: String? = nil, quiet: Bool = false) {
        let items = ids.compactMap { item($0) }.filter { !$0.done && $0.id != before }
        guard !items.isEmpty else { return }
        let moved = items.map { Rules.moved($0, to: w, today: today) }
        var batch = moved
        if let before {
            let moving = Set(items.map(\.id))
            var sec = sectionItems(w).filter { !moving.contains($0.id) }
            let idx = sec.firstIndex { $0.id == before } ?? sec.count
            sec.insert(contentsOf: moved, at: idx)
            batch = []
            for (i, x) in sec.enumerated() {
                var y = x
                y.meta.order = i + 1
                if y != item(x.id) { batch.append(y) }
            }
        }
        let undo = snapshot(batch.map(\.id))
        guard save(batch) else { return }
        if !quiet {
            let what = items.count == 1 ? "Moved" : "Moved \(items.count)"
            // An undated task can't repeat or alert, so Reminders drops both. Undo brings them back.
            var stopped = ""
            if case .list = w, items.contains(where: { $0.repeatRule != nil }) { stopped = " · repeat stopped" }
            say(what + " to " + describe(w) + stopped) { [weak self] in self?.restore(undo) }
        }
    }

    /// "Today", "Fri", "Today (stretch)", "Owe".
    func describe(_ w: Where) -> String {
        switch w {
        case .list(let l): return settings.lists.first { $0.id == l }?.name ?? l.capitalized
        case .date(let d, let s): return Days.rel(d, today: today) + (s && d == today ? " (stretch)" : "")
        }
    }

    /// Text dropped from another app: one task per line, at the drop target.
    @discardableResult
    func addLines(_ text: String, at w: Where) -> Int {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(50)
        var made: [String] = []
        for l in lines {
            var p = QuickParser.parse(l, settings: settings, today: today)
            switch w {
            case .date(let d, let s): p.date = d; p.list = nil; p.stretch = s && d == today
            case .list(let id): p.date = nil; p.list = id; p.stretch = false; p.repeatUnit = nil
            }
            if let t = add(p) { made.append(t.id) }
        }
        if !made.isEmpty {
            say((made.count == 1 ? "Added to " : "Added \(made.count) to ") + describe(w)) { [weak self] in self?.remove(made) }
        }
        return made.count
    }

    /// Adds a label to several tasks as one change with one Undo.
    func addLabel(_ label: String, to ids: [String]) {
        let items = ids.compactMap { item($0) }.filter { !$0.meta.labels.contains(label) }
        guard !items.isEmpty else { return }
        let undo = snapshot(items.map(\.id))
        let changed = items.map { t -> TaskItem in var n = t; n.meta.labels.append(label); return n }
        if save(changed) {
            let name = settings.label(label).name
            say(items.count == 1 ? "Labeled " + name : "Labeled \(items.count) " + name) { [weak self] in self?.restore(undo) }
        }
    }

    /// Move Up / Move Down: swaps a task with its neighbor in the same section (or among its parent's subtasks).
    func nudge(_ id: String, by d: Int) {
        guard let t = item(id), !t.done else { return }
        var sec: [TaskItem]
        if let p = t.meta.parent {
            sec = Board.ordered(kids(of: p).filter { !$0.done })
        } else {
            sec = sectionItems(place(of: t))
        }
        guard let i = sec.firstIndex(where: { $0.id == id }), sec.indices.contains(i + d) else { return }
        sec.swapAt(i, i + d)
        var batch: [TaskItem] = []
        for (k, x) in sec.enumerated() {
            var y = x
            y.meta.order = k + 1
            if y != item(x.id) { batch.append(y) }
        }
        save(batch)
    }

    func skip(_ id: String) {
        guard let t = item(id), let rule = t.repeatRule else { return }
        var n = t
        n.due = RK.nextOccurrence(t.due ?? today, rule: rule, doneOn: t.due ?? today, today: today)
        n.meta.stretch = false
        let undo = snapshot([id])
        if save(n) { say("Skipped to " + Days.rel(n.due!, today: today)) { [weak self] in self?.restore(undo) } }
    }

    func rename(_ id: String, _ title: String) {
        let s = title.trimmingCharacters(in: .whitespaces)
        guard var t = item(id), !s.isEmpty, s != t.title else { return }
        t.title = s
        save(t)
    }

    func delete(_ id: String) {
        guard let t = item(id) else { return }
        let kids = kids(of: id)
        let snap = snapshot([id]).first
        let kidSnaps = snapshot(kids.map(\.id))
        remove([id] + kids.map(\.id))
        say("Deleted: " + t.title) { [weak self] in
            guard let self, let p = self.create(t, like: snap) else { return }
            for var k in kidSnaps { k.item.meta.parent = p.id; _ = self.create(k.item, like: k) }
        }
    }

    func setNotes(_ id: String, _ notes: String) {
        let n = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var t = item(id), n != t.notes else { return }
        t.notes = n
        save(t)
    }

    /// Sets or clears a dated task's time. A time gets an alert at that moment, as in Reminders; clearing it removes alerts.
    func setTime(_ id: String, hour: Int?, minute: Int = 0) {
        guard var t = item(id), let r = refs[id] else { return }
        if hour != nil && t.due == nil { t.due = today; t.meta.list = nil }
        guard let day = t.due else { return }
        t.hour = hour
        t.minute = hour == nil ? nil : minute
        RK.write(t, to: r)
        for a in r.alarms ?? [] { r.removeAlarm(a) }
        if let hour, let p = Days.parts(day),
           let when = Calendar.current.date(from: DateComponents(year: p.y, month: p.m, day: p.d, hour: hour, minute: minute)) {
            r.addAlarm(EKAlarm(absoluteDate: when))
        }
        do { try ek.save(r, commit: true) } catch { fail(error); return }
        setLocal(RK.item(r))
        WidgetCenter.shared.reloadAllTimelines()
        scheduleReload()
    }

    func toggleLabel(_ id: String, _ label: String) {
        guard var t = item(id) else { return }
        if let i = t.meta.labels.firstIndex(of: label) { t.meta.labels.remove(at: i) } else { t.meta.labels.append(label) }
        save(t)
    }

    func toggleStretch(_ id: String) {
        guard var t = item(id), effectiveDay(t) == today else { return }
        t.meta.stretch.toggle()
        t.meta.order = nil
        if t.due == nil { t.due = today }
        save(t)
    }

    func setRepeat(_ id: String, _ unit: String?) {
        guard var t = item(id), let r = refs[id] else { return }
        if unit != nil && t.due == nil { t.due = today; t.meta.list = nil; RK.write(t, to: r) }
        RK.setRepeat(unit, on: r)
        do { try ek.save(r, commit: true) } catch { fail(error); return }
        setLocal(RK.item(r))
        scheduleReload()
    }

    func saveSettings(_ s: AppSettings) {
        guard let cal, let json = try? JSONEncoder().encode(s), let text = String(data: json, encoding: .utf8) else { return }
        let r = settingsRef ?? EKReminder(eventStore: ek)
        if settingsRef == nil { r.calendar = cal; r.title = RK.settingsTitle }
        r.notes = text
        r.isCompleted = true
        r.completionDate = Date(timeIntervalSince1970: 978_307_200) // 2001-01-01: keeps it at the bottom of Completed
        do { try ek.save(r, commit: true) } catch { fail(error); return }
        settingsRef = r
        settings = s
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Adds a label definition with the next unused color. Returns its id (an existing one if the name is taken).
    @discardableResult
    func createLabel(_ name: String) -> String? {
        let n = name.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let id = AppSettings.slug(n)
        guard !id.isEmpty else { return nil }
        if settings.labels.contains(where: { $0.id == id }) { return id }
        var s = settings
        let used = Set(s.labels.map(\.color))
        s.labels.append(LabelDef(id: id, name: n, color: Palette.names.first { !used.contains($0) } ?? "blue"))
        saveSettings(s)
        return id
    }

    /// Renames a label (its #id stays, so tasks keep it). A label only found on tasks gets defined here.
    func renameLabel(_ id: String, _ name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        var s = settings
        if let i = s.labels.firstIndex(where: { $0.id == id }) {
            guard s.labels[i].name != n else { return }
            s.labels[i].name = n
        } else {
            s.labels.append(LabelDef(id: id, name: n, color: settings.label(id).color))
        }
        saveSettings(s)
    }

    func setLabelColor(_ id: String, _ color: String) {
        var s = settings
        if let i = s.labels.firstIndex(where: { $0.id == id }) { s.labels[i].color = color }
        else { s.labels.append(LabelDef(id: id, name: settings.label(id).name, color: color)) }
        saveSettings(s)
    }

    /// Removes a label definition and takes it off every open task.
    func removeLabel(_ id: String) {
        var s = settings
        s.labels.removeAll { $0.id == id }
        saveSettings(s)
        let hit = open.filter { $0.meta.labels.contains(id) }.map { t -> TaskItem in var n = t; n.meta.labels.removeAll { $0 == id }; return n }
        if !hit.isEmpty { save(hit) }
    }
}
