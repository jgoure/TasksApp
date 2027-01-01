#if os(iOS)
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// An iPhone row inside a small UIKit container that owns the long press.
///
/// Press and hold lifts the task. Move, and it's a drag. Let go without moving, and the task menu opens.
/// The menu only appears after the finger is up, so a drag can never slide into it and pick an item by accident.
/// (UIKit's own drag + context-menu pairing opens the menu while the finger is still down, and SwiftUI's
/// `.draggable` + `.contextMenu` sometimes opened it even mid-move.)
///
/// The SwiftUI row inside keeps its own taps, buttons and swipe, because gesture recognizers on the container
/// also see touches on the views inside it.
struct PhoneRow<Content: View>: UIViewRepresentable {
    let taskID: String
    var draggable: Bool
    @ViewBuilder var content: Content

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let c = context.coordinator
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = .clear
        host.safeAreaRegions = []
        host.view.translatesAutoresizingMaskIntoConstraints = false
        let box = UIView()
        box.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: box.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: box.bottomAnchor),
        ])

        // An invisible button that presents the menu from code (performPrimaryAction, iOS 17.4).
        // It sits behind the row, so it never takes a touch, but stays enabled: a disabled button won't show its menu.
        let button = MenuButton(type: .custom)
        button.showsMenuAsPrimaryAction = true
        button.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        box.insertSubview(button, at: 0)

        // Rows that can't be dragged (finished tasks, subtasks) open the menu on a plain hold-and-release.
        let hold = UILongPressGestureRecognizer(target: c, action: #selector(Coordinator.held(_:)))
        box.addGestureRecognizer(hold)

        let drag = UIDragInteraction(delegate: c)
        box.addInteraction(drag)

        c.host = host
        c.box = box
        c.button = button
        c.hold = hold
        c.drag = drag
        c.set(taskID: taskID, draggable: draggable)
        return box
    }

    func updateUIView(_ box: UIView, context: Context) {
        let c = context.coordinator
        c.host?.rootView = content
        c.set(taskID: taskID, draggable: draggable)
        c.host?.view.invalidateIntrinsicContentSize()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
        guard let host = context.coordinator.host else { return nil }
        let w = proposal.width ?? UIView.layoutFittingExpandedSize.width
        let s = host.sizeThatFits(in: CGSize(width: w, height: .greatestFiniteMagnitude))
        return CGSize(width: w, height: ceil(s.height))
    }

    @MainActor
    final class Coordinator: NSObject, UIDragInteractionDelegate {
        var host: UIHostingController<Content>?
        weak var box: UIView?
        var button: MenuButton?
        var hold: UILongPressGestureRecognizer?
        var drag: UIDragInteraction?
        var taskID = ""

        /// Where the finger was when the task lifted, and whether it has since moved far enough to be a drag.
        private var liftPoint: CGPoint?
        private var moved = false
        /// So the menu opens once per hold, whichever callback reports the hold first.
        private var menuDue = false

        func set(taskID: String, draggable: Bool) {
            self.taskID = taskID
            drag?.isEnabled = draggable    // off by default on iPhone
            hold?.isEnabled = !draggable   // with drag on, the drag's own long press handles the hold
        }

        // MARK: Menu

        /// Opens the task menu with its arrow at `point` in the row.
        func showMenu(at point: CGPoint) {
            guard let button, let box, box.window != nil, let t = Store.shared.item(taskID) else { return }
            button.center = CGPoint(x: min(max(point.x, 1), box.bounds.width - 1), y: min(max(point.y, 1), box.bounds.height - 1))
            button.menu = UIMenu(children: elements(TaskMenuModel.nodes(t), button: button))
            button.performPrimaryAction()
        }

        @objc func held(_ g: UILongPressGestureRecognizer) {
            guard g.state == .ended, let box else { return }
            showMenu(at: g.location(in: box))
        }

        /// Groups between dividers become inline sections, as iOS menus show them.
        private func elements(_ nodes: [MenuNode], button: MenuButton) -> [UIMenuElement] {
            var groups: [[UIMenuElement]] = [[]]
            for n in nodes {
                switch n.kind {
                case .divider:
                    groups.append([])
                case .action(let title, let checked, let destructive, let run):
                    let a = UIAction(title: title, attributes: destructive ? .destructive : [], state: checked ? .on : .off) { [weak button] _ in
                        button?.pick(run)
                    }
                    groups[groups.count - 1].append(a)
                case .submenu(let title, let children):
                    groups[groups.count - 1].append(UIMenu(title: title, children: elements(children, button: button)))
                }
            }
            let filled = groups.filter { !$0.isEmpty }
            if filled.count == 1 { return filled[0] }
            return filled.map { UIMenu(title: "", options: .displayInline, children: $0) }
        }

        // MARK: Drag

        func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: any UIDragSession) -> [UIDragItem] {
            guard let t = Store.shared.item(taskID), !t.done else { return [] }
            liftPoint = box.map { session.location(in: $0) }
            moved = false
            menuDue = true
            let payload = Drops.payload(t)
            let provider = NSItemProvider()
            // The same JSON TaskDrag's CodableRepresentation reads, so the app's SwiftUI drop targets accept it.
            if let data = try? JSONEncoder().encode(payload) {
                provider.registerDataRepresentation(forTypeIdentifier: UTType.tasksTask.identifier, visibility: .all) { done in
                    done(data, nil)
                    return nil
                }
            }
            // Dropped in another app, a task is its title.
            provider.registerObject(payload.title as NSString, visibility: .all)
            let item = UIDragItem(itemProvider: provider)
            item.localObject = payload.ids
            return [item]
        }

        func dragInteraction(_ interaction: UIDragInteraction, sessionDidMove session: any UIDragSession) {
            guard !moved, let box, let start = liftPoint else { return }
            let p = session.location(in: box)
            if hypot(p.x - start.x, p.y - start.y) > 10 { moved = true }
        }

        /// Letting go in place after the lift never starts a drag session: UIKit just plays the lift backwards,
        /// so the animation ends at `.start`. (A real drag ends it at `.end`.) That is the hold that opens the menu.
        func dragInteraction(_ interaction: UIDragInteraction, willAnimateLiftWith animator: any UIDragAnimating, session: any UIDragSession) {
            animator.addCompletion { [weak self] pos in
                if pos == .start { self?.heldInPlace() }
            }
        }


        func dragInteraction(_ interaction: UIDragInteraction, previewForLifting item: UIDragItem, session: any UIDragSession) -> UITargetedDragPreview? {
            guard let box else { return nil }
            let p = UIDragPreviewParameters()
            p.visiblePath = UIBezierPath(roundedRect: box.bounds, cornerRadius: 10)
            p.backgroundColor = .secondarySystemGroupedBackground
            return UITargetedDragPreview(view: box, parameters: p)
        }

        /// A fallback in case a future iOS reports the in-place release as a cancel instead. (`menuDue` keeps it to one menu.)
        func dragInteraction(_ interaction: UIDragInteraction, item: UIDragItem, willAnimateCancelWith animator: any UIDragAnimating) {
            animator.addCompletion { [weak self] _ in self?.heldInPlace() }
        }

        /// Also runs when a started drag is cancelled, which SwiftUI never reports.
        func dragInteraction(_ interaction: UIDragInteraction, session: any UIDragSession, didEndWith operation: UIDropOperation) {
            UIState.shared.dragging = nil
            UIState.shared.dropRow = nil
            if operation == .cancel { heldInPlace() } else { menuDue = false }
        }

        /// Lifted and let go without moving: that was a hold, not a drag, so open the menu.
        private func heldInPlace() {
            UIState.shared.dragging = nil
            guard menuDue, !moved, let at = liftPoint else { return }
            menuDue = false
            liftPoint = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.showMenu(at: at) }
        }
    }
}

/// Runs the picked menu item only after the menu has closed, so a sheet it opens isn't lost in the dismissal.
final class MenuButton: UIButton {
    private var pending: (() -> Void)?

    /// Whichever comes first runs it, once: the menu's close animation finishing, or a short fallback delay
    /// (in case UIKit calls the item's handler after it has begun closing the menu).
    func pick(_ run: @escaping () -> Void) {
        pending = run
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in self?.flush() }
    }

    private func flush() {
        guard let run = pending else { return }
        pending = nil
        run()
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        if let animator { animator.addCompletion { [weak self] in self?.flush() } } else { DispatchQueue.main.async { [weak self] in self?.flush() } }
    }
}
#endif
