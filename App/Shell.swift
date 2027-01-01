import SwiftUI

/// Commands on the selected task. The keys, the Mac's Task menu and the row menus all go through here.
@MainActor
enum Act {
    static var store: Store { .shared }
    static var ui: UIState { .shared }

    /// The selected task, if it's open and not being renamed.
    static var target: TaskItem? {
        guard ui.renaming == nil, let id = ui.sel, let t = store.item(id), !t.done else { return nil }
        return t
    }
    static var topTarget: TaskItem? { target.flatMap { $0.meta.parent == nil ? $0 : nil } }

    /// The task that takes this one's place when it moves away.
    private static func neighbor(_ id: String) -> String? {
        let ids = ui.order
        guard let i = ids.firstIndex(of: id) else { return nil }
        return i + 1 < ids.count ? ids[i + 1] : (i > 0 ? ids[i - 1] : nil)
    }
    private static func away(_ id: String, _ work: () -> Void) {
        let n = neighbor(id)
        work()
        ui.sel = n
    }

    static func done() { guard let t = target else { return }; away(t.id) { store.toggleDone(t.id) } }
    static func delete() { guard let t = target else { return }; away(t.id) { store.delete(t.id) } }
    static func rename() { guard let t = target else { return }; ui.renaming = t.id }
    static func details() { guard let id = ui.sel, store.item(id) != nil else { return }; ui.detail = id }
    static func pickDate() { guard let t = topTarget else { return }; ui.datePick = t.id }
    static func today() {
        guard let t = topTarget else { return }
        let stays = store.effectiveDay(t) == store.today
        let work = { store.move(t.id, to: .date(store.today, stretch: false)) }
        if stays { work() } else { away(t.id, work) }
    }
    static func tomorrow() { guard let t = topTarget else { return }; away(t.id) { store.move(t.id, to: .date(Days.add(store.today, 1), stretch: false)) } }
    static func nextMonday() { guard let t = topTarget else { return }; away(t.id) { store.move(t.id, to: .date(Days.nextMonday(after: store.today), stretch: false)) } }
    /// To the task's own undated list if it has one, else the first list.
    static func noDate() {
        guard let t = topTarget else { return }
        let l = t.meta.list.flatMap { id in store.settings.lists.first { $0.id == id }?.id } ?? store.settings.lists.first?.id ?? "someday"
        let work = { store.move(t.id, to: .list(l)) }
        if t.due != nil || store.effectiveDay(t) != nil { away(t.id, work) } else { work() }
    }
    static func stretch() { guard let t = topTarget else { return }; store.toggleStretch(t.id) }
    static func nudge(_ d: Int) { guard let t = target else { return }; store.nudge(t.id, by: d) }

    /// Mac: the add box at the top of the week. iPhone: the New Task sheet.
    static func newTask() {
        #if os(macOS)
        ui.search = ""
        ui.route = .week
        DispatchQueue.main.async { ui.focusAdd += 1 }
        #else
        ui.showNewTask = true
        #endif
    }

    static func key(_ p: KeyPress) -> KeyPress.Result {
        guard ui.renaming == nil, ui.subFor == nil, p.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        let ids = ui.order
        let idx = ui.sel.flatMap { ids.firstIndex(of: $0) }
        if p.key == .downArrow { ui.sel = ids.isEmpty ? nil : ids[min((idx ?? -1) + 1, ids.count - 1)]; return .handled }
        if p.key == .upArrow { ui.sel = ids.isEmpty ? nil : ids[max((idx ?? ids.count) - 1, 0)]; return .handled }
        if p.key == .escape { ui.sel = nil; ui.selected = []; return .handled }
        guard target != nil else { return .ignored }
        switch p.key {
        case .space: done(); return .handled
        case .return: rename(); return .handled
        case .delete, .deleteForward: delete(); return .handled
        default: break
        }
        let top = topTarget != nil
        switch p.characters.lowercased() {
        case "x": done()
        case "t" where top: today()
        case "m" where top: tomorrow()
        case "n" where top: nextMonday()
        case "u" where top: noDate()
        case "s" where top: stretch()
        default: return .ignored
        }
        return .handled
    }
}

/// Makes a page of rows walkable with the keyboard (arrows, Space, Return, Delete, T M N U S X).
struct TaskKeys: ViewModifier {
    let ids: [String]
    @ObservedObject private var ui = UIState.shared
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focusEffectDisabled()
            .focused($focused)
            .onKeyPress(phases: .down) { Act.key($0) }
            .onAppear { ui.order = ids }
            .onChange(of: ids) { _, v in ui.order = v }
            .onChange(of: focused) { _, f in ui.listFocused = f }
            .onChange(of: ui.sel) { _, s in if s != nil && ui.renaming == nil { focused = true } }
            .onChange(of: ui.renaming) { _, r in if r == nil && ui.sel != nil { focused = true } }
    }
}

extension View {
    func taskKeys(_ ids: [String]) -> some View { modifier(TaskKeys(ids: ids)) }

    /// What every shell needs: loading, the Undo toast, the date picker sheet.
    func appChrome() -> some View { modifier(AppChrome()) }
}

struct AppChrome: ViewModifier {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var ui = UIState.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let t = store.toast {
                    ToastView(toast: t)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        .id(t.id)
                }
            }
            .animation(.easeOut(duration: 0.18), value: store.toast?.id)
            .sheet(isPresented: Binding(get: { ui.datePick != nil }, set: { if !$0 { ui.datePick = nil } })) {
                if let id = ui.datePick { DateSheet(id: id) }
            }
            .sheet(item: Binding(get: { ui.detail.map(DetailID.init) }, set: { ui.detail = $0?.id })) { TaskDetail(id: $0.id) }
            .sheet(isPresented: $ui.showLabels) { LabelsView() }
            .newLabelPrompt(isPresented: Binding(get: { ui.newLabelFor != nil }, set: { if !$0 { ui.newLabelFor = nil } })) { id in
                if let task = ui.newLabelFor, !task.isEmpty, store.item(task)?.meta.labels.contains(id) == false { store.toggleLabel(task, id) }
            }
            .task { await store.start() }
    }
}

struct DetailID: Identifiable { let id: String }

struct DeniedView: View {
    var body: some View {
        ContentUnavailableView {
            Label("Tasks Needs Access to Reminders", systemImage: "checklist")
        } description: {
            Text("Your tasks live in the \"Tasks\" list in Reminders. Turn on access for Tasks under Privacy & Security → Reminders, then come back.")
        } actions: {
            #if os(macOS)
            Button("Open Privacy Settings") {
                if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") { NSWorkspace.shared.open(u) }
            }
            #else
            Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
            #endif
            Button("Try Again") { Task { await Store.shared.reload() } }
        }
    }
}
