import AppIntents
import EventKit
import WidgetKit
import SwiftUI

// MARK: - Choices Siri can fill straight from the spoken phrase

enum ListChoice: String, AppEnum {
    case owe, blockers, someday
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "List"
    static var caseDisplayRepresentations: [ListChoice: DisplayRepresentation] = [
        .owe: DisplayRepresentation(title: "Owe", synonyms: ["owe list", "owed", "owes", "things I owe"]),
        .blockers: DisplayRepresentation(title: "Blockers", synonyms: ["blocker", "blockers list", "blocked"]),
        .someday: DisplayRepresentation(title: "Someday", synonyms: ["some day", "someday list", "later list"]),
    ]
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
    static func add(_ text: String, list: ListChoice?, when: DayChoice?, stretch: Bool) async throws -> Result? {
        guard RK.hasAccess() else { throw TasksIntentError.noAccess }
        let ek = EKEventStore()
        guard let cal = RK.calendar(ek, create: true) else { throw TasksIntentError.noList }
        let settings = await Light.settings(ek, cal)
        let today = Days.today
        var p = SpokenParser.parse(text, settings: settings, today: today)
        guard !p.title.isEmpty else { return nil }
        if let when { p.date = when.day(from: today); p.list = nil }
        if let list { p.list = list.rawValue; p.date = nil; p.stretch = false; p.repeatUnit = nil }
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
    case noAccess, noList
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noAccess: return "Open Tasks once first so it can use Reminders."
        case .noList: return "I couldn't find the Tasks list in Reminders."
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
    @Parameter(title: "List") var list: ListChoice?
    @Parameter(title: "Day") var when: DayChoice?
    @Parameter(title: "Stretch", default: false) var stretch: Bool

    init() {}
    init(list: ListChoice? = nil, when: DayChoice? = nil, stretch: Bool = false) {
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
            Image(systemName: "circle").foregroundStyle(.secondary)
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
