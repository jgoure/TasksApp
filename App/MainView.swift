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

/// Add, rename, recolor and delete labels. A sheet from the sidebar, the task menus and the iPhone's Lists tab,
/// and a pane in the Mac's Settings.
struct LabelsView: View {
    /// In the Mac's Settings window: no title bar or Done button.
    var embedded = false
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @FocusState private var addFocused: Bool

    var body: some View {
        let form = Form {
            Section {
                ForEach(store.allLabels) { l in LabelRow(label: l).id(l.id) }
                if store.allLabels.isEmpty {
                    Text("No labels yet.").foregroundStyle(Theme.muted)
                }
            } header: {
                Text("Labels")
            } footer: {
                Text("Type #name at the end of a task to label it, or pick labels from a task's menu.")
            }
            Section("New Label") {
                HStack {
                    TextField("Name", text: $newName, prompt: Text("Name"))
                        .labelsHidden()
                        .focused($addFocused)
                        .onSubmit(add)
                    Button("Add", action: add).disabled(AppSettings.slug(newName).isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        if embedded {
            form
        } else {
            NavigationStack {
                form
                    .navigationTitle("Labels")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
            #if os(macOS)
            .frame(minWidth: 420, idealWidth: 460, minHeight: 380, idealHeight: 460)
            #endif
        }
    }

    private func add() {
        guard store.createLabel(newName) != nil else { return }
        newName = ""
        addFocused = true
    }
}

/// One label: color menu, name field (saves on Return, on leaving the field, or when the editor closes), delete.
struct LabelRow: View {
    let label: LabelDef
    @ObservedObject private var store = Store.shared
    @State private var name = ""
    @State private var confirming = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(Palette.names, id: \.self) { c in
                    Button { store.setLabelColor(label.id, c) } label: {
                        Label { Text(c.capitalized) } icon: { Image(systemName: c == label.color ? "checkmark.circle.fill" : "circle.fill") }
                    }
                    .tint(Palette.color(c))
                }
            } label: {
                Circle().fill(Palette.color(label.color)).frame(width: 16, height: 16)
                    .overlay(Circle().stroke(Theme.line, lineWidth: 0.5))
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Color: \(label.color)")
            TextField("Name", text: $name)
                .labelsHidden()
                #if os(macOS)
                .textFieldStyle(.roundedBorder)
                #endif
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, on in if !on { commit() } }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            Text("#" + label.id).font(.subheadline.monospaced()).foregroundStyle(Theme.muted).lineLimit(1)
            Button(role: .destructive) { confirming = true } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Delete label")
            .accessibilityLabel("Delete \(label.name)")
            .confirmationDialog("Delete the label \"\(label.name)\"?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { store.removeLabel(label.id) }
            } message: {
                Text("It comes off every task that has it. This can't be undone.")
            }
        }
        .onAppear { name = label.name }
        .onDisappear(perform: commit)
    }

    private func commit() { store.renameLabel(label.id, name) }
}

extension View {
    /// The New Label prompt. `onCreate` gets the new label's id (to put it on a task).
    func newLabelPrompt(isPresented: Binding<Bool>, onCreate: @escaping (String) -> Void) -> some View {
        modifier(NewLabelPrompt(isPresented: isPresented, onCreate: onCreate))
    }
}

struct NewLabelPrompt: ViewModifier {
    @Binding var isPresented: Bool
    let onCreate: (String) -> Void
    @State private var name = ""
    func body(content: Content) -> some View {
        content.alert("New Label", isPresented: $isPresented) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) { name = "" }
            Button("Add") {
                if let id = Store.shared.createLabel(name) { onCreate(id) }
                name = ""
            }
        } message: {
            Text("Then type #name at the end of any task to use it.")
        }
    }
}
