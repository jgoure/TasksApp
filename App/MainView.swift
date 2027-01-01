import SwiftUI

struct SectionBox<Content: View>: View {
    let title: String
    var sub: String? = nil
    var drop: Where? = nil
    var accent = false
    /// An empty day: one short line instead of a full section, still a drop target.
    var compact = false
    @ViewBuilder var content: Content
    @State private var targeted = false
    @ObservedObject private var ui = UIState.shared
    /// Only when the drag isn't over one of this section's rows.
    private var lit: Bool { targeted && ui.dropRow == nil }

    var body: some View {
        let box = VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(compact ? .subheadline : .headline)
                    .foregroundStyle(accent ? Theme.accent : (compact ? Theme.faint : Theme.ink))
                if let sub { Text(sub).font(compact ? .caption : .subheadline).foregroundStyle(compact ? Theme.faint : Theme.muted) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9).padding(.top, compact ? 1 : 4).padding(.bottom, compact ? 1 : 2)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            content
            // Dropped on the section itself (not a row): it goes to the end.
            if let drop { DropSlot(target: drop, open: lit) }
        }
        .padding(.vertical, compact ? 0 : 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(lit ? Theme.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 9))
        .contentShape(Rectangle())
        if let drop {
            box.dropDestination(for: DropItem.self) { items, _ in
                targeted = false
                return Drops.perform(items, to: drop)
            } isTargeted: { targeted = $0 }
        } else {
            box
        }
    }
}

/// "Jan 11 – 17", or "Jan 25 – Feb 1" across a month.
func weekRange(_ monday: Day) -> String {
    let end = Days.add(monday, 6)
    let sameMonth = Days.fmt(monday, "M") == Days.fmt(end, "M")
    return Days.fmt(monday, "MMM d") + " – " + Days.fmt(end, sameMonth ? "d" : "MMM d")
}

/// The one-page week: left over, today and its stretch part, the next six days, later weeks and the undated lists.
struct WeekView: View {
    /// The iPhone shows the undated lists in their own tab.
    var showLists = true
    /// The Mac keeps the add box at the top; the iPhone uses the New Task sheet.
    var showAddBar = true
    @ObservedObject private var store = Store.shared
    @ObservedObject private var ui = UIState.shared
    @State private var stretchTargeted = false

    var body: some View {
        let board = store.board
        VStack(spacing: 0) {
            if showAddBar { QuickAddBar().padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 6) }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    history(board)
                    if !board.leftover.isEmpty { review(board) }
                    todaySection(board)
                    ForEach(board.days, id: \.day) { d in
                        SectionBox(title: Days.fmt(d.day, "EEEE"), sub: Days.fmt(d.day, "MMM d"), drop: .date(d.day, stretch: false), compact: d.items.isEmpty) {
                            rows(d.items, board)
                        }
                    }
                    if !board.later.isEmpty {
                        groupHeader("Later")
                        ForEach(board.later, id: \.week) { w in
                            SectionBox(title: weekRange(w.week)) { rows(w.items, board, showDay: true, droppable: false) }
                        }
                    }
                    if showLists {
                        groupHeader("No Date")
                        ForEach(board.lists, id: \.list.id) { l in
                            SectionBox(title: l.list.name, drop: .list(l.list.id), compact: l.items.isEmpty) { rows(l.items, board) }
                        }
                    }
                }
                .padding(.horizontal, 6).padding(.bottom, 60)
            }
            .autoScrollWhileDragging()
            .taskKeys(board.flatIDs)
        }
    }

    // MARK: Sections

    private func groupHeader(_ s: String) -> some View {
        Text(s).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted)
            .padding(.leading, 9).padding(.top, 10)
            .accessibilityAddTraits(.isHeader)
    }

    private func rows(_ items: [TaskItem], _ board: Board, showDay: Bool = false, droppable: Bool = true) -> some View {
        RowGroup(items: items, board: board, showDay: showDay, droppable: droppable)
    }

    @ViewBuilder private func todaySection(_ board: Board) -> some View {
        SectionBox(title: "Today", sub: Days.fmt(board.today, "EEEE, MMM d"), drop: .date(board.today, stretch: false), accent: true) {
            rows(board.main, board)
            if board.main.isEmpty && board.stretch.isEmpty {
                Text("Nothing planned.").font(.callout).foregroundStyle(Theme.muted).padding(.leading, 9).padding(.vertical, 3)
            }
        }
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Text("If there's time").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted)
                    .accessibilityAddTraits(.isHeader)
                Rectangle().fill(Theme.line).frame(height: 1)
            }
            .padding(.horizontal, 9).padding(.vertical, 2)
            rows(board.stretch, board)
            DropSlot(target: .date(board.today, stretch: true), open: stretchTargeted && ui.dropRow == nil)
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(stretchTargeted && ui.dropRow == nil ? Theme.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 9))
        .contentShape(Rectangle())
        .dropDestination(for: DropItem.self) { items, _ in
            stretchTargeted = false
            return Drops.perform(items, to: .date(board.today, stretch: true))
        } isTargeted: { stretchTargeted = $0 }
    }

    /// Morning review: one click per leftover task.
    @ViewBuilder private func review(_ board: Board) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Label("Left Over", systemImage: "clock.arrow.circlepath").font(.headline).foregroundStyle(Theme.warnInk)
                Text("\(board.leftover.count) to review").font(.subheadline).foregroundStyle(Theme.muted)
                Spacer()
                if board.leftover.count > 1 {
                    Button("Move All to Today") { store.move(board.leftover.map(\.id), to: .date(board.today, stretch: false)) }
                        .buttonStyle(.borderless).font(.subheadline.weight(.semibold)).tint(Theme.warnInk)
                }
            }
            .padding(.horizontal, 9)
            ForEach(board.leftover) { t in
                VStack(alignment: .leading, spacing: 4) {
                    TaskRow(t: t, showDay: true, droppable: false)
                    ForEach(board.children[t.id] ?? []) { k in TaskRow(t: k, indent: true) }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { reviewButtons(t, board) }
                        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) { reviewButtons(t, board) } }
                    }
                    .buttonStyle(.bordered).controlSize(.small)
                    .padding(.leading, 34)
                }
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warnSoft, in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private func reviewButtons(_ t: TaskItem, _ board: Board) -> some View {
        Button("Did It") { store.toggleDone(t.id, on: t.due) }
        Button("Today") { store.move(t.id, to: .date(board.today, stretch: false)) }
        Button("Tomorrow") { store.move(t.id, to: .date(Days.add(board.today, 1), stretch: false)) }
        if t.repeatRule != nil { Button("Skip") { store.skip(t.id) } }
        Button("Pick Date…") { ui.datePick = t.id }
        Menu("No Date") {
            ForEach(store.settings.lists) { l in Button(l.name) { store.move(t.id, to: .list(l.id)) } }
        }
        .fixedSize()
    }

    @ViewBuilder private func history(_ board: Board) -> some View {
        let dd = board.doneDays
        ForEach(dd.suffix(1), id: \.day) { d in
            SectionBox(title: Days.rel(d.day, today: board.today), sub: "\(d.items.count) done", compact: true) {
                ForEach(d.items) { t in TaskRow(t: t) }
            }
        }
        // Earlier days and search both live on the History screen.
        Button(dd.count > 1 ? "Earlier Days" : "All Done") { ui.route = .done }
            .buttonStyle(.borderless).font(.subheadline)
            .padding(.leading, 9)
    }
}

struct DateSheet: View {
    let id: String
    @State private var date = Date()
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 10) {
            Text(Store.shared.item(id)?.title ?? "").font(.body.weight(.semibold)).lineLimit(2)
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
    /// In the Mac's Settings window: no title row or Done button.
    var embedded = false
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !embedded {
                HStack {
                    Text("Labels").font(.title3.weight(.bold))
                    Spacer()
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                }
            }
            ForEach(store.settings.labels) { l in LabelRow(label: l).id(l.id + l.color) }
            HStack(spacing: 6) {
                TextField("New label", text: $newName).textFieldStyle(.roundedBorder).onSubmit(add)
                Button("Add", action: add).disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Text("Type #name at the end of a task to label it. The first label colors the task's edge.")
                .font(.subheadline).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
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
                TextField("Name", text: $name).textFieldStyle(.plain).font(.body).onSubmit(commit)
                Text("#" + label.id).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.faint)
                Button(confirming ? "Really remove?" : "Remove") {
                    if confirming { Store.shared.removeLabel(label.id) } else { confirming = true }
                }
                .buttonStyle(.plain).font(.subheadline.weight((confirming ? .bold : .regular)))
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
