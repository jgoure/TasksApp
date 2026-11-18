import AppIntents
import EventKit
import WidgetKit

/// "Add to Tasks" for Siri and Shortcuts. Understands the same shorthand as the add box:
/// "Call Alex /owe", "Read IRA guide ~", "Dentist 11/20".
struct AddTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Add to Tasks"
    static var description = IntentDescription("Adds a task. End it with a day (fri, tomorrow, 11/20), #label, /list or ~ for a stretch task.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Task", requestValueDialog: "What's the task?") var text: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard RK.hasAccess() else { return .result(dialog: "Open Tasks once first so it can use Reminders.") }
        let ek = EKEventStore()
        guard let cal = RK.calendar(ek, create: true) else { return .result(dialog: "I couldn't find the Tasks list in Reminders.") }
        let settings = await Light.settings(ek, cal)
        let today = Days.today
        let p = QuickParser.parse(text, settings: settings, today: today)
        guard !p.title.isEmpty else { return .result(dialog: "That task was empty.") }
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
        return .result(dialog: "Added \(p.title): \(QuickParser.describe(p, settings: settings, today: today)).")
    }
}

struct TasksShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddTaskIntent(), phrases: ["Add to \(.applicationName)", "New task in \(.applicationName)", "Add a task to \(.applicationName)"], shortTitle: "Add to Tasks", systemImageName: "plus.circle")
    }
}
