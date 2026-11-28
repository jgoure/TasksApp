import SwiftUI

struct SectionBox<Content: View>: View {
    let title: String
    var sub: String? = nil
    var drop: Where? = nil
    var accent = false
    var dim = false
    @ViewBuilder var content: Content
    @State private var targeted = false

    var body: some View {
        let box = VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title).font(.system(size: fs(13), weight: .bold, design: .rounded)).foregroundStyle(accent ? Theme.accent : (dim ? Theme.faint : Theme.ink))
                if let sub { Text(sub).font(.system(size: fs(11))).foregroundStyle(Theme.faint) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9).padding(.top, 3).padding(.bottom, 1)
            content
            // Dropped on the section itself (not a row): it goes to the end.
            if drop != nil { DropSlot(open: targeted) }
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(targeted ? Theme.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 9))
        .contentShape(Rectangle())
        if let drop {
            box.dropDestination(for: String.self) { ids, _ in
                guard let id = ids.first else { return false }
                targeted = false
                withAnimation(DropSlot.motion) { Store.shared.move(id, to: drop) }
                return true
            } isTargeted: { targeted = $0 }
        } else {
            box
        }
    }
}

struct MainView: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var ui = UIState.shared
    @State private var showLabels = false
    @State private var showEarlier = false
    @State private var searching = false
    @State private var query = ""
    @State private var stretchTargeted = false
    @FocusState private var listFocused: Bool
    #if os(macOS)
    @AppStorage("pinned") private var pinned = false
    #endif

    var body: some View {
        let board = store.board
        VStack(spacing: 0) {
            header
            if store.access == .denied {
                denied
            } else {
                QuickAddBar().padding(.horizontal, 12).padding(.bottom, 6)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        history(board)
                        if !board.leftover.isEmpty { review(board) }
                        todaySection(board)
                        ForEach(board.days, id: \.day) { d in
                            SectionBox(title: Days.fmt(d.day, "EEE"), sub: Days.fmt(d.day, "M/d"), drop: .date(d.day, stretch: false), dim: d.items.isEmpty) {
                                rows(d.items, board)
                            }
                        }
                        if !board.later.isEmpty {
                            Text("LATER").font(.system(size: fs(10), weight: .bold)).kerning(1).foregroundStyle(Theme.faint).padding(.leading, 9).padding(.top, 6)
                            ForEach(board.later, id: \.week) { w in
                                SectionBox(title: "Week of " + Days.fmt(w.week, "MMM d")) { rows(w.items, board, showDay: true, droppable: false) }
                            }
                        }
                        Text("NO DATE").font(.system(size: fs(10), weight: .bold)).kerning(1).foregroundStyle(Theme.faint).padding(.leading, 9).padding(.top, 6)
                        ForEach(board.lists, id: \.list.id) { l in
                            SectionBox(title: l.list.name, drop: .list(l.list.id), dim: l.items.isEmpty) { rows(l.items, board) }
                        }
                    }
                    .padding(.horizontal, 6).padding(.bottom, 60)
                }
                .focusable()
                .focusEffectDisabled()
                .focused($listFocused)
                .onKeyPress(phases: .down) { key($0, board) }
            }
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.ink)
        .overlay(alignment: .bottom) {
            if let t = store.toast { ToastView(toast: t).transition(.move(edge: .bottom).combined(with: .opacity)).id(t.id) }
        }
        .animation(.easeOut(duration: 0.18), value: store.toast?.id)
        .onChange(of: ui.sel) { _, s in if s != nil && ui.renaming == nil { listFocused = true } }
        .onChange(of: ui.renaming) { _, r in if r == nil && ui.sel != nil { listFocused = true } }
        .sheet(isPresented: $showLabels) { LabelsView() }
        .sheet(isPresented: Binding(get: { ui.datePick != nil }, set: { if !$0 { ui.datePick = nil } })) {
            if let id = ui.datePick { DateSheet(id: id) }
        }
        .task { await store.start() }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Tasks").font(.system(size: fs(19), weight: .heavy, design: .rounded))
            Text(Days.fmt(store.today, "EEE, MMM d")).font(.system(size: fs(12))).foregroundStyle(Theme.muted)
            Spacer()
            #if os(macOS)
            Button { pinned.toggle(); MacWindow.apply(pinned: pinned) } label: {
                Image(systemName: pinned ? "pin.fill" : "pin").font(.system(size: fs(11))).foregroundStyle(pinned ? Theme.accent : Theme.muted)
            }
            .buttonStyle(.plain).help(pinned ? "Stop keeping this window on top" : "Keep this window on top")
            #endif
            Button("Labels") { showLabels = true }
                .buttonStyle(.plain).font(.system(size: fs(12), weight: .medium)).foregroundStyle(Theme.muted)
        }
        #if os(macOS)
        .padding(.leading, 78).padding(.trailing, 12).padding(.top, 7).padding(.bottom, 9)
        #else
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 8)
        #endif
    }

    private var denied: some View {
        VStack(spacing: 10) {
            Spacer()
            Text("Tasks needs access to Reminders").font(.system(size: fs(15), weight: .bold, design: .rounded))
            Text("Your tasks live in the \"Tasks\" list in Reminders. Turn on access for Tasks under Privacy & Security → Reminders, then come back.")
                .font(.system(size: fs(12))).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            #if os(macOS)
            Button("Open Privacy Settings") {
                if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") { NSWorkspace.shared.open(u) }
            }
            #else
            Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
            #endif
            Button("Try again") { Task { await store.reload() } }.buttonStyle(.plain).font(.system(size: fs(12))).foregroundStyle(Theme.accent)
            Spacer()
        }
        .padding(24)
    }

    // MARK: Sections

    @ViewBuilder private func rows(_ items: [TaskItem], _ board: Board, showDay: Bool = false, droppable: Bool = true) -> some View {
        ForEach(items) { t in
            TaskRow(t: t, showDay: showDay, droppable: droppable)
            ForEach(board.children[t.id] ?? []) { k in TaskRow(t: k, indent: true) }
            if ui.subFor == t.id { SubtaskField(parent: t.id) }
        }
    }

    @ViewBuilder private func todaySection(_ board: Board) -> some View {
        SectionBox(title: "Today", sub: Days.fmt(board.today, "EEE M/d"), drop: .date(board.today, stretch: false), accent: true) {
            rows(board.main, board)
            if board.main.isEmpty && board.stretch.isEmpty {
                Text("Nothing yet. Add something above.").font(.system(size: fs(12))).foregroundStyle(Theme.faint).padding(.leading, 9).padding(.vertical, 3)
            }
        }
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Text("stretch").font(.system(size: fs(10), weight: .semibold)).kerning(0.6).foregroundStyle(Theme.faint)
                Rectangle().fill(Theme.line).frame(height: 1).overlay(Rectangle().stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 3])).foregroundStyle(Theme.faint.opacity(0.6)).frame(height: 1))
                Text("if there's time").font(.system(size: fs(10))).foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 9).padding(.vertical, 2)
            rows(board.stretch, board)
            DropSlot(open: stretchTargeted)
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(stretchTargeted ? Theme.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 9))
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first else { return false }
            stretchTargeted = false
            withAnimation(DropSlot.motion) { store.move(id, to: .date(board.today, stretch: true)) }
            return true
        } isTargeted: { stretchTargeted = $0 }
    }

    /// Morning review: one click per leftover task.
    @ViewBuilder private func review(_ board: Board) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Left over").font(.system(size: fs(13), weight: .bold, design: .rounded)).foregroundStyle(Theme.warnInk)
                Text("\(board.leftover.count) to review").font(.system(size: fs(11))).foregroundStyle(Theme.warnInk.opacity(0.8))
                Spacer()
                if board.leftover.count > 1 {
                    Button("All to today") { board.leftover.forEach { store.move($0.id, to: .date(board.today, stretch: false), quiet: true) } }
                        .buttonStyle(.plain).font(.system(size: fs(11), weight: .semibold)).foregroundStyle(Theme.warnInk)
                }
            }
            .padding(.horizontal, 9)
            ForEach(board.leftover) { t in
                VStack(alignment: .leading, spacing: 2) {
                    TaskRow(t: t, showDay: true, droppable: false)
                    ForEach(board.children[t.id] ?? []) { k in TaskRow(t: k, indent: true) }
                    HStack(spacing: 5) {
                        pill("Did it") { store.toggleDone(t.id, on: t.due) }
                        pill("Today") { store.move(t.id, to: .date(board.today, stretch: false)) }
                        pill("Tomorrow") { store.move(t.id, to: .date(Days.add(board.today, 1), stretch: false)) }
                        if t.repeatRule != nil { pill("Skip") { store.skip(t.id) } }
                        pill("Pick date") { ui.datePick = t.id }
                        Menu {
                            ForEach(store.settings.lists) { l in Button(l.name) { store.move(t.id, to: .list(l.id)) } }
                        } label: { pillLabel("No date") }
                        .bareMenu()
                    }
                    .padding(.leading, 31)
                }
            }
        }
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warnSoft, in: RoundedRectangle(cornerRadius: 10))
    }

    private func pillLabel(_ s: String) -> some View {
        Text(s).font(.system(size: fs(11), weight: .medium)).foregroundStyle(Theme.ink)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
    }
    private func pill(_ s: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { pillLabel(s) }.buttonStyle(.plain)
    }

    @ViewBuilder private func history(_ board: Board) -> some View {
        let dd = board.doneDays
        if searching {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: fs(11))).foregroundStyle(Theme.faint)
                    TextField("Search everything you've finished", text: $query).textFieldStyle(.plain).font(.system(size: fs(12)))
                    Button("Close") { searching = false; query = "" }.buttonStyle(.plain).font(.system(size: fs(11))).foregroundStyle(Theme.accent)
                }
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 8))
                let q = query.trimmingCharacters(in: .whitespaces).lowercased()
                if !q.isEmpty {
                    let hits = store.done.filter { $0.title.lowercased().contains(q) }.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
                    if hits.isEmpty { Text("Nothing finished matches.").font(.system(size: fs(12))).foregroundStyle(Theme.faint).padding(.leading, 9) }
                    ForEach(hits.prefix(100)) { t in
                        HStack(spacing: 0) {
                            TaskRow(t: t)
                            Text(t.doneDay.map { Days.fmt($0, "MMM d") } ?? "").font(.system(size: fs(11))).foregroundStyle(Theme.faint).padding(.trailing, 8)
                        }
                    }
                }
            }
            .padding(.horizontal, 3)
        } else {
            let visible = showEarlier ? dd : Array(dd.suffix(1))
            ForEach(visible, id: \.day) { d in
                SectionBox(title: Days.rel(d.day, today: board.today), sub: "\(d.items.count) done", dim: true) {
                    ForEach(d.items) { t in TaskRow(t: t) }
                }
            }
            HStack(spacing: 6) {
                if dd.count > 1 {
                    Button(showEarlier ? "Hide earlier days" : "Show \(dd.count - 1) earlier day\(dd.count - 1 == 1 ? "" : "s")") { showEarlier.toggle() }
                    Text("·").foregroundStyle(Theme.faint)
                }
                Button("Search history") { searching = true }
            }
            .buttonStyle(.plain).font(.system(size: fs(11))).foregroundStyle(Theme.muted)
            .padding(.leading, 9)
        }
    }

    // MARK: Keyboard

    private func key(_ p: KeyPress, _ board: Board) -> KeyPress.Result {
        guard ui.renaming == nil, ui.subFor == nil, p.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        let ids = board.flatIDs
        let idx = ui.sel.flatMap { ids.firstIndex(of: $0) }
        if p.key == .downArrow { ui.sel = ids.isEmpty ? nil : ids[min((idx ?? -1) + 1, ids.count - 1)]; return .handled }
        if p.key == .upArrow { ui.sel = ids.isEmpty ? nil : ids[max((idx ?? ids.count) - 1, 0)]; return .handled }
        if p.key == .escape { ui.sel = nil; return .handled }
        guard let id = ui.sel, let i = idx, let t = store.item(id), !t.done else { return .ignored }
        // After the task moves away, select the one that takes its place.
        let neighbor = i + 1 < ids.count ? ids[i + 1] : (i > 0 ? ids[i - 1] : nil)
        let top = t.meta.parent == nil
        switch p.key {
        case .space: store.toggleDone(id); ui.sel = neighbor; return .handled
        case .return: ui.renaming = id; return .handled
        case .delete, .deleteForward: store.delete(id); ui.sel = neighbor; return .handled
        default: break
        }
        switch p.characters.lowercased() {
        case "x": store.toggleDone(id); ui.sel = neighbor
        case "t" where top: store.move(id, to: .date(board.today, stretch: false)); if store.effectiveDay(t) != board.today { ui.sel = neighbor }
        case "m" where top: store.move(id, to: .date(Days.add(board.today, 1), stretch: false)); ui.sel = neighbor
        case "n" where top: store.move(id, to: .date(Days.nextMonday(after: board.today), stretch: false)); ui.sel = neighbor
        case "u" where top:
            let l = t.meta.list.flatMap { id in store.settings.lists.first { $0.id == id }?.id } ?? store.settings.lists.first?.id ?? "someday"
            store.move(id, to: .list(l)); if t.due != nil { ui.sel = neighbor }
        case "s" where top: store.toggleStretch(id)
        default: return .ignored
        }
        return .handled
    }
}

struct DateSheet: View {
    let id: String
    @State private var date = Date()
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 10) {
            Text(Store.shared.item(id)?.title ?? "").font(.system(size: fs(13), weight: .semibold)).lineLimit(2)
            DatePicker("", selection: $date, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden()
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Move") {
                    Store.shared.move(id, to: .date(Days.day(date), stretch: false))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(minWidth: 280)
        .onAppear { if let d = Store.shared.item(id)?.due, d >= Days.today { date = Days.date(d) } }
    }
}

struct LabelsView: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Labels").font(.system(size: fs(16), weight: .bold, design: .rounded))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            ForEach(store.settings.labels) { l in LabelRow(label: l).id(l.id + l.color) }
            HStack(spacing: 6) {
                TextField("New label", text: $newName).textFieldStyle(.roundedBorder).onSubmit(add)
                Button("Add", action: add).disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Text("Type #name at the end of a task to label it. The first label colors the task's edge.")
                .font(.system(size: fs(11))).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(minWidth: 320, idealWidth: 360)
    }
    private func add() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        let id = AppSettings.slug(name)
        guard !id.isEmpty, !store.settings.labels.contains(where: { $0.id == id }) else { return }
        var s = store.settings
        let used = Set(s.labels.map(\.color))
        s.labels.append(LabelDef(id: id, name: name, color: Palette.names.first { !used.contains($0) } ?? "blue"))
        store.saveSettings(s)
        newName = ""
    }
}

struct LabelRow: View {
    let label: LabelDef
    @State private var name = ""
    @State private var picking = false
    @State private var confirming = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button { picking.toggle() } label: { Circle().fill(Palette.color(label.color)).frame(width: 14, height: 14) }
                    .buttonStyle(.plain).help("Change color")
                TextField("Name", text: $name).textFieldStyle(.plain).font(.system(size: fs(13))).onSubmit(commit)
                Text("#" + label.id).font(.system(size: fs(11), design: .monospaced)).foregroundStyle(Theme.faint)
                Button(confirming ? "Really remove?" : "Remove") {
                    if confirming { Store.shared.removeLabel(label.id) } else { confirming = true }
                }
                .buttonStyle(.plain).font(.system(size: fs(11), weight: confirming ? .bold : .regular))
                .foregroundStyle(confirming ? Palette.color("red") : Theme.muted)
            }
            if picking {
                HStack(spacing: 8) {
                    ForEach(Palette.names, id: \.self) { c in
                        Button { set(color: c) } label: {
                            Circle().fill(Palette.color(c)).frame(width: 16, height: 16)
                                .overlay(Circle().stroke(Theme.ink, lineWidth: c == label.color ? 2 : 0).padding(-2))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 22)
            }
        }
        .onAppear { name = label.name }
    }
    private func commit() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n != label.name else { return }
        var s = Store.shared.settings
        if let i = s.labels.firstIndex(where: { $0.id == label.id }) { s.labels[i].name = n; Store.shared.saveSettings(s) }
    }
    private func set(color: String) {
        var s = Store.shared.settings
        if let i = s.labels.firstIndex(where: { $0.id == label.id }) { s.labels[i].color = color; Store.shared.saveSettings(s) }
        picking = false
    }
}
