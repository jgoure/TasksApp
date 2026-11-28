import SwiftUI

@MainActor
final class UIState: ObservableObject {
    static let shared = UIState()
    @Published var sel: String? = nil
    @Published var renaming: String? = nil
    @Published var datePick: String? = nil
    @Published var subFor: String? = nil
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

    private var selected: Bool { !plain && ui.sel == t.id }

    var body: some View {
        let labels = t.meta.labels.map { store.settings.label($0) }
        let core = HStack(alignment: .center, spacing: 7) {
            Capsule().fill(labels.first.map { Palette.color($0.color) } ?? Color.clear).frame(width: 3).padding(.vertical, 1)
            Button { store.toggleDone(t.id) } label: {
                Image(systemName: t.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: fs(15)))
                    .foregroundStyle(t.done ? Theme.accent.opacity(0.7) : Theme.faint)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(t.done ? "Mark not done" : "Mark done")
            if ui.renaming == t.id && !plain {
                TextField("", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: fs(13)))
                    .focused($editing)
                    .onAppear { draft = t.title; editing = true }
                    .onSubmit { store.rename(t.id, draft); ui.renaming = nil }
                    .onChange(of: editing) { _, on in if !on && ui.renaming == t.id { store.rename(t.id, draft); ui.renaming = nil } }
                    #if os(macOS)
                    .onExitCommand { ui.renaming = nil }
                    #endif
            } else {
                Text(t.title)
                    .font(.system(size: fs(13)))
                    .strikethrough(t.done, color: Theme.faint)
                    .foregroundStyle(t.done ? Theme.faint : Theme.ink)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            chips(labels)
            if !t.done || !plain {
                Menu { TaskMenu(t: t) } label: {
                    Image(systemName: "ellipsis").font(.system(size: fs(12), weight: .semibold)).foregroundStyle(Theme.muted)
                        #if os(macOS)
                        .frame(width: 18, height: 16)
                        #else
                        .frame(width: 46, height: 34)   // a full fingertip target…
                        .padding(.vertical, -5)          // …that doesn't make the row taller
                        #endif
                        .contentShape(Rectangle())
                }
                .bareMenu()
                #if os(macOS)
                .opacity(hover || selected ? 1 : 0)
                #endif
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        #if os(macOS)
        .padding(.vertical, 4)
        .padding(.trailing, 6)
        #else
        .padding(.vertical, 5.5)   // a touch more room between rows than on the Mac
        #endif
        .padding(.leading, indent ? 26 : 6)
        .background(selected ? Theme.accentSoft : (hover ? Theme.line.opacity(0.35) : Color.clear), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture {
            guard !plain, !t.done else { return }
            if ui.sel == t.id { ui.renaming = t.id } else { ui.renaming = nil; ui.sel = t.id }
        }
        #if os(macOS)
        // On iPhone a long press is for dragging; the … button opens the menu there.
        .contextMenu { TaskMenu(t: t) }
        #endif

        if plain || t.done || indent {
            core
        } else if droppable {
            // The gap opens above this row: a drop here lands before it.
            VStack(spacing: 0) {
                DropSlot(open: dropTargeted)
                core.draggable(t.id)
            }
            .contentShape(Rectangle())
            .dropDestination(for: String.self) { ids, _ in
                dropTargeted = false
                guard let id = ids.first, id != t.id else { return false }
                withAnimation(DropSlot.motion) { store.move(id, to: store.place(of: t), before: t.id) }
                return true
            } isTargeted: { dropTargeted = $0 }
        } else {
            core.draggable(t.id)
        }
    }

    @ViewBuilder private func chips(_ labels: [LabelDef]) -> some View {
        if labels.count > 1 {
            HStack(spacing: 2) { ForEach(labels.dropFirst()) { l in Circle().fill(Palette.color(l.color)).frame(width: 6, height: 6) } }
        }
        if let tm = t.timeText, !t.done { Text(tm).font(.system(size: fs(11), design: .monospaced)).foregroundStyle(Theme.muted) }
        if showDay, let d = t.due { Text(Days.rel(d, today: store.today)).font(.system(size: fs(11))).foregroundStyle(Theme.muted) }
        if t.repeatRule != nil && !t.done {
            Image(systemName: "repeat").font(.system(size: fs(10), weight: .semibold)).foregroundStyle(Theme.faint).help("Repeats " + (t.repeatRule?.label ?? ""))
        }
        if t.meta.slips > 0 && !t.done {
            Text("↻\(t.meta.slips)")
                .font(.system(size: fs(10), weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.warnInk)
                .padding(.horizontal, 4).padding(.vertical, 1)
                .background(Theme.warnSoft, in: Capsule())
                .help("Pushed \(t.meta.slips) time\(t.meta.slips > 1 ? "s" : "")")
        }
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
                    Button(t.meta.stretch ? "Commit to it today" : "Make it a stretch") { store.toggleStretch(t.id) }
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
            Button("Rename") { ui.sel = t.id; ui.renaming = t.id }
            Divider()
        } else {
            Button("Mark not done") { store.toggleDone(t.id) }
        }
        Button("Delete", role: .destructive) { store.delete(t.id) }
    }
}

struct QuickAddBar: View {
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
                TextField("Add a task…", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: fs(13)))
                    .focused($focused)
                    .onSubmit(submit)
                Button(action: submit) {
                    Text("Add").font(.system(size: fs(12), weight: .semibold)).foregroundStyle(Theme.accentInk)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Theme.accent.opacity(text.trimmingCharacters(in: .whitespaces).isEmpty ? 0.45 : 1), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 10).padding(.trailing, 5).padding(.vertical, 5)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(focused ? Theme.accent : Theme.line, lineWidth: 1))
            if showHint {
                Text(hint).font(.system(size: fs(11))).foregroundStyle(Theme.muted).lineLimit(1).padding(.leading, 4)
            }
        }
        .onChange(of: ui.focusAdd) { _, _ in focused = true }
        .onAppear { if autoFocus { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true } } }
    }

    private var hint: String {
        let v = text.trimmingCharacters(in: .whitespaces)
        if v.isEmpty { return "Try: Apply: MoeGo fri · Call Alex /owe · Read IRA guide ~ · #\(store.settings.labels.last?.id ?? "label") · every sun" }
        return "→ " + QuickParser.describe(QuickParser.parse(v, settings: store.settings, today: store.today), settings: store.settings, today: store.today)
    }

    private func submit() {
        let v = text.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty, store.addText(v) != nil else { return }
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
            .font(.system(size: fs(13)))
            .focused($focused)
            .padding(.leading, 52).padding(.vertical, fs(4))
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
            Text(toast.text).font(.system(size: fs(12))).lineLimit(2)
            if let undo = toast.undo {
                Button("Undo") { undo(); Store.shared.toast = nil }
                    .buttonStyle(.plain).font(.system(size: fs(12), weight: .bold)).foregroundStyle(Theme.accent)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 12).padding(.bottom, 12)
    }
}

/// An empty, row-sized gap that opens where a dragged task will land; the rows around it slide apart.
struct DropSlot: View {
    let open: Bool
    static let motion = Animation.spring(response: 0.28, dampingFraction: 0.82)
    #if os(macOS)
    private var height: CGFloat { fs(26) }
    #else
    private var height: CGFloat { fs(33) }
    #endif

    var body: some View {
        RoundedRectangle(cornerRadius: 7)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            .foregroundStyle(Theme.accent.opacity(0.55))
            .background(Theme.accentSoft.opacity(0.6), in: RoundedRectangle(cornerRadius: 7))
            .padding(.vertical, 2)
            .frame(height: open ? height : 0)
            .opacity(open ? 1 : 0)
            .clipped()
            .animation(DropSlot.motion, value: open)
            .allowsHitTesting(false)
    }
}
