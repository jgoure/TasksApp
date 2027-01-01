import SwiftUI

/// One undated list (Owe, Blockers, Someday…).
struct ListPage: View {
    let id: String
    var showAddBar = true
    @ObservedObject private var store = Store.shared

    var body: some View {
        let board = store.board
        let items = board.lists.first { $0.list.id == id }?.items ?? []
        VStack(spacing: 0) {
            if showAddBar { QuickAddBar(suffix: " /" + id).padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 6) }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    SectionBox(title: store.describe(.list(id)), sub: items.isEmpty ? nil : "\(items.count)", drop: .list(id)) {
                        RowGroup(items: items, board: board)
                        if items.isEmpty {
                            Text("Nothing here.").font(.callout).foregroundStyle(Theme.muted).padding(.leading, 9).padding(.vertical, 3)
                        }
                    }
                }
                .padding(.horizontal, 6).padding(.bottom, 60)
            }
            .autoScrollWhileDragging()
            .taskKeys(board.ids(items))
        }
    }
}

/// Every open task with one label, soonest first.
struct LabelPage: View {
    let id: String
    var showAddBar = true
    @ObservedObject private var store = Store.shared

    var body: some View {
        let board = store.board
        let label = store.settings.label(id)
        let items = LabelPage.items(id, board: board, store: store)
        VStack(spacing: 0) {
            if showAddBar { QuickAddBar(suffix: " #" + id).padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 6) }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    SectionBox(title: label.name, sub: items.isEmpty ? nil : "\(items.count)") {
                        RowGroup(items: items, board: board, showDay: true, droppable: false)
                        if items.isEmpty {
                            Text("No open tasks have this label.").font(.callout).foregroundStyle(Theme.muted).padding(.leading, 9).padding(.vertical, 3)
                        }
                    }
                }
                .padding(.horizontal, 6).padding(.bottom, 60)
            }
            .taskKeys(board.ids(items))
            // Dropping tasks here gives them this label.
            .dropDestination(for: DropItem.self) { items, _ in Drops.label(items, id) }
        }
    }

    static func items(_ id: String, board: Board, store: Store) -> [TaskItem] {
        let kidIDs = Set(board.children.values.flatMap { $0.map(\.id) })
        return Board.ordered(store.open.filter { $0.meta.labels.contains(id) && !kidIDs.contains($0.id) })
            .sorted { (store.effectiveDay($0) ?? "9999") < (store.effectiveDay($1) ?? "9999") }
    }
}

/// Open tasks and finished ones whose title or notes match.
struct SearchPage: View {
    let query: String
    @ObservedObject private var store = Store.shared

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let match: (TaskItem) -> Bool = { $0.title.lowercased().contains(q) || $0.notes.lowercased().contains(q) }
        let open = Board.ordered(store.open.filter(match))
        let done = store.done.filter(match).sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }.prefix(100)
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if open.isEmpty && done.isEmpty {
                    ContentUnavailableView.search(text: query).padding(.top, 40)
                }
                if !open.isEmpty {
                    SectionBox(title: "Open", sub: "\(open.count)") {
                        ForEach(open) { TaskRow(t: $0, indent: false, showDay: true, droppable: false) }
                    }
                }
                if !done.isEmpty {
                    SectionBox(title: "Done", sub: "\(done.count)") {
                        ForEach(Array(done)) { TaskRow(t: $0) }
                    }
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 8)
        }
        .taskKeys(open.map(\.id))
    }
}
