#if os(iOS)
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// An iPhone row inside a small UIKit container that carries UIKit's drag and context-menu interactions.
///
/// SwiftUI's `.draggable` and `.contextMenu` on the same view compete for the long press, and the menu sometimes
/// wins after the finger has started to move. UIKit's two interactions are built to share one press: hold to lift,
/// move to drag, let go without moving for the menu. The SwiftUI row inside keeps its own taps, buttons and swipe,
/// because gesture recognizers on the container also see touches on the views inside it.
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
        c.host = host
        c.box = box
        c.taskID = taskID
        box.addInteraction(UIContextMenuInteraction(delegate: c))
        let drag = UIDragInteraction(delegate: c)
        drag.isEnabled = draggable   // off by default on iPhone
        box.addInteraction(drag)
        c.drag = drag
        return box
    }

    func updateUIView(_ box: UIView, context: Context) {
        let c = context.coordinator
        c.host?.rootView = content
        c.taskID = taskID
        c.drag?.isEnabled = draggable
        c.host?.view.invalidateIntrinsicContentSize()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
        guard let host = context.coordinator.host else { return nil }
        let w = proposal.width ?? UIView.layoutFittingExpandedSize.width
        let s = host.sizeThatFits(in: CGSize(width: w, height: .greatestFiniteMagnitude))
        return CGSize(width: w, height: ceil(s.height))
    }

    @MainActor
    final class Coordinator: NSObject, UIContextMenuInteractionDelegate, UIDragInteractionDelegate {
        var host: UIHostingController<Content>?
        weak var box: UIView?
        var drag: UIDragInteraction?
        var taskID = ""
        /// The menu item picked. It runs once the menu has closed, so a sheet it opens isn't lost in the dismissal.
        private var pending: (() -> Void)?

        // MARK: Menu

        func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
            guard let t = Store.shared.item(taskID) else { return nil }
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
                UIMenu(children: self?.elements(TaskMenuModel.nodes(t)) ?? [])
            }
        }

        func contextMenuInteraction(_ interaction: UIContextMenuInteraction, previewForHighlightingMenuWithConfiguration configuration: UIContextMenuConfiguration) -> UITargetedPreview? {
            preview()
        }
        func contextMenuInteraction(_ interaction: UIContextMenuInteraction, previewForDismissingMenuWithConfiguration configuration: UIContextMenuConfiguration) -> UITargetedPreview? {
            preview()
        }

        func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) {
            guard let run = pending else { return }
            pending = nil
            if let animator { animator.addCompletion { run() } } else { run() }
        }

        /// Groups between dividers become inline sections, as iOS menus show them.
        private func elements(_ nodes: [MenuNode]) -> [UIMenuElement] {
            var groups: [[UIMenuElement]] = [[]]
            for n in nodes {
                switch n.kind {
                case .divider:
                    groups.append([])
                case .action(let title, let checked, let destructive, let run):
                    let a = UIAction(title: title, attributes: destructive ? .destructive : [], state: checked ? .on : .off) { [weak self] _ in
                        self?.pending = run
                    }
                    groups[groups.count - 1].append(a)
                case .submenu(let title, let children):
                    groups[groups.count - 1].append(UIMenu(title: title, children: elements(children)))
                }
            }
            let filled = groups.filter { !$0.isEmpty }
            if filled.count == 1 { return filled[0] }
            return filled.map { UIMenu(title: "", options: .displayInline, children: $0) }
        }

        // MARK: Drag

        func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: any UIDragSession) -> [UIDragItem] {
            guard let t = Store.shared.item(taskID), !t.done else { return [] }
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

        func dragInteraction(_ interaction: UIDragInteraction, previewForLifting item: UIDragItem, session: any UIDragSession) -> UITargetedDragPreview? {
            guard let box else { return nil }
            let p = UIDragPreviewParameters()
            p.visiblePath = UIBezierPath(roundedRect: box.bounds, cornerRadius: 10)
            p.backgroundColor = .secondarySystemGroupedBackground
            return UITargetedDragPreview(view: box, parameters: p)
        }

        func dragInteraction(_ interaction: UIDragInteraction, session: any UIDragSession, didEndWith operation: UIDropOperation) {
            // Also runs when a drag is cancelled, which SwiftUI never reports.
            UIState.shared.dragging = nil
            UIState.shared.dropRow = nil
        }

        private func preview() -> UITargetedPreview? {
            guard let box, box.window != nil else { return nil }
            let p = UIPreviewParameters()
            p.visiblePath = UIBezierPath(roundedRect: box.bounds, cornerRadius: 10)
            p.backgroundColor = .secondarySystemGroupedBackground
            return UITargetedPreview(view: box, parameters: p)
        }
    }
}
#endif
