import SwiftUI

/// A page of the app: the sidebar on the Mac, the tabs on iPhone.
enum Route: Hashable {
    case week, done, list(String), label(String)
}

@MainActor
final class UIState: ObservableObject {
    static let shared = UIState()
    @Published var route: Route? = .week
    @Published var search = ""
    /// True while the task list (not a text field) has keyboard focus, so single-key commands are safe.
    @Published var listFocused = false
    /// Open tasks top to bottom on the page showing, for the keyboard and for picking the next selection.
    var order: [String] = []
    @Published var sel: String? = nil
    /// Extra tasks picked with Command- or Shift-click (Mac), dragged together with `sel`.
    @Published var selected: Set<String> = []
    var allSelected: Set<String> { selected.union(sel.map { [$0] } ?? []) }
    /// The tasks being dragged, so drop targets can name what will happen. Cleared on drop.
    @Published var dragging: [String]? = nil
    /// The row a drag is over, so its section doesn't light up as well: one highlighted target at a time.
    @Published var dropRow: String? = nil
    @Published var renaming: String? = nil
    @Published var datePick: String? = nil
    @Published var subFor: String? = nil
    @Published var showNewTask = false
    /// Presets the New Task sheet: " /owe" on a list's page, " #insurance" on a label's.
    @Published var newTaskSuffix = ""
    /// The task whose details sheet is open (iPhone).
    @Published var detail: String? = nil
    @Published var focusAdd = 0   // bump to put the cursor in the add box
}

extension View {
    /// A menu that shows only its label: no border, no arrow.
    @ViewBuilder func bareMenu() -> some View {
        #if os(macOS)
        self.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        #else
        self.menuIndicator(.hidden)
        #endif
    }
}

/// Top-level rows with their subtasks under them, and the subtask field when one is being added.
struct RowGroup: View {
    let items: [TaskItem]
    let board: Board
    var showDay = false
    var droppable = true
    @ObservedObject private var ui = UIState.shared
    var body: some View {
        ForEach(items) { t in
            TaskRow(t: t, showDay: showDay, droppable: droppable)
            ForEach(board.children[t.id] ?? []) { k in TaskRow(t: k, indent: true) }
            if ui.subFor == t.id { SubtaskField(parent: t.id) }
        }
    }
}

extension Board {
    /// The open rows of these tasks, subtasks included, top to bottom.
    func ids(_ items: [TaskItem]) -> [String] {
        items.flatMap { t in [t.id] + (children[t.id] ?? []).filter { !$0.done }.map(\.id) }
    }
}

struct TaskRow: View {
    let t: TaskItem
    var indent = false
    var showDay = false
    var plain = false        // menu bar: no selection, drag or rename-on-click
    var droppable = true
    @ObservedObject private var store = Store.shared
    @ObservedObject private var ui = UIState.shared
    @State private var hover = false
    @State private var dropTargeted = false
    @State private var draft = ""
    @FocusState private var editing: Bool

    private var selected: Bool { !plain && (ui.sel == t.id || ui.selected.contains(t.id)) }

    var body: some View {
        let labels = t.meta.labels.map { store.settings.label($0) }
        let core = HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button { store.toggleDone(t.id) } label: {
                Image(systemName: t.done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(t.done ? Theme.accent : Theme.faint)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(t.done ? "Mark not done" : "Mark done")
            .accessibilityLabel(t.done ? "Mark not done" : "Mark done")
            VStack(alignment: .leading, spacing: 2) {
                if ui.renaming == t.id && !plain {
                    TextField("Title", text: $draft)
                        .textFieldStyle(.plain)
                        .font(.body)
                        .focused($editing)
                        .onAppear { draft = t.title; editing = true }
                        .onSubmit { store.rename(t.id, draft); ui.renaming = nil }
                        .onChange(of: editing) { _, on in if !on && ui.renaming == t.id { store.rename(t.id, draft); ui.renaming = nil } }
                        #if os(macOS)
                        .onExitCommand { ui.renaming = nil }
                        #endif
                } else {
                    Text(t.title)
                        .font(.body)
                        .strikethrough(t.done, color: Theme.faint)
                        .foregroundStyle(t.done ? Theme.muted : Theme.ink)
                        .lineLimit(plain ? 2 : 4)
                }
                if let d = details(labels) { d.font(.subheadline).lineLimit(2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !t.done || !plain {
                Menu { TaskMenu(t: t) } label: {
                    Image(systemName: "ellipsis").font(.callout.weight(.semibold)).foregroundStyle(Theme.muted)
                        #if os(macOS)
                        .frame(width: 20, height: 16)
                        #else
                        .frame(width: 44, height: 34)   // a full fingertip target…
                        .padding(.vertical, -5)          // …that doesn't make the row taller
                        #endif
                        .contentShape(Rectangle())
                }
                .bareMenu()
                .accessibilityLabel("Actions")
                #if os(macOS)
                .opacity(hover || selected ? 1 : 0)
                #endif
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        // VoiceOver reads a row as one item: title, then its details; ticking it and the menu's moves are actions.
        // (While renaming, the text field stays reachable.)
        .accessibilityElement(children: ui.renaming == t.id ? .contain : .ignore)
        .accessibilityLabel(t.title)
        .accessibilityValue(spokenDetails(labels))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction {
            #if os(iOS)
            ui.detail = t.id
            #else
            ui.selected = []; ui.sel = t.id
            #endif
        }
        .accessibilityAction(named: t.done ? "Mark Not Done" : "Mark Done") { store.toggleDone(t.id) }
        .accessibilityActions { if !plain { TaskMenu(t: t) } }
        #if os(macOS)
        .padding(.vertical, 4)
        .padding(.trailing, 6)
        #else
        .padding(.vertical, 7)
        #endif
        .padding(.leading, indent ? 30 : 8)
        .background(selected ? Theme.accentSoft : (hover ? Theme.line.opacity(0.35) : Color.clear), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture {
            guard !plain else { return }
            #if os(iOS)
            ui.detail = t.id
            #else
            guard !t.done else { return }
            click()
            #endif
        }
        // On iPhone, press and hold lifts the task to drag it; holding and letting go without moving shows this menu.
        .contextMenu { TaskMenu(t: t) }
        #if os(iOS)
        .modifier(TwoStageSwipe(t: t, enabled: !plain))
        #endif

        if plain || t.done || indent {
            core
        } else if droppable {
            // The gap opens above this row: a drop here lands before it.
            VStack(spacing: 0) {
                DropSlot(target: store.place(of: t), open: dropTargeted)
                drag(core)
            }
            .contentShape(Rectangle())
            .dropDestination(for: DropItem.self) { items, _ in
                dropTargeted = false
                return Drops.perform(items, to: store.place(of: t), before: t.id)
            } isTargeted: { on in
                dropTargeted = on
                if on { ui.dropRow = t.id } else if ui.dropRow == t.id { ui.dropRow = nil }
            }
        } else {
            drag(core)
        }
    }

    private func drag<V: View>(_ v: V) -> some View {
        v.draggable(Drops.payload(t)) {
            let sel = UIState.shared.allSelected
            DragCard(title: t.title, count: sel.count > 1 && sel.contains(t.id) ? sel.count : 1)
        }
        .accessibilityAction(named: "Move Up") { store.nudge(t.id, by: -1) }
        .accessibilityAction(named: "Move Down") { store.nudge(t.id, by: 1) }
    }

    #if os(macOS)
    /// Click selects (a second click renames), Command-click adds or removes, Shift-click selects a run.
    private func click() {
        let mods = NSEvent.modifierFlags
        if mods.contains(.command) {
            ui.renaming = nil
            if ui.allSelected.contains(t.id) {
                ui.selected.remove(t.id)
                if ui.sel == t.id { ui.sel = ui.selected.first; if let s = ui.sel { ui.selected.remove(s) } }
            } else {
                if let s = ui.sel { ui.selected.insert(s) }
                ui.sel = t.id
            }
        } else if mods.contains(.shift), let anchor = ui.sel, let a = ui.order.firstIndex(of: anchor), let b = ui.order.firstIndex(of: t.id) {
            ui.renaming = nil
            ui.selected = Set(ui.order[min(a, b)...max(a, b)]).subtracting([anchor])
        } else if ui.sel == t.id && ui.selected.isEmpty {
            ui.renaming = t.id
        } else {
            ui.renaming = nil
            ui.selected = []
            ui.sel = t.id
        }
    }
    #endif

    private func spokenDetails(_ labels: [LabelDef]) -> String {
        var parts: [String] = t.done ? ["Done"] : []
        parts += labels.map(\.name)
        if !t.done {
            if let tm = t.timeText { parts.append(tm) }
            if showDay, let d = t.due { parts.append(Days.rel(d, today: store.today)) }
            if let r = t.repeatRule { parts.append("Repeats " + r.label) }
            if t.meta.slips > 0 { parts.append("Moved \(t.meta.slips) time\(t.meta.slips == 1 ? "" : "s")") }
            if t.meta.stretch { parts.append("If there's time") }
        }
        return parts.joined(separator: ", ")
    }

    /// The second line: label names in their colors, then time, day, repeat and how often it was pushed back.
    private func details(_ labels: [LabelDef]) -> Text? {
        var parts: [Text] = labels.map { Text($0.name).foregroundStyle(Palette.color($0.color)) }
        if !t.done {
            if let tm = t.timeText { parts.append(Text(tm).foregroundStyle(Theme.muted)) }
            if showDay, let d = t.due { parts.append(Text(Days.rel(d, today: store.today)).foregroundStyle(Theme.muted)) }
            if let r = t.repeatRule { parts.append(Text("\(Image(systemName: "repeat")) \(r.label)").foregroundStyle(Theme.muted)) }
            if t.meta.slips > 0 { parts.append(Text("Moved \(t.meta.slips)x").foregroundStyle(Theme.warnInk)) }
        }
        guard let first = parts.first else { return nil }
        return parts.dropFirst().reduce(first) { $0 + Text(" · ").foregroundStyle(Theme.faint) + $1 }
    }
}

/// The actions for one task. Used by the row's "…" button and its right-click menu.
struct TaskMenu: View {
    let t: TaskItem
    var body: some View {
        let store = Store.shared
        let ui = UIState.shared
        let day = store.effectiveDay(t)
        if !t.done {
            if t.meta.parent == nil {
                if day != store.today || t.meta.stretch { Button("Today") { store.move(t.id, to: .date(store.today, stretch: false)) } }
                Button("Tomorrow") { store.move(t.id, to: .date(Days.add(store.today, 1), stretch: false)) }
                Button("Next Monday") { store.move(t.id, to: .date(Days.nextMonday(after: store.today), stretch: false)) }
                Button("Pick date…") { ui.datePick = t.id }
                Menu("No date") {
                    ForEach(store.settings.lists) { l in Button(l.name) { store.move(t.id, to: .list(l.id)) } }
                }
                if day == store.today {
                    Button(t.meta.stretch ? "Commit to It Today" : "Make It a Stretch") { store.toggleStretch(t.id) }
                }
                if t.repeatRule != nil { Button("Skip to next time") { store.skip(t.id) } }
                Divider()
            }
            Menu("Labels") {
                ForEach(store.allLabels) { l in
                    Button { store.toggleLabel(t.id, l.id) } label: {
                        if t.meta.labels.contains(l.id) { Label(l.name, systemImage: "checkmark") } else { Text(l.name) }
                    }
                }
            }
            if t.meta.parent == nil {
                Menu("Repeat") {
                    ForEach(["daily", "weekly", "monthly"], id: \.self) { u in
                        Button { store.setRepeat(t.id, u) } label: {
                            if t.repeatRule?.unit == u { Label(u.capitalized, systemImage: "checkmark") } else { Text(u.capitalized) }
                        }
                    }
                    if t.repeatRule != nil { Divider(); Button("Don't repeat") { store.setRepeat(t.id, nil) } }
                }
                Button("Add subtask") { ui.subFor = t.id }
            }
            #if os(iOS)
            Button("Details…") { ui.detail = t.id }
            #else
            Button("Rename") { ui.sel = t.id; ui.renaming = t.id }
            #endif
            Divider()
        } else {
            Button("Mark not done") { store.toggleDone(t.id) }
        }
        Button("Delete", role: .destructive) { store.delete(t.id) }
    }
}

struct QuickAddBar: View {
    /// Added to what's typed, e.g. " /owe" on a list's page or " #insurance" on a label's page.
    var suffix = ""
    var autoFocus = false
    var showHint = true
    var onAdded: (() -> Void)? = nil
    @ObservedObject private var store = Store.shared
    @ObservedObject private var ui = UIState.shared
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                TextField("Add a task", text: $text)
                    .textFieldStyle(.plain)
                    .font(.body)
                    .focused($focused)
                    .onSubmit(submit)
                Button("Add", action: submit)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.leading, 10).padding(.trailing, 5).padding(.vertical, 5)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(focused ? Theme.accent : Theme.line, lineWidth: focused ? 2 : 1))
            if showHint {
                Text(hint).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(1).padding(.leading, 4)
            }
        }
        .onChange(of: ui.focusAdd) { _, _ in focused = true }
        .onAppear { if autoFocus { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true } } }
    }

    private func full(_ v: String) -> String {
        if suffix.isEmpty || (suffix.hasPrefix(" /") && v.contains("/")) { return v }
        return v + suffix
    }

    private var hint: String {
        let v = text.trimmingCharacters(in: .whitespaces)
        if v.isEmpty { return "Try: Apply: MoeGo fri · Call Alex /owe · Read IRA guide ~ · #\(store.settings.labels.last?.id ?? "label") · every sun" }
        return "→ " + QuickParser.describe(QuickParser.parse(full(v), settings: store.settings, today: store.today), settings: store.settings, today: store.today)
    }

    private func submit() {
        let v = text.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty, store.addText(full(v)) != nil else { return }
        text = ""
        onAdded?()
    }
}

struct SubtaskField: View {
    let parent: String
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        TextField("Subtask… (Return to add, Esc to finish)", text: $text)
            .textFieldStyle(.plain)
            .font(.body)
            .focused($focused)
            .padding(.leading, 52).padding(.vertical, 4)
            .onAppear { focused = true }
            .onSubmit {
                let v = text.trimmingCharacters(in: .whitespaces)
                if v.isEmpty { UIState.shared.subFor = nil; return }
                Store.shared.add(Parsed(title: v), parent: parent)
                text = ""
                focused = true
            }
            .onChange(of: focused) { _, on in if !on && UIState.shared.subFor == parent { UIState.shared.subFor = nil } }
            #if os(macOS)
            .onExitCommand { UIState.shared.subFor = nil }
            #endif
    }
}

struct ToastView: View {
    let toast: Toast
    var body: some View {
        HStack(spacing: 10) {
            Text(toast.text).font(.callout).lineLimit(2)
            if let undo = toast.undo {
                Button("Undo") { undo(); Store.shared.toast = nil }
                    .buttonStyle(.plain).font(.callout.weight(.bold)).foregroundStyle(Theme.accent)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Theme.line, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 12).padding(.bottom, 12)
    }
}
