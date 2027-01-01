#if os(iOS)
import SwiftUI
import UIKit
import TipKit

/// iPhone: tabs for the week, the undated lists and labels, what's done, and search.
struct PhoneShell: View {
    enum PhoneTab: Hashable { case week, lists, done, search }
    @ObservedObject private var store = Store.shared
    @ObservedObject private var ui = UIState.shared
    @State private var tab: PhoneTab = .week

    var body: some View {
        TabView(selection: $tab) {
            Tab("Week", systemImage: "calendar", value: PhoneTab.week) {
                NavigationStack {
                    page {
                        VStack(spacing: 0) {
                            TipView(SiriTip()).padding(.horizontal, 12).padding(.top, 6)
                            WeekView(showLists: false, showAddBar: false)
                        }
                    }
                        .navigationTitle("This Week")
                        .toolbar { addButton() }
                }
            }
            Tab("Lists", systemImage: "tray", value: PhoneTab.lists) {
                NavigationStack { ListsIndex() }
            }
            Tab("Done", systemImage: "checkmark.circle", value: PhoneTab.done) {
                NavigationStack {
                    page { HistoryView(embedded: true) }
                        .navigationTitle("Done")
                }
            }
            Tab(value: PhoneTab.search, role: .search) {
                NavigationStack { SearchTab() }
            }
        }
        // Hold a dragged task over a tab to switch to it.
        .springLoadingBehavior(.enabled)
        .onChange(of: ui.route) { _, r in if r == .done { tab = .done; ui.route = .week } }
        .sheet(isPresented: $ui.showNewTask) { NewTaskSheet(suffix: ui.newTaskSuffix) }
        .onOpenURL { url in if url.host == "add" { ui.newTaskSuffix = ""; ui.showNewTask = true } }
        .task { await SiriTip.visits.donate() }
        .appChrome()
    }

    @ViewBuilder private func page<V: View>(@ViewBuilder _ v: () -> V) -> some View {
        if store.access == .denied { DeniedView() } else { v().background(Theme.bg) }
    }
}


/// Shown now and then (at most weekly, after a few visits): a phrase Siri knows.
struct SiriTip: Tip {
    static let visits = Tips.Event(id: "weekVisit")
    var title: Text { Text("Finish Tasks by Voice") }
    var message: Text? { Text("Say \"Finish a task in Tasks\" to Siri, or \"Move a task in Tasks\". \"Add a task in Tasks\" works too.") }
    var image: Image? { Image(systemName: "waveform") }
    var rules: [Rule] { #Rule(Self.visits) { $0.donations.count >= 3 } }
}

/// The + in a page's toolbar. `suffix` presets a list (" /owe") or a label (" #insurance").
func addButton(_ suffix: String = "") -> some ToolbarContent {
    ToolbarItem(placement: .primaryAction) {
        Button {
            UIState.shared.newTaskSuffix = suffix
            UIState.shared.showNewTask = true
        } label: { Label("New Task", systemImage: "plus") }
    }
}

struct ListsIndex: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var ui = UIState.shared

    var body: some View {
        let board = store.board
        List {
            Section("Lists") {
                ForEach(board.lists, id: \.list.id) { l in
                    NavigationLink(value: Route.list(l.list.id)) {
                        Label(l.list.name, systemImage: "tray").badge(l.items.count)
                    }
                }
            }
            Section("Labels") {
                ForEach(store.allLabels) { l in
                    NavigationLink(value: Route.label(l.id)) {
                        Label {
                            Text(l.name)
                        } icon: {
                            Image(systemName: "circle.fill").foregroundStyle(Palette.color(l.color)).imageScale(.small)
                        }
                        .badge(store.open.filter { $0.meta.labels.contains(l.id) }.count)
                    }
                }
                Button { ui.newLabelFor = "" } label: { Label("New Label…", systemImage: "plus") }
                Button { ui.showLabels = true } label: { Label("Edit Labels…", systemImage: "pencil") }
            }
        }
        .navigationTitle("Lists")
        .navigationDestination(for: Route.self) { r in
            switch r {
            case .list(let id):
                ListPage(id: id, showAddBar: false).background(Theme.bg)
                    .navigationTitle(store.describe(.list(id)))
                    .toolbar { addButton(" /" + id) }
            case .label(let id):
                LabelPage(id: id, showAddBar: false).background(Theme.bg)
                    .navigationTitle(store.settings.label(id).name)
                    .toolbar { addButton(" #" + id) }
            default:
                EmptyView()
            }
        }
    }
}

struct SearchTab: View {
    @ObservedObject private var ui = UIState.shared
    var body: some View {
        Group {
            if ui.search.trimmingCharacters(in: .whitespaces).isEmpty {
                ContentUnavailableView("Search Tasks", systemImage: "magnifyingglass",
                                       description: Text("Find open and finished tasks by title or notes."))
            } else {
                SearchPage(query: ui.search).background(Theme.bg)
            }
        }
        .navigationTitle("Search")
        .searchable(text: $ui.search, prompt: "Tasks")
    }
}

// MARK: - New Task

struct NewTaskSheet: View {
    var suffix = ""
    enum When: Hashable { case typed, today, tomorrow, nextMonday, date, list(String) }
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var when: When = .typed
    @State private var date = Date()
    @State private var stretch = false
    @State private var labels: Set<String> = []
    @State private var repeatUnit: String? = nil
    @State private var newLabel = false
    @FocusState private var focused: Bool

    var body: some View {
        let p = parsed
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $text, axis: .vertical)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(add)
                } footer: {
                    Text(text.isEmpty ? "Shorthand works here too: fri, tomorrow, 11/20, /owe, #label, ~ for a stretch, every sun."
                                      : "→ " + QuickParser.describe(p, settings: store.settings, today: store.today))
                }
                Section {
                    Picker("When", selection: $when) {
                        Text("As Typed").tag(When.typed)
                        Text("Today").tag(When.today)
                        Text("Tomorrow").tag(When.tomorrow)
                        Text("Next Monday").tag(When.nextMonday)
                        Text("Pick a Date").tag(When.date)
                        ForEach(store.settings.lists) { l in Text("No Date · " + l.name).tag(When.list(l.id)) }
                    }
                    if when == .date {
                        DatePicker("Date", selection: $date, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                    }
                    if p.date == store.today {
                        Toggle("Only If There's Time", isOn: $stretch)
                    }
                    if p.date != nil {
                        Picker("Repeat", selection: $repeatUnit) {
                            Text("As Typed").tag(String?.none)
                            Text("Daily").tag(String?.some("daily"))
                            Text("Weekly").tag(String?.some("weekly"))
                            Text("Monthly").tag(String?.some("monthly"))
                        }
                    }
                }
                Section("Labels") {
                    ForEach(store.allLabels) { l in
                        Button { if labels.contains(l.id) { labels.remove(l.id) } else { labels.insert(l.id) } } label: {
                            HStack {
                                Image(systemName: "circle.fill").foregroundStyle(Palette.color(l.color)).imageScale(.small)
                                Text(l.name).foregroundStyle(Theme.ink)
                                Spacer()
                                if labels.contains(l.id) || p.labels.contains(l.id) { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            }
                        }
                        .accessibilityAddTraits(labels.contains(l.id) ? .isSelected : [])
                    }
                    Button("New Label…") { newLabel = true }
                }
            }
            .newLabelPrompt(isPresented: $newLabel) { labels.insert($0) }
            .navigationTitle("New Task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add).disabled(p.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }

    /// What's typed, with the choices made below applied on top.
    private var parsed: Parsed {
        var full = text
        if !suffix.isEmpty && !(suffix.hasPrefix(" /") && text.contains("/")) { full += suffix }
        var p = QuickParser.parse(full, settings: store.settings, today: store.today)
        let today = store.today
        switch when {
        case .typed: break
        case .today: p.date = today; p.list = nil
        case .tomorrow: p.date = Days.add(today, 1); p.list = nil
        case .nextMonday: p.date = Days.nextMonday(after: today); p.list = nil
        case .date: p.date = Days.day(date); p.list = nil
        case .list(let l): p.date = nil; p.list = l; p.repeatUnit = nil
        }
        if stretch && p.date == today { p.stretch = true }
        if p.date != today { p.stretch = false }
        if let repeatUnit, p.date != nil { p.repeatUnit = repeatUnit }
        for l in store.allLabels where labels.contains(l.id) && !p.labels.contains(l.id) { p.labels.append(l.id) }
        return p
    }

    private func add() {
        guard store.addParsed(parsed) != nil else { return }
        dismiss()
    }
}

// MARK: - Two-stage swipes

/// Swipe a row a little or a long way for two different actions, with matching VoiceOver actions.
/// Right: a little = today if there's time (or commit a stretch to today), a long way = tomorrow.
/// Left: a little = Owe (or back to today from Owe), a long way = delete. Subtasks and finished tasks only delete.
struct TwoStageSwipe: ViewModifier {
    let t: TaskItem
    var enabled = true
    @ObservedObject private var store = Store.shared
    @State private var dx: CGFloat = 0
    @State private var width: CGFloat = 375
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Action {
        var title: String
        var icon: String
        var color: Color
        var run: () -> Void
    }

    private var simple: Bool { t.done || t.meta.parent != nil }
    private var oweID: String { store.settings.lists.first { $0.id == "owe" }?.id ?? store.settings.lists.first?.id ?? "owe" }

    private var rightShort: Action? {
        guard !simple else { return nil }
        let today = store.today
        if t.meta.stretch && store.effectiveDay(t) == today {
            return Action(title: "Today", icon: "star", color: Theme.accent) { store.move(t.id, to: .date(today, stretch: false)) }
        }
        return Action(title: "If There's Time", icon: "sparkles", color: .teal) { store.move(t.id, to: .date(today, stretch: true)) }
    }
    private var rightLong: Action? {
        guard !simple else { return nil }
        return Action(title: "Tomorrow", icon: "arrow.right.circle", color: .indigo) { store.move(t.id, to: .date(Days.add(store.today, 1), stretch: false)) }
    }
    private var leftShort: Action {
        if simple { return leftLong }
        if t.due == nil && t.meta.list == oweID {
            return Action(title: "Today", icon: "star", color: Theme.accent) { store.move(t.id, to: .date(store.today, stretch: false)) }
        }
        return Action(title: store.describe(.list(oweID)), icon: "tray", color: .orange) { store.move(t.id, to: .list(oweID)) }
    }
    private var leftLong: Action {
        Action(title: "Delete", icon: "trash", color: .red) { store.delete(t.id) }
    }

    private var shortAt: CGFloat { 64 }
    /// Half the row, at most 220 points, and always well past the short stage. (Rows hosted in PhoneRow first
    /// lay out at zero width; without the floor every swipe counted as long.)
    private var longAt: CGFloat { max(shortAt + 90, min(220, width * 0.5)) }
    /// 0 = nothing, 1 = short, 2 = long.
    private var stage: Int { abs(dx) >= longAt ? 2 : (abs(dx) >= shortAt ? 1 : 0) }
    private var current: Action? {
        switch (dx > 0, stage) {
        case (_, 0): return nil
        case (true, 1): return rightShort
        case (true, _): return rightLong ?? rightShort
        case (false, 1): return leftShort
        case (false, _): return leftLong
        }
    }

    func body(content: Content) -> some View {
        if !enabled {
            content
        } else {
            content
                .offset(x: dx)
                .background(alignment: dx > 0 ? .leading : .trailing) { backdrop }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .gesture(HorizontalPan(onChange: changed, onEnd: ended))
                .sensoryFeedback(.selection, trigger: stage) { _, s in s > 0 }
                .accessibilityActions {
                    if let a = rightShort { Button(a.title, action: a.run) }
                    if let a = rightLong { Button(a.title, action: a.run) }
                    if !simple { Button(leftShort.title, action: leftShort.run) }
                    Button(leftLong.title, action: leftLong.run)
                }
        }
    }

    @ViewBuilder private var backdrop: some View {
        if dx != 0 {
            let a = current
            ZStack(alignment: dx > 0 ? .leading : .trailing) {
                (a?.color ?? Theme.line).opacity(a == nil ? 0.5 : 1)
                if let a {
                    Label(a.title, systemImage: a.icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .lineLimit(1)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private func changed(_ x: CGFloat) {
        // No action that way: let it give a little, then resist.
        let blocked = x > 0 && rightShort == nil
        dx = blocked ? x * 0.15 : x
    }

    private func ended(_ x: CGFloat) {
        let a = current
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85)) { dx = 0 }
        a?.run()
    }
}

/// A horizontal pan that only starts when the finger moves mostly sideways, so vertical scrolling is untouched.
struct HorizontalPan: UIGestureRecognizerRepresentable {
    var onChange: (CGFloat) -> Void
    var onEnd: (CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.delegate = context.coordinator
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        let x = g.translation(in: g.view).x
        switch g.state {
        case .began, .changed: onChange(x)
        case .ended: onEnd(x)
        case .cancelled, .failed: onEnd(0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return true }
            let v = p.velocity(in: p.view)
            return abs(v.x) > abs(v.y) * 1.5
        }
    }
}
#endif
