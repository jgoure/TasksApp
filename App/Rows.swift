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
    /// The label editor sheet.
    @Published var showLabels = false
    /// The New Label prompt: the task to put the new label on ("" for none), or nil when closed.
    @Published var newLabelFor: String? = nil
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

/// Editing a task's title in place. It owns its focus, so it works inside PhoneRow's UIKit container too.
/// Return (or ✓ on iPhone, or clicking away) saves; Esc on the Mac cancels.
struct RenameField: View {
    let t: TaskItem
    @ObservedObject private var ui = UIState.shared
    @State private var draft = ""
    @State private var cancelled = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            // Wraps like the title does; Return saves instead of adding a line.
            TextField("Title", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.body)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit(finish)
                .onChange(of: draft) { _, v in
                    if v.contains("\n") { draft = v.replacingOccurrences(of: "\n", with: ""); finish() }
                }
                #if os(macOS)
                .onExitCommand { cancelled = true; ui.renaming = nil }
                #endif
            #if os(iOS)
            Button(action: finish) {
                Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Save title")
            #endif
        }
        // The edit look: a raised field with an accent outline, lined up with the title it replaces.
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.accent, lineWidth: 2))
        .padding(.leading, -6)
        #if os(iOS)
        .padding(.trailing, 8)   // the row has no right margin on iPhone; keep the outline off the screen edge
        #endif
        .onAppear {
            draft = t.title
            DispatchQueue.main.async { focused = true }
        }
        .onChange(of: focused) { _, on in if !on { finish() } }
        // Another row's edit (or anything else) took over: keep what was typed.
        .onDisappear { if !cancelled { Store.shared.rename(t.id, draft) } }
    }

    private func finish() {
        guard !cancelled else { return }
        Store.shared.rename(t.id, draft)
        if ui.renaming == t.id { ui.renaming = nil }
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

    private var selected: Bool { !plain && (ui.sel == t.id || ui.selected.contains(t.id)) }
    private var renaming: Bool { !plain && ui.renaming == t.id }
    private var isPhone: Bool {
        #if os(iOS)
        true
        #else
        false
        #endif
    }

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
                if renaming {
                    RenameField(t: t)
                } else {
                    Text(t.title)
                        .font(.body)
                        .strikethrough(t.done, color: Theme.faint)
                        .foregroundStyle(t.done ? Theme.muted : Theme.ink)
                        .lineLimit(plain ? 2 : 4)
                        #if os(iOS)
                        // Tap the words to edit them in place; tap elsewhere on the row for details.
                        .onTapGesture { if !plain && !t.done { ui.renaming = t.id } }
                        #endif
                }
                if let d = details(labels) { d.font(.subheadline).lineLimit(2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if (!t.done || !plain) && !(renaming && isPhone) {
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
        .accessibilityElement(children: renaming ? .contain : .ignore)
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
        .background(selected || renaming ? Theme.accentSoft : (hover ? Theme.line.opacity(0.35) : Color.clear), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture {
            guard !plain, !renaming else { return }
            #if os(iOS)
            ui.detail = t.id
            #else
            guard !t.done else { return }
            click()
            #endif
        }
        .accessibilityAction(named: "Move Up") { store.nudge(t.id, by: -1) }
        .accessibilityAction(named: "Move Down") { store.nudge(t.id, by: 1) }
        #if os(iOS)
        .modifier(TwoStageSwipe(t: t, enabled: !plain && !renaming))
        #endif

        #if os(iOS)
        // Press and hold lifts the task to drag it; hold and let go without moving for the menu (UIKit, see PhoneRow).
        let row = PhoneRow(taskID: t.id, draggable: !(plain || t.done || indent || renaming)) { core }
        #else
        let row = core.contextMenu { TaskMenu(t: t) }
        #endif

        if plain || t.done || indent {
            row
        } else if droppable {
            // The gap opens above this row: a drop here lands before it.
            VStack(spacing: 0) {
                DropSlot(target: store.place(of: t), open: dropTargeted)
                drag(row)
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
            drag(row)
        }
    }

    /// Mac: SwiftUI drag with the count card. iPhone: PhoneRow already carries UIKit's drag.
    @ViewBuilder private func drag<V: View>(_ v: V) -> some View {
        #if os(macOS)
        v.draggable(Drops.payload(t)) {
            let sel = UIState.shared.allSelected
            DragCard(title: t.title, count: sel.count > 1 && sel.contains(t.id) ? sel.count : 1)
        }
        #else
        v
        #endif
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
            // Neutral and a step dimmer than the time and day, so it never reads as a label color.
            if t.meta.slips > 0 { parts.append(Text("Moved \(t.meta.slips)x").foregroundStyle(Theme.faint)) }
        }
        guard let first = parts.first else { return nil }
        return parts.dropFirst().reduce(first) { $0 + Text(" · ").foregroundStyle(Theme.faint) + $1 }
    }
}

/// One item in a task's menu. The SwiftUI menus (the ⋯ button, right-click, VoiceOver actions) and the
/// iPhone's UIKit long-press menu are all built from the same list, so they never drift apart.
struct MenuNode: Identifiable {
    enum Kind {
        case action(title: String, checked: Bool, destructive: Bool, run: () -> Void)
        case submenu(title: String, children: [MenuNode])
        case divider
    }
    let id: Int
    let kind: Kind
}

@MainActor
enum TaskMenuModel {
    static func nodes(_ t: TaskItem) -> [MenuNode] {
        let store = Store.shared
        let ui = UIState.shared
        var out: [MenuNode.Kind] = []
        func act(_ title: String, checked: Bool = false, destructive: Bool = false, _ run: @escaping () -> Void) -> MenuNode.Kind {
            .action(title: title, checked: checked, destructive: destructive, run: run)
        }
        let day = store.effectiveDay(t)
        if !t.done {
            if t.meta.parent == nil {
                if day != store.today || t.meta.stretch { out.append(act("Today") { store.move(t.id, to: .date(store.today, stretch: false)) }) }
                out.append(act("Tomorrow") { store.move(t.id, to: .date(Days.add(store.today, 1), stretch: false)) })
                out.append(act("Next Monday") { store.move(t.id, to: .date(Days.nextMonday(after: store.today), stretch: false)) })
                out.append(act("Pick Date…") { ui.datePick = t.id })
                out.append(.submenu(title: "No Date", children: number(store.settings.lists.map { l in act(l.name) { store.move(t.id, to: .list(l.id)) } })))
                if day == store.today {
                    out.append(act(t.meta.stretch ? "Commit to It Today" : "Make It a Stretch") { store.toggleStretch(t.id) })
                }
                if t.repeatRule != nil { out.append(act("Skip to Next Time") { store.skip(t.id) }) }
                out.append(.divider)
            }
            var labelItems: [MenuNode.Kind] = store.allLabels.map { l in
                act(l.name, checked: t.meta.labels.contains(l.id)) { store.toggleLabel(t.id, l.id) }
            }
            if !labelItems.isEmpty { labelItems.append(.divider) }
            labelItems.append(act("New Label…") { ui.newLabelFor = t.id })
            labelItems.append(act("Edit Labels…") { ui.showLabels = true })
            out.append(.submenu(title: "Labels", children: number(labelItems)))
            if t.meta.parent == nil {
                var rep: [MenuNode.Kind] = ["daily", "weekly", "monthly"].map { u in
                    act(u.capitalized, checked: t.repeatRule?.unit == u) { store.setRepeat(t.id, u) }
                }
                if t.repeatRule != nil { rep += [.divider, act("Don't Repeat") { store.setRepeat(t.id, nil) }] }
                out.append(.submenu(title: "Repeat", children: number(rep)))
                out.append(act("Add Subtask") { ui.subFor = t.id })
            }
            out.append(act("Details…") { ui.detail = t.id })
            out.append(act("Rename") { ui.sel = t.id; ui.renaming = t.id })
            out.append(.divider)
        } else {
            out.append(act("Mark Not Done") { store.toggleDone(t.id) })
        }
        out.append(act("Delete", destructive: true) { store.delete(t.id) })
        return number(out)
    }

    private static func number(_ kinds: [MenuNode.Kind]) -> [MenuNode] {
        kinds.enumerated().map { MenuNode(id: $0.offset, kind: $0.element) }
    }
}

/// The actions for one task, drawn with SwiftUI. Used by the row's "…" button, right-click and VoiceOver.
struct TaskMenu: View {
    let t: TaskItem
    var body: some View { MenuNodesView(nodes: TaskMenuModel.nodes(t)) }
}

struct MenuNodesView: View {
    let nodes: [MenuNode]
    var body: some View {
        ForEach(nodes) { n in
            switch n.kind {
            case .action(let title, let checked, let destructive, let run):
                Button(role: destructive ? .destructive : nil, action: run) {
                    if checked { Label(title, systemImage: "checkmark") } else { Text(title) }
                }
            case .submenu(let title, let children):
                Menu(title) { MenuNodesView(nodes: children) }
            case .divider:
                Divider()
            }
        }
    }
}

struct QuickAddBar: View {
    /// Added to what's typed, e.g. " /owe" on a list's page or " #insurance" on a label's page.
    var suffix = ""
    var autoFocus = false
    /// The ⓘ cheat sheet and, while typing, the preview of what the shorthand will do.
    var showHint = true
    var onAdded: (() -> Void)? = nil
    @ObservedObject private var store = Store.shared
    @ObservedObject private var ui = UIState.shared
    @State private var text = ""
    @State private var showHelp = false
    @FocusState private var focused: Bool

    var body: some View {
        let v = text.trimmingCharacters(in: .whitespaces)
        HStack(spacing: 6) {
            TextField("Add a task", text: $text)
                .textFieldStyle(.plain)
                .font(.body)
                .focused($focused)
                .onSubmit(submit)
                .layoutPriority(1)
            if showHint {
                if v.isEmpty {
                    Button { showHelp.toggle() } label: {
                        Image(systemName: "info.circle").foregroundStyle(Theme.faint)
                    }
                    .buttonStyle(.plain)
                    .help(ShorthandHelp.tooltip(store.settings))
                    .accessibilityLabel("Shorthand help")
                    .popover(isPresented: $showHelp, arrowEdge: .bottom) { ShorthandHelp() }
                } else {
                    // What the shorthand will do, in place of the old line under the box.
                    Text("→ " + QuickParser.describe(QuickParser.parse(full(v), settings: store.settings, today: store.today), settings: store.settings, today: store.today))
                        .font(.subheadline).foregroundStyle(Theme.muted)
                        .lineLimit(1).truncationMode(.tail)
                }
            }
            Button("Add", action: submit)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .fixedSize()   // the field has layout priority; without this the button is squeezed to an empty pill
                .disabled(v.isEmpty)
        }
        .padding(.leading, 10).padding(.trailing, 5).padding(.vertical, 5)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(focused ? Theme.accent : Theme.line, lineWidth: focused ? 2 : 1))
        .onChange(of: ui.focusAdd) { _, _ in focused = true }
        .onAppear { if autoFocus { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true } } }
    }

    private func full(_ v: String) -> String {
        if suffix.isEmpty || (suffix.hasPrefix(" /") && v.contains("/")) { return v }
        return v + suffix
    }

    private func submit() {
        let v = text.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty, store.addText(full(v)) != nil else { return }
        text = ""
        onAdded?()
    }
}

/// The add box's shorthand, with the user's own list and label names.
struct ShorthandHelp: View {
    @ObservedObject private var store = Store.shared

    static func rows(_ s: AppSettings) -> [(String, String)] {
        let list = s.lists.first?.id ?? "owe"
        let label = s.labels.first?.id ?? "label"
        return [
            ("fri, tomorrow, 11/20, next week", "a day (today if none)"),
            ("every sun, every day, weekly", "repeats"),
            ("/" + list, "no date, on the " + (s.lists.first?.name ?? "Owe") + " list"),
            ("#" + label, "label " + (s.labels.first?.name ?? "")),
            ("~", "today, only if there's time"),
        ]
    }

    static func tooltip(_ s: AppSettings) -> String {
        "Shorthand at the end of a task:\n" + rows(s).map { "\($0.0)  →  \($0.1)" }.joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Shorthand at the end of a task").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                ForEach(ShorthandHelp.rows(store.settings), id: \.0) { r in
                    GridRow {
                        Text(r.0).font(.callout.monospaced())
                        Text(r.1).font(.callout).foregroundStyle(Theme.muted)
                    }
                }
            }
            Text("Example: Call Alex fri #\(store.settings.labels.first?.id ?? "label")").font(.callout).foregroundStyle(Theme.muted)
            if store.settings.lists.count > 1 {
                Text("Lists: " + store.settings.lists.map { "/" + $0.id }.joined(separator: "  ")).font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .padding(14)
        .frame(minWidth: 300)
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
