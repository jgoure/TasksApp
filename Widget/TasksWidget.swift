import WidgetKit
import SwiftUI
import AppIntents

struct TodayEntry: TimelineEntry {
    let date: Date
    var main: [TaskItem] = []
    var stretch: [TaskItem] = []
    var leftover = 0
    var doneToday = 0
    var settings = AppSettings.default
    var granted = true

    static let sample = TodayEntry(date: Date(), main: [
        TaskItem(id: "1", title: "Exercise"), TaskItem(id: "2", title: "Apply: MoeGo"), TaskItem(id: "3", title: "Draft LinkedIn post"),
    ], stretch: [TaskItem(id: "4", title: "Read IRA guide")])
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { .sample }
    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        if context.isPreview { completion(.sample); return }
        Task { completion(await entry()) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        Task {
            let e = await entry()
            let midnight = Calendar.current.startOfDay(for: Date()).addingTimeInterval(86_400 + 5)
            completion(Timeline(entries: [e], policy: .after(min(Date().addingTimeInterval(900), midnight))))
        }
    }
    private func entry() async -> TodayEntry {
        let s = await Light.load()
        let b = Board(open: s.open, done: [], settings: s.settings, today: Days.today)
        return TodayEntry(date: Date(), main: b.main, stretch: b.stretch, leftover: b.leftover.count, doneToday: s.doneToday, settings: s.settings, granted: s.granted)
    }
}

struct CheckStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(configuration.isOn ? Theme.accent : Theme.faint)
            .contentShape(Rectangle())
    }
}

struct TodayWidgetView: View {
    let e: TodayEntry
    @Environment(\.widgetFamily) private var family

    private var capacity: Int {
        switch family {
        case .systemSmall: return 4
        case .systemMedium: return 4
        default: return 12
        }
    }

    var body: some View {
        let main = Array(e.main.prefix(capacity))
        let room = capacity - main.count - (e.stretch.isEmpty ? 0 : 1)
        let stretch = Array(e.stretch.prefix(max(0, room)))
        let hidden = e.main.count + e.stretch.count - main.count - stretch.count
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: 5) {
                Text("Today").font(.headline.weight(.bold)).foregroundStyle(Theme.accent)
                if family != .systemSmall {
                    Text(summary).font(.subheadline).foregroundStyle(e.leftover > 0 ? Theme.warnInk : Theme.faint).lineLimit(1)
                }
                Spacer(minLength: 0)
                Link(destination: URL(string: "tasks://add")!) {
                    Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(Theme.accent)
                }
            }
            .padding(.bottom, 1)
            if !e.granted {
                Text("Open Tasks once to let it use Reminders.").font(.callout).foregroundStyle(Theme.muted)
            } else if main.isEmpty && stretch.isEmpty {
                Text(e.doneToday > 0 ? "All done for today." : "Nothing for today yet.").font(.callout).foregroundStyle(Theme.muted)
            } else {
                ForEach(main) { row($0) }
                if !stretch.isEmpty {
                    HStack(spacing: 5) {
                        Text("If there's time").font(.caption2.weight(.semibold)).foregroundStyle(Theme.muted)
                        Rectangle().fill(Theme.line).frame(height: 1)
                    }
                    ForEach(stretch) { row($0) }
                }
                if hidden > 0 { Text("+\(hidden) more").font(.caption).foregroundStyle(Theme.faint) }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.ink)
        .widgetURL(URL(string: family == .systemSmall ? "tasks://add" : "tasks://open"))
        .containerBackground(for: .widget) { Theme.surface }
    }

    private var summary: String {
        var parts: [String] = []
        if e.leftover > 0 { parts.append("\(e.leftover) left over") }
        if e.doneToday > 0 { parts.append("\(e.doneToday) done") }
        return parts.isEmpty ? Days.fmt(Days.day(e.date), "EEE M/d") : parts.joined(separator: " · ")
    }

    private func row(_ t: TaskItem) -> some View {
        HStack(spacing: 6) {
            Capsule().fill(t.meta.labels.first.map { Palette.color(e.settings.label($0).color) } ?? Color.clear).frame(width: 3, height: 14)
            Toggle(isOn: false, intent: CompleteTaskIntent(id: t.id)) { EmptyView() }.toggleStyle(CheckStyle())
            Text(t.title).font(.callout).lineLimit(1)
            Spacer(minLength: 0)
            if t.repeatRule != nil { Image(systemName: "repeat").font(.caption2).foregroundStyle(Theme.faint) }
        }
    }
}

@main
struct TasksWidgets: WidgetBundle {
    var body: some Widget {
        TasksWidget()
        #if os(iOS)
        AddTaskControl()
        #endif
    }
}

#if os(iOS)
/// Add Task for Control Center, the Lock Screen and the Action button (iOS 18).
struct AddTaskControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "TasksAddControl") {
            ControlWidgetButton(action: OpenNewTaskIntent()) {
                Label("Add Task", systemImage: "plus.circle")
            }
        }
        .displayName("Add Task")
        .description("Opens Tasks ready to add a task.")
    }
}
#endif

struct TasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TasksToday", provider: TodayProvider()) { TodayWidgetView(e: $0) }
            .configurationDisplayName("Today")
            .description("Today's tasks. Tick them off here, or press + to add one.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
