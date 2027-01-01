import AppIntents
import EventKit
import WidgetKit
import SwiftUI

// MARK: - Choices Siri can fill straight from the spoken phrase

/// An undated list, read from the app's settings so new lists work in Siri without an update.
/// (Replaces the fixed Owe / Blockers / Someday enum. Saved shortcuts that used it must pick the list again.)
struct ListEntity: AppEntity {
    var id: String
    var name: String
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "List"
    static var defaultQuery = ListQuery()
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", synonyms: ["\(name) list", "my \(name) list"])
    }
}

struct ListQuery: EntityStringQuery {
    func all() async -> [ListEntity] {
        guard RK.hasAccess() else { return AppSettings.default.lists.map { ListEntity(id: $0.id, name: $0.name) } }
        let ek = EKEventStore()
        guard let cal = RK.calendar(ek, create: false) else { return [] }
        return await Light.settings(ek, cal).lists.map { ListEntity(id: $0.id, name: $0.name) }
    }
    func entities(for identifiers: [String]) async throws -> [ListEntity] { await all().filter { identifiers.contains($0.id) } }
    func entities(matching string: String) async throws -> [ListEntity] {
        let s = string.lowercased()
        return await all().filter { $0.name.lowercased().contains(s) || s.contains($0.name.lowercased()) }
    }
    func suggestedEntities() async throws -> [ListEntity] { await all() }
}

enum DayChoice: String, AppEnum {
    case today, tomorrow, monday, tuesday, wednesday, thursday, friday, saturday, sunday, nextWeek
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Day"
    static var caseDisplayRepresentations: [DayChoice: DisplayRepresentation] = [
        .today: "today", .tomorrow: "tomorrow", .monday: "Monday", .tuesday: "Tuesday", .wednesday: "Wednesday",
        .thursday: "Thursday", .friday: "Friday", .saturday: "Saturday", .sunday: "Sunday",
        .nextWeek: DisplayRepresentation(title: "next week", synonyms: ["next Monday"]),
    ]
    func day(from today: Day) -> Day {
        switch self {
        case .today: return today
        case .tomorrow: return Days.add(today, 1)
        case .nextWeek: return Days.nextMonday(after: today)
        default:
            let wd = ["sunday": 0, "monday": 1, "tuesday": 2, "wednesday": 3, "thursday": 4, "friday": 5, "saturday": 6][rawValue]!
            return Days.nextWeekday(wd, after: today)
        }
    }
}

// MARK: - Adding

enum TaskAdder {
    struct Result { var title: String; var summary: String }

    /// Parses what was said, applies any choice Siri already filled in, and saves the reminder.
    static func add(_ text: String, list: ListEntity?, when: DayChoice?, stretch: Bool) async throws -> Result? {
        guard RK.hasAccess() else { throw TasksIntentError.noAccess }
        let ek = EKEventStore()
        guard let cal = RK.calendar(ek, create: true) else { throw TasksIntentError.noList }
        let settings = await Light.settings(ek, cal)
        let today = Days.today
        var p = SpokenParser.parse(text, settings: settings, today: today)
        guard !p.title.isEmpty else { return nil }
        if let when { p.date = when.day(from: today); p.list = nil }
        if let list { p.list = list.id; p.date = nil; p.stretch = false; p.repeatUnit = nil }
        if stretch { p.date = today; p.list = nil; p.stretch = true }
        if p.date != today { p.stretch = false }
        var t = TaskItem(id: "", title: p.title)
        t.due = p.date
        t.meta.labels = p.labels
        t.meta.stretch = p.stretch
        t.meta.list = p.list
        let r = EKReminder(eventStore: ek)
        r.calendar = cal
        RK.write(t, to: r)
        if let u = p.repeatUnit, t.due != nil { RK.setRepeat(u, on: r) }
        try ek.save(r, commit: true)
        WidgetCenter.shared.reloadAllTimelines()
        return Result(title: p.title, summary: QuickParser.describe(p, settings: settings, today: today))
    }
}

enum TasksIntentError: Error, CustomLocalizedStringResourceConvertible {
    case noAccess, noList, notFound, couldNotSave
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noAccess: return "Open Tasks once first so it can use Reminders."
        case .noList: return "I couldn't find the Tasks list in Reminders."
        case .notFound: return "I couldn't find that task. It may already be done or deleted."
        case .couldNotSave: return "Reminders didn't save that change. Try again in a moment."
        }
    }
}

/// "Add a task in Tasks" → "What's the task?" → "Email Victoria on Friday".
/// Also understands "… to my Owe list", "… as a stretch", "… every Sunday", "… November 20th".
struct AddTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Add to Tasks"
    static var description = IntentDescription("Adds a task. Say when (\"tomorrow\", \"on Friday\", \"November 20th\"), or \"to my Owe list\", or \"as a stretch\".")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Task", requestValueDialog: "What's the task?") var text: String
    @Parameter(title: "List") var list: ListEntity?
    @Parameter(title: "Day") var when: DayChoice?
    @Parameter(title: "Stretch", default: false) var stretch: Bool

    init() {}
    init(list: ListEntity? = nil, when: DayChoice? = nil, stretch: Bool = false) {
        self.list = list; self.when = when; self.stretch = stretch
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$text) to Tasks") { \.$when; \.$list; \.$stretch }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let r = try await TaskAdder.add(text, list: list, when: when, stretch: stretch) else {
            return .result(dialog: "That task was empty.")
        }
        return .result(dialog: "Added \(r.title). \(r.summary).")
    }
}

/// Same as AddTaskIntent but always a stretch task, so "Add to my stretch tasks in Tasks" works.
struct AddStretchTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Add a Stretch Task"
    static var description = IntentDescription("Adds an optional task for today, below the stretch line.")
    static var openAppWhenRun: Bool = false
    @Parameter(title: "Task", requestValueDialog: "What's the stretch task?") var text: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let r = try await TaskAdder.add(text, list: nil, when: nil, stretch: true) else {
            return .result(dialog: "That task was empty.")
        }
        return .result(dialog: "Added \(r.title) as a stretch for today.")
    }
}

// MARK: - What's on today

struct TodayTasksIntent: AppIntent {
    static var title: LocalizedStringResource = "Today's Tasks"
    static var description = IntentDescription("Reads out what's on today, including stretch tasks and anything left over.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard RK.hasAccess() else { throw TasksIntentError.noAccess }
        let s = await Light.load()
        let today = Days.today
        let b = Board(open: s.open, done: [], settings: s.settings, today: today)
        // Dialog only, no snippet: with a snippet on screen Siri treats the words as a caption and often stays quiet.
        let said = TodaySpeech.text(b, doneToday: s.doneToday)
        return .result(dialog: IntentDialog(full: LocalizedStringResource(stringLiteral: said), supporting: LocalizedStringResource(stringLiteral: said)))
    }
}

enum TodaySpeech {
    static func list(_ items: [TaskItem]) -> String {
        let f = ListFormatter()
        return f.string(from: items.map(\.title)) ?? items.map(\.title).joined(separator: ", ")
    }
    static func text(_ b: Board, doneToday: Int) -> String {
        var out: [String] = []
        let n = b.main.count
        if n == 0 && b.stretch.isEmpty {
            out.append(doneToday > 0 ? "You're all done for today. You finished \(doneToday)." : "Nothing's on for today.")
        } else if n == 0 {
            out.append("Nothing you've committed to today.")
        } else {
            out.append("You have \(n) \(n == 1 ? "thing" : "things") today: \(list(b.main)).")
        }
        if !b.stretch.isEmpty { out.append("If there's time: \(list(b.stretch)).") }
        if !b.leftover.isEmpty {
            let k = b.leftover.count
            out.append("Plus \(k) left over from earlier: \(list(Array(b.leftover.prefix(4))))\(k > 4 ? ", and more" : "").")
        }
        if doneToday > 0 && (n > 0 || !b.stretch.isEmpty) { out.append("You've already finished \(doneToday).") }
        return out.joined(separator: " ")
    }
}

struct TodaySnippet: View {
    let board: Board
    let settings: AppSettings
    let doneToday: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(board.leftover.prefix(5)) { row($0, tint: Theme.warnInk) }
            ForEach(board.main.prefix(12)) { row($0, tint: Theme.ink) }
            if !board.stretch.isEmpty {
                HStack(spacing: 6) {
                    Text("stretch").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    Rectangle().fill(.secondary.opacity(0.4)).frame(height: 1)
                }
                ForEach(board.stretch.prefix(6)) { row($0, tint: Theme.muted) }
            }
            if board.main.isEmpty && board.stretch.isEmpty && board.leftover.isEmpty {
                Text(doneToday > 0 ? "All done for today." : "Nothing for today.").foregroundStyle(.secondary)
            }
        }
        .padding()
    }
    private func row(_ t: TaskItem, tint: Color) -> some View {
        HStack(spacing: 8) {
            Capsule().fill(t.meta.labels.first.map { Palette.color(settings.label($0).color) } ?? Color.clear).frame(width: 3, height: 16)
            Button(intent: CompleteTaskIntent(id: t.id)) { Image(systemName: "circle").foregroundStyle(.secondary) }
                .buttonStyle(.plain)
                .accessibilityLabel("Mark \(t.title) done")
            Text(t.title).foregroundStyle(tint).lineLimit(2)
            Spacer(minLength: 0)
            if let d = t.due, d < board.today { Text(Days.rel(d, today: board.today)).font(.caption).foregroundStyle(Theme.warnInk) }
        }
    }
}

// MARK: - Phrases

struct TasksShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddTaskIntent(), phrases: [
            "Add a task to \(.applicationName)",
            "Add a task in \(.applicationName)",
            "Add to \(.applicationName)",
            "New task in \(.applicationName)",
            "New \(.applicationName) task",
            "Add a \(.applicationName) task",
            "Add a task for \(\.$when) in \(.applicationName)",
            "Add a task for \(\.$when) to \(.applicationName)",
            "Add a \(.applicationName) task for \(\.$when)",
            "Add to my \(\.$list) list in \(.applicationName)",
            "Add to \(\.$list) in \(.applicationName)",
            "Add a task to \(\.$list) in \(.applicationName)",
            "Add to my \(.applicationName) \(\.$list) list",
        ], shortTitle: "Add to Tasks", systemImageName: "plus.circle")

        AppShortcut(intent: AddStretchTaskIntent(), phrases: [
            "Add a stretch task in \(.applicationName)",
            "Add a stretch task to \(.applicationName)",
            "Add to my stretch tasks in \(.applicationName)",
            "Add a \(.applicationName) stretch task",
            "New stretch task in \(.applicationName)",
        ], shortTitle: "Add a Stretch Task", systemImageName: "sparkles")

        AppShortcut(intent: FinishTaskIntent(), phrases: [
            "Finish \(\.$task) in \(.applicationName)",
            "Finish a task in \(.applicationName)",
            "I finished \(\.$task) in \(.applicationName)",
            "Mark \(\.$task) done in \(.applicationName)",
            "Check off \(\.$task) in \(.applicationName)",
            "Check off a task in \(.applicationName)",
        ], shortTitle: "Finish a Task", systemImageName: "checkmark.circle")

        AppShortcut(intent: MoveTaskIntent(), phrases: [
            "Move \(\.$task) in \(.applicationName)",
            "Move a task in \(.applicationName)",
            "Reschedule \(\.$task) in \(.applicationName)",
            "Push \(\.$task) in \(.applicationName)",
        ], shortTitle: "Move a Task", systemImageName: "calendar")

        AppShortcut(intent: TodayTasksIntent(), phrases: [
            "What do I have to do today in \(.applicationName)",
            "What's on my \(.applicationName) today",
            "What's on \(.applicationName) today",
            "What are my \(.applicationName) for today",
            "What are my \(.applicationName) today",
            "Read my \(.applicationName)",
            "Show my \(.applicationName) for today",
            "Today in \(.applicationName)",
            "What's left in \(.applicationName)",
        ], shortTitle: "Today's Tasks", systemImageName: "checklist")
    }
}

// MARK: - Tasks by name: finish and move

/// An open task, for "Finish [task]" and "Move [task]". Siri learns the titles from `suggestedEntities`,
/// refreshed with `updateAppShortcutParameters()` whenever the tasks change.
struct TaskEntity: AppEntity {
    var id: String
    var title: String
    var when: String
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Task"
    static var defaultQuery = TaskQuery()
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(when)")
    }
}

struct TaskQuery: EntityStringQuery {
    /// Open top-level tasks: left over and today first, then the rest of the week, later, and the lists.
    func open() async -> [TaskEntity] {
        let s = await Light.load()
        let today = Days.today
        let b = Board(open: s.open, done: [], settings: s.settings, today: today)
        func e(_ t: TaskItem) -> TaskEntity {
            let when: String
            if let d = Board.effectiveDay(t, today: today) { when = Days.rel(d, today: today) }
            else { when = s.settings.lists.first { $0.id == t.meta.list }?.name ?? "No date" }
            return TaskEntity(id: t.id, title: t.title, when: when)
        }
        let ordered = b.leftover + b.main + b.stretch + b.days.flatMap(\.items) + b.later.flatMap(\.items) + b.lists.flatMap(\.items)
        return ordered.map(e)
    }
    func entities(for identifiers: [String]) async throws -> [TaskEntity] {
        await open().filter { identifiers.contains($0.id) }
    }
    /// Best matches first: the whole title, then the start of it, then any word of it.
    func entities(matching string: String) async throws -> [TaskEntity] {
        let s = string.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !s.isEmpty else { return try await suggestedEntities() }
        let all = await open()
        func score(_ t: TaskEntity) -> Int {
            let x = t.title.lowercased()
            if x == s { return 0 }
            if x.hasPrefix(s) { return 1 }
            if x.contains(s) { return 2 }
            let words = Set(s.split(separator: " ").map(String.init))
            return words.contains(where: { $0.count > 2 && x.contains($0) }) ? 3 : 9
        }
        return all.map { ($0, score($0)) }.filter { $0.1 < 9 }.sorted { $0.1 < $1.1 }.map(\.0)
    }
    func suggestedEntities() async throws -> [TaskEntity] { Array(await open().prefix(40)) }
}

/// A task's place before a change, so a result card's Undo can put it back.
struct Prior: Codable {
    var due: String?
    var hour: Int?
    var minute: Int?
    var list: String?
    var stretch: Bool
    var slips: Int
    var order: Int?
    init(_ t: TaskItem) {
        due = t.due; hour = t.hour; minute = t.minute; list = t.meta.list
        stretch = t.meta.stretch; slips = t.meta.slips; order = t.meta.order
    }
    func apply(to t: inout TaskItem) {
        t.due = due; t.hour = hour; t.minute = minute; t.meta.list = list
        t.meta.stretch = stretch; t.meta.slips = slips; t.meta.order = order
    }
    var json: String { (try? String(data: JSONEncoder().encode(self), encoding: .utf8)) ?? "{}" }
    static func from(_ s: String) -> Prior? { try? JSONDecoder().decode(Prior.self, from: Data(s.utf8)) }
}

enum TaskWriter {
    static func reminder(_ id: String) throws -> (EKEventStore, EKReminder) {
        guard RK.hasAccess() else { throw TasksIntentError.noAccess }
        let ek = EKEventStore()
        guard let r = ek.calendarItem(withIdentifier: id) as? EKReminder else { throw TasksIntentError.notFound }
        return (ek, r)
    }
    static func changed() {
        WidgetCenter.shared.reloadAllTimelines()
        TasksShortcuts.updateAppShortcutParameters()
    }
}

/// "Finish [task] in Tasks". Same result as ticking it in the app: a repeating task logs a finished copy and moves on.
struct FinishTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Finish a Task"
    static var description = IntentDescription("Marks an open task as done.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Task", requestValueDialog: "Which task?") var task: TaskEntity

    init() {}
    init(task: TaskEntity) { self.task = task }

    static var parameterSummary: some ParameterSummary { Summary("Finish \(\.$task)") }

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let (ek, r) = try TaskWriter.reminder(task.id)
        let before = RK.item(r)
        guard !r.isCompleted else {
            return .result(dialog: "\(before.title) is already done.", view: ResultCard(title: before.title, line: "Already done", undo: nil as UndoFinishIntent?))
        }
        let today = Days.today
        let copy: String?
        do { copy = try RK.complete(r, on: nil, ek: ek, today: today) } catch { throw TasksIntentError.couldNotSave }
        TaskWriter.changed()
        let after = RK.item(r)
        let undo = UndoFinishIntent(id: before.id, copyID: copy ?? "", prior: Prior(before).json)
        if copy != nil, let next = after.due {
            let when = Days.rel(next, today: today)
            return .result(dialog: "Done. It's back \(when == "Today" || when == "Tomorrow" ? when.lowercased() : "on " + when).",
                           view: ResultCard(title: before.title, line: "Done · next " + when, undo: undo))
        }
        return .result(dialog: "Done: \(before.title).", view: ResultCard(title: before.title, line: "Done", undo: undo))
    }
}

/// "Move [task] in Tasks" → "To which day?" → "Friday". Follows the app's rules: slips count, stretch only for today.
struct MoveTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Move a Task"
    static var description = IntentDescription("Moves an open task to another day.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Task", requestValueDialog: "Which task?") var task: TaskEntity
    @Parameter(title: "Day", requestValueDialog: "To which day?") var day: DayChoice

    static var parameterSummary: some ParameterSummary { Summary("Move \(\.$task) to \(\.$day)") }

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let (ek, r) = try TaskWriter.reminder(task.id)
        let before = RK.item(r)
        guard !r.isCompleted else { throw TasksIntentError.notFound }
        let today = Days.today
        let d = day.day(from: today)
        let after = Rules.moved(before, to: .date(d, stretch: false), today: today)
        RK.write(after, to: r)
        do { try ek.save(r, commit: true) } catch { throw TasksIntentError.couldNotSave }
        TaskWriter.changed()
        let when = Days.rel(d, today: today)
        let spoken = when == "Today" || when == "Tomorrow" ? when.lowercased() : "to " + Days.fmt(d, "EEEE")
        let undo = UndoChangeIntent(id: before.id, prior: Prior(before).json)
        return .result(dialog: "Moved \(spoken).", view: ResultCard(title: before.title, line: "Moved to " + when, undo: undo))
    }
}

/// Undo on a Finish card: un-ticks the task, or for a repeating one removes the finished copy and moves it back.
struct UndoFinishIntent: AppIntent {
    static var title: LocalizedStringResource = "Undo Finish"
    static var isDiscoverable: Bool = false
    @Parameter(title: "Task ID") var id: String
    @Parameter(title: "Copy ID") var copyID: String
    @Parameter(title: "Before") var prior: String
    init() {}
    init(id: String, copyID: String, prior: String) { self.id = id; self.copyID = copyID; self.prior = prior }
    func perform() async throws -> some IntentResult {
        let (ek, r) = try TaskWriter.reminder(id)
        if !copyID.isEmpty, let c = ek.calendarItem(withIdentifier: copyID) as? EKReminder { try? ek.remove(c, commit: false) }
        var t = RK.item(r)
        t.done = false
        t.completedAt = nil
        Prior.from(prior)?.apply(to: &t)
        RK.write(t, to: r)
        try ek.save(r, commit: false)
        try ek.commit()
        TaskWriter.changed()
        return .result()
    }
}

/// Undo on a Move card: puts the task back where it was.
struct UndoChangeIntent: AppIntent {
    static var title: LocalizedStringResource = "Undo Change"
    static var isDiscoverable: Bool = false
    @Parameter(title: "Task ID") var id: String
    @Parameter(title: "Before") var prior: String
    init() {}
    init(id: String, prior: String) { self.id = id; self.prior = prior }
    func perform() async throws -> some IntentResult {
        let (ek, r) = try TaskWriter.reminder(id)
        var t = RK.item(r)
        Prior.from(prior)?.apply(to: &t)
        RK.write(t, to: r)
        try ek.save(r, commit: true)
        TaskWriter.changed()
        return .result()
    }
}

/// The card after a change: what happened, and Undo.
struct ResultCard<U: AppIntent>: View {
    let title: String
    let line: String
    let undo: U?
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).lineLimit(2)
                Text(line).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let undo {
                Button(intent: undo) { Text("Undo") }.buttonStyle(.bordered)
            }
        }
        .padding()
    }
}
