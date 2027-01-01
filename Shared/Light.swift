import Foundation
import EventKit
import AppIntents

/// A quick read of Reminders for the widget and for Siri: open tasks plus the settings, nothing else.
enum Light {
    struct Snapshot {
        var open: [TaskItem] = []
        var doneToday = 0
        var settings = AppSettings.default
        var granted = true
    }

    private static func fetch(_ ek: EKEventStore, _ p: NSPredicate) async -> [EKReminder] {
        await withCheckedContinuation { c in ek.fetchReminders(matching: p) { c.resume(returning: $0 ?? []) } }
    }

    static func settings(_ ek: EKEventStore, _ cal: EKCalendar) async -> AppSettings {
        // The settings reminder is stamped as completed on 2001-01-01, so a narrow date range finds it cheaply.
        let t0 = Date(timeIntervalSince1970: 978_307_200)
        let p = ek.predicateForCompletedReminders(withCompletionDateStarting: t0.addingTimeInterval(-86_400), ending: t0.addingTimeInterval(86_400), calendars: [cal])
        for r in await fetch(ek, p) where r.title == RK.settingsTitle {
            if let d = r.notes?.data(using: .utf8), let s = try? JSONDecoder().decode(AppSettings.self, from: d) { return s }
        }
        return .default
    }

    static func load() async -> Snapshot {
        guard RK.hasAccess() else { return Snapshot(granted: false) }
        let ek = EKEventStore()
        guard let cal = RK.calendar(ek, create: false) else { return Snapshot() }
        var s = Snapshot()
        s.open = await fetch(ek, ek.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: [cal])).map(RK.item)
        let start = Calendar.current.startOfDay(for: Date())
        s.doneToday = await fetch(ek, ek.predicateForCompletedReminders(withCompletionDateStarting: start, ending: nil, calendars: [cal])).count
        s.settings = await settings(ek, cal)
        return s
    }
}

/// Ticks a task off from the widget.
struct CompleteTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Complete Task"
    static var isDiscoverable: Bool = false
    @Parameter(title: "Task ID") var id: String
    init() {}
    init(id: String) { self.id = id }
    func perform() async throws -> some IntentResult {
        let ek = EKEventStore()
        if let r = ek.calendarItem(withIdentifier: id) as? EKReminder, !r.isCompleted {
            try RK.complete(r, on: nil, ek: ek, today: Days.today)
        }
        return .result()
    }
}

#if os(iOS)
/// The Add Task button in Control Center and on the Lock Screen: opens the app's New Task sheet.
struct OpenNewTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "New Task"
    static var description = IntentDescription("Opens Tasks ready to add a task.")
    static var openAppWhenRun: Bool = true
    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(URL(string: "tasks://add")!))
    }
}
#endif
