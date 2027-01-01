#if os(macOS)
import SwiftUI

/// The Mac window: a sidebar (This Week, Done, lists, labels) beside the page, and a standard toolbar.
/// With the sidebar hidden it is the slim week note that can stay pinned on top.
struct MacShell: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var ui = UIState.shared
    @AppStorage("pinned") private var pinned = false
    /// Open on first launch; remembered after that.
    @AppStorage("sidebarShown") private var sidebarShown = true
    /// The sidebar's last width, so the window can give it back or take it away.
    @State private var sidebarWidth: CGFloat = 190

    var body: some View {
        NavigationSplitView(columnVisibility: Binding(
            get: { sidebarShown ? .all : .detailOnly },
            set: { v in
                let shown = v != .detailOnly
                guard shown != sidebarShown else { return }
                sidebarShown = shown
                // The page keeps its width: closing the sidebar shrinks the window, opening it grows the window.
                MacWindow.resize(by: shown ? sidebarWidth : -sidebarWidth)
            })
        ) {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 160, ideal: 190, max: 260)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { w in if w > 50 { sidebarWidth = w } }
        } detail: {
            detail
                .frame(minWidth: 270)
                .background(Theme.bg)
                .navigationTitle(title)
                .navigationSubtitle(Days.fmt(store.today, "EEEE, MMM d"))
        }
        .searchable(text: $ui.search, placement: .toolbar, prompt: "Search")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { pinned.toggle(); MacWindow.apply(pinned: pinned) } label: {
                    Label(pinned ? "Unpin Window" : "Pin Window", systemImage: pinned ? "pin.fill" : "pin")
                }
                .help(pinned ? "Stop keeping this window on top" : "Keep this window on top of other windows")
                Button { Act.newTask() } label: { Label("New Task", systemImage: "plus") }
                    .help("New task (⌘N)")
            }
        }
        .appChrome()
    }

    @ViewBuilder private var detail: some View {
        if store.access == .denied {
            DeniedView()
        } else if !ui.search.trimmingCharacters(in: .whitespaces).isEmpty {
            SearchPage(query: ui.search)
        } else {
            switch ui.route ?? .week {
            case .week: WeekView()
            case .done: HistoryView(embedded: true)
            case .list(let id): ListPage(id: id)
            case .label(let id): LabelPage(id: id)
            }
        }
    }

    private var title: String {
        if !ui.search.isEmpty { return "Search" }
        switch ui.route ?? .week {
        case .week: return "This Week"
        case .done: return "Done"
        case .list(let id): return store.describe(.list(id))
        case .label(let id): return store.settings.label(id).name
        }
    }
}

struct Sidebar: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var ui = UIState.shared

    var body: some View {
        let board = store.board
        List(selection: $ui.route) {
            Section {
                DropRow(route: .week, perform: { Drops.perform($0, to: .date(store.today, stretch: false)) }) {
                    Label("This Week", systemImage: "calendar")
                }
                .badge(board.leftover.count + board.main.count)
                .tag(Route.week)
                Label("Done", systemImage: "checkmark.circle").tag(Route.done)
            }
            Section("Lists") {
                ForEach(board.lists, id: \.list.id) { l in
                    DropRow(route: .list(l.list.id), perform: { Drops.perform($0, to: .list(l.list.id)) }) {
                        Label(l.list.name, systemImage: "tray")
                    }
                    .badge(l.items.count)
                    .tag(Route.list(l.list.id))
                }
            }
            Section {
                ForEach(store.allLabels) { l in
                    DropRow(route: .label(l.id), perform: { Drops.label($0, l.id) }) {
                        Label {
                            Text(l.name)
                        } icon: {
                            Image(systemName: "circle.fill").foregroundStyle(Palette.color(l.color)).imageScale(.small)
                        }
                    }
                    .tag(Route.label(l.id))
                    .contextMenu {
                        Menu("Color") {
                            ForEach(Palette.names, id: \.self) { c in
                                Button { store.setLabelColor(l.id, c) } label: {
                                    if c == l.color { Label(c.capitalized, systemImage: "checkmark") } else { Text(c.capitalized) }
                                }
                            }
                        }
                        Button("Edit Labels…") { ui.showLabels = true }
                    }
                }
                Button { ui.showLabels = true } label: {
                    Label("Edit Labels…", systemImage: "pencil").foregroundStyle(Theme.muted)
                }
                .buttonStyle(.plain)
            } header: {
                HStack {
                    Text("Labels")
                    Spacer()
                    Button { ui.newLabelFor = "" } label: { Image(systemName: "plus") }
                        .buttonStyle(.plain)
                        .help("New label")
                        .accessibilityLabel("New label")
                }
            }
        }
        .listStyle(.sidebar)
        .onChange(of: ui.route) { _, _ in ui.search = ""; ui.sel = nil }
    }
}

/// A sidebar row that takes dropped tasks: highlighted while a drag is over it, and opened after a moment's hover.
struct DropRow<Content: View>: View {
    let route: Route
    let perform: ([DropItem]) -> Bool
    @ViewBuilder var content: Content
    @State private var targeted = false
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(targeted ? Theme.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 5))
            .dropDestination(for: DropItem.self) { items, _ in targeted = false; return perform(items) } isTargeted: { targeted = $0 }
            .springLoaded(targeted) { UIState.shared.route = route }
    }
}

/// The Task menu: every command on the selected task, with its key.
/// Single keys only work while the list has focus, so they never swallow typing in a text field.
struct TaskMenuCommands: View {
    @ObservedObject private var ui = UIState.shared
    @ObservedObject private var store = Store.shared

    var body: some View {
        let t = ui.sel.flatMap { store.item($0) }
        let open = t.map { !$0.done } ?? false
        let top = open && t?.meta.parent == nil
        let keys = ui.listFocused && ui.renaming == nil && ui.subFor == nil
        Group {
            item("Mark as Done", "x", open) { Act.done() }
            Divider()
            item("Today", "t", top) { Act.today() }
            item("Tomorrow", "m", top) { Act.tomorrow() }
            item("Next Monday", "n", top) { Act.nextMonday() }
            item("No Date", "u", top) { Act.noDate() }
            item("Pick Date…", nil, top) { Act.pickDate() }
            item(t?.meta.stretch == true ? "Commit to It Today" : "Make It a Stretch", "s", top && t.map { store.effectiveDay($0) == store.today } == true) { Act.stretch() }
            Divider()
            Button("Move Up") { Act.nudge(-1) }
                .keyboardShortcut(keys ? KeyboardShortcut(.upArrow, modifiers: .option) : nil)
                .disabled(!open)
            Button("Move Down") { Act.nudge(1) }
                .keyboardShortcut(keys ? KeyboardShortcut(.downArrow, modifiers: .option) : nil)
                .disabled(!open)
            Divider()
            Button("Details…") { Act.details() }
                .keyboardShortcut(keys ? KeyboardShortcut("i", modifiers: .command) : nil)
                .disabled(t == nil)
            Button("Rename") { Act.rename() }
                .keyboardShortcut(keys ? KeyboardShortcut(.return, modifiers: []) : nil)
                .disabled(!open)
            Button("Delete") { Act.delete() }
                .keyboardShortcut(keys ? KeyboardShortcut(.delete, modifiers: []) : nil)
                .disabled(t == nil)
        }
    }

    private func item(_ title: String, _ key: Character?, _ enabled: Bool, _ action: @escaping () -> Void) -> some View {
        let keys = ui.listFocused && ui.renaming == nil && ui.subFor == nil
        return Button(title, action: action)
            .keyboardShortcut(keys && key != nil ? KeyboardShortcut(KeyEquivalent(key!), modifiers: []) : nil)
            .disabled(!enabled)
    }
}
#endif
