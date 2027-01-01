import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// Tasks dragged inside the app. Declared in App-Info.plist.
    static let tasksTask = UTType(exportedAs: "com.jgoure.tasks.task")
}

/// One or more tasks being dragged. Inside the app it carries their ids; dropped in another app it's their titles.
struct TaskDrag: Codable, Transferable {
    var ids: [String]
    var title: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .tasksTask)
        ProxyRepresentation(exporting: \.title)
    }
}

/// What a drop target accepts: our tasks, or (on the Mac) text from another app, which becomes new tasks.
enum DropItem: Transferable {
    case tasks(TaskDrag)
    case text(String)

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(importing: { (d: TaskDrag) in DropItem.tasks(d) })
        ProxyRepresentation(importing: { (s: String) in DropItem.text(s) })
    }
}

@MainActor
enum Drops {
    static var store: Store { .shared }
    static var ui: UIState { .shared }

    /// The payload for dragging `t`: on the Mac, every selected task when `t` is one of several selected.
    static func payload(_ t: TaskItem) -> TaskDrag {
        var ids = [t.id]
        #if os(macOS)
        let sel = ui.allSelected
        if sel.count > 1 && sel.contains(t.id) { ids = ui.order.filter { sel.contains($0) } }
        #endif
        let items = ids.compactMap { store.item($0) }.filter { !$0.done && $0.meta.parent == nil }
        let final = items.isEmpty ? [t.id] : items.map(\.id)
        ui.dragging = final
        return TaskDrag(ids: final, title: (items.isEmpty ? [t] : items).map(\.title).joined(separator: "\n"))
    }

    /// Carries out a drop. Every drop, several tasks included, is one change with one Undo.
    @discardableResult
    static func perform(_ items: [DropItem], to w: Where, before: String? = nil) -> Bool {
        defer { ui.dragging = nil; ui.dropRow = nil }
        for item in items {
            switch item {
            case .tasks(let d):
                let ids = d.ids.filter { $0 != before }
                guard !ids.isEmpty else { return false }
                withAnimation(Motion.reduced ? nil : DropSlot.motion) { store.move(ids, to: w, before: before) }
                #if os(macOS)
                ui.selected = Set(ids)
                ui.sel = ids.first
                #endif
                return true
            case .text(let s):
                #if os(macOS)
                return store.addLines(s, at: w) > 0
                #else
                return false
                #endif
            }
        }
        return false
    }

    /// Labels dropped tasks (the Mac sidebar's labels, a label's page).
    @discardableResult
    static func label(_ items: [DropItem], _ label: String) -> Bool {
        defer { ui.dragging = nil; ui.dropRow = nil }
        guard case .tasks(let d)? = items.first(where: { if case .tasks = $0 { return true } else { return false } }) else { return false }
        store.addLabel(label, to: d.ids)
        return true
    }

    /// "Saturday, Jan 2", "Today", "Today, if there's time", "Owe".
    static func name(_ w: Where) -> String {
        switch w {
        case .list: return store.describe(w)
        case .date(let d, let s):
            let today = store.today
            let day = d == today ? "Today" : d == Days.add(today, 1) ? "Tomorrow" : Days.fmt(d, "EEEE, MMM d")
            return s && d == today ? day + ", if there's time" : day
        }
    }

    /// Dropping a repeating task on an undated list ends its repeat.
    static func warning(_ w: Where) -> String? {
        guard case .list = w, let ids = ui.dragging, ids.contains(where: { store.item($0)?.repeatRule != nil }) else { return nil }
        return ids.count == 1 ? "Its repeat will stop" : "Repeats will stop"
    }
}

enum Motion {
    /// The system's Reduce Motion setting, for animations started outside a view.
    @MainActor static var reduced: Bool {
        #if os(macOS)
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
        UIAccessibility.isReduceMotionEnabled
        #endif
    }
}

/// Where a dragged task will land, naming the destination. An insertion line on the Mac; on iPhone the rows open a gap.
struct DropSlot: View {
    var target: Where? = nil
    let open: Bool
    static let motion = Animation.spring(response: 0.28, dampingFraction: 0.82)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(macOS)
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 18
    #else
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 44
    #endif

    var body: some View {
        let label = target.map { w -> String in
            let n = Drops.name(w)
            return Drops.warning(w).map { n + " · " + $0 } ?? n
        }
        slot(label)
            .frame(height: open ? height : 0)
            .opacity(open ? 1 : 0)
            .clipped()
            .animation(reduceMotion ? nil : DropSlot.motion, value: open)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    @ViewBuilder private func slot(_ label: String?) -> some View {
        #if os(macOS)
        HStack(spacing: 6) {
            Circle().strokeBorder(Theme.accent, lineWidth: 2).frame(width: 8, height: 8)
            Rectangle().fill(Theme.accent).frame(height: 2)
            if let label { Text(label).font(.caption.weight(.medium)).foregroundStyle(Theme.accent).lineLimit(1).fixedSize() }
        }
        .padding(.horizontal, 6)
        #else
        RoundedRectangle(cornerRadius: 8)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            .foregroundStyle(Theme.accent.opacity(0.6))
            .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 8))
            .overlay { if let label { Text(label).font(.subheadline.weight(.medium)).foregroundStyle(Theme.accent).lineLimit(1) } }
            .padding(.vertical, 3)
        #endif
    }
}

/// The see-through card under the pointer or finger: the task's title, and a count when dragging several.
struct DragCard: View {
    let title: String
    let count: Int
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "circle").foregroundStyle(Theme.faint)
            Text(title).font(.body).lineLimit(1)
            if count > 1 {
                Text("\(count)").font(.caption.weight(.bold)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Theme.accent, in: Capsule())
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: 320, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .opacity(0.9)
    }
}

extension View {
    /// Opens a page after a dragged task hovers over its button for a moment (sidebar rows).
    func springLoaded(_ targeted: Bool, open: @escaping () -> Void) -> some View {
        self.task(id: targeted) {
            guard targeted else { return }
            try? await Task.sleep(nanoseconds: 800_000_000)
            if !Task.isCancelled { open() }
        }
    }
}

#if os(macOS)
/// Scrolls while a dragged task hovers near the top or bottom edge.
struct AutoScroll: ViewModifier {
    @ObservedObject private var ui = UIState.shared
    @State private var pos = ScrollPosition(edge: .top)
    @State private var offset: CGFloat = 0
    @State private var maxOffset: CGFloat = 0
    @State private var dir: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .scrollPosition($pos)
            .onScrollGeometryChange(for: CGPoint.self) { CGPoint(x: $0.contentOffset.y, y: max(0, $0.contentSize.height - $0.containerSize.height)) } action: { _, v in
                offset = v.x; maxOffset = v.y
            }
            .overlay(alignment: .top) { edge(-1) }
            .overlay(alignment: .bottom) { edge(1) }
            .task(id: dir) {
                while dir != 0 && !Task.isCancelled {
                    let y = min(max(0, offset + dir * 14), maxOffset)
                    if y != offset { pos.scrollTo(y: y) }
                    try? await Task.sleep(nanoseconds: 16_000_000)
                }
            }
            // A cancelled drag sends no event; the next mouse move (which never comes mid-drag) clears it.
            .onContinuousHover { if case .active = $0, ui.dragging != nil { ui.dragging = nil } }
    }

    @ViewBuilder private func edge(_ d: CGFloat) -> some View {
        if ui.dragging != nil {
            Color.clear.frame(height: 28).contentShape(Rectangle())
                .dropDestination(for: DropItem.self) { _, _ in false } isTargeted: { dir = $0 ? d : (dir == d ? 0 : dir) }
        }
    }
}
#endif

extension View {
    @ViewBuilder func autoScrollWhileDragging() -> some View {
        #if os(macOS)
        modifier(AutoScroll())
        #else
        self   // UIKit scrolls a scroll view on its own while a drag hovers near its edges.
        #endif
    }
}
