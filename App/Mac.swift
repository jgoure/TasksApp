#if os(macOS)
import SwiftUI
import AppKit
import Carbon.HIToolbox

enum MacWindow {
    static var main: NSWindow?
    static func apply(pinned: Bool) { main?.level = pinned ? .floating : .normal }
    static func show() {
        NSApp.activate(ignoringOtherApps: true)
        main?.makeKeyAndOrderFront(nil)
    }

    /// Widens or narrows the window on its left side, where the sidebar is, so the page stays where it was.
    /// Kept within the screen and the window's minimum size. Full screen is left alone.
    static func resize(by dx: CGFloat) {
        guard let w = main, dx != 0, !w.styleMask.contains(.fullScreen) else { return }
        var f = w.frame
        let right = f.maxX
        f.size.width = max(w.minSize.width, f.width + dx)
        f.origin.x = right - f.width
        if let s = w.screen?.visibleFrame {
            f.size.width = min(f.width, s.width)
            if f.minX < s.minX { f.origin.x = s.minX }
        }
        w.setFrame(f, display: true, animate: true)
    }
}

/// Grabs the main window so it can be pinned on top and reopened.
struct WindowChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            guard let w = v.window else { return }
            MacWindow.main = w
            w.isReleasedWhenClosed = false
            // A new name so the wider window (with its sidebar) starts at its default size once.
            w.setFrameAutosaveName("TasksWindow")
            MacWindow.apply(pinned: UserDefaults.standard.bool(forKey: "pinned"))
        }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// A small floating add box: the global shortcut, the widget's + and tasks://add all open it.
@MainActor
final class QuickAddPanel: NSObject, NSWindowDelegate {
    static let shared = QuickAddPanel()
    private var panel: KeyPanel?

    func show() {
        let p = panel ?? make()
        let host = NSHostingView(rootView: QuickAddPanelView { [weak self] in self?.hide() })
        p.contentView = host
        let size = host.fittingSize
        if let s = NSScreen.main?.visibleFrame {
            p.setFrame(NSRect(x: s.midX - size.width / 2, y: s.minY + s.height * 0.68, width: size.width, height: size.height), display: true)
        }
        p.makeKeyAndOrderFront(nil)
    }
    func hide() { panel?.orderOut(nil) }
    func windowDidResignKey(_ notification: Notification) { hide() }

    private func make() -> KeyPanel {
        let p = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 80), styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered, defer: false)
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.isFloatingPanel = true
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isMovableByWindowBackground = true
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { p.standardWindowButton(b)?.isHidden = true }
        p.delegate = self
        panel = p
        return p
    }
}

struct QuickAddPanelView: View {
    let close: () -> Void
    var body: some View {
        QuickAddBar(autoFocus: true, onAdded: close)
            .padding(14)
            .frame(width: 460)
            .background(.regularMaterial)
            .ignoresSafeArea()
            .onExitCommand(perform: close)
    }
}

/// A Force Click (a hard press on a Force Touch trackpad) on a task edits its title in place.
/// SwiftUI has no Force Click API, so this watches the trackpad's pressure events and uses the row under the pointer.
@MainActor
enum ForceClick {
    static func install() {
        NSEvent.addLocalMonitorForEvents(matching: .pressure) { e in
            // Stage 2 is the deep press; stageTransition > 0 means it was just reached.
            if e.stage == 2 && e.stageTransition > 0 { Task { @MainActor in rename() } }
            return e
        }
    }
    private static func rename() {
        let ui = UIState.shared
        guard let id = ui.hoverRow, let t = Store.shared.item(id), !t.done else { return }
        ui.selected = []
        ui.sel = id
        ui.renaming = id
    }
}

/// Control-Option-Space from anywhere opens quick add.
enum HotKey {
    static var action: (() -> Void)?
    private static var ref: EventHotKeyRef?
    static func register() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.action?() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x54534B53), id: 1)
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURL(_:reply:)), forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
        HotKey.action = { QuickAddPanel.shared.show() }
        HotKey.register()
        ForceClick.install()
        Task { @MainActor in await Store.shared.start() }
        // Fetch from iCloud once a minute, and notice midnight and anything missed while asleep.
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            Task { @MainActor in Store.shared.pull() }
        }
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        Task { @MainActor in Store.shared.pull() }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        let s = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue ?? ""
        Task { @MainActor in
            if URL(string: s)?.host == "add" { QuickAddPanel.shared.show() } else { MacWindow.show() }
        }
    }
}

struct MenuBarView: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        let b = store.board
        let cap = 14
        let main = Array(b.main.prefix(cap))
        let stretch = Array(b.stretch.prefix(max(0, cap - main.count)))
        let hidden = b.main.count + b.stretch.count - main.count - stretch.count
        VStack(alignment: .leading, spacing: 6) {
            QuickAddBar(showHint: true)
            if !b.leftover.isEmpty {
                Label("\(b.leftover.count) left over from earlier. Open Tasks to review them.", systemImage: "clock.arrow.circlepath")
                    .font(.subheadline).foregroundStyle(Theme.warnInk)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.warnSoft, in: RoundedRectangle(cornerRadius: 7))
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Today").font(.headline).foregroundStyle(Theme.accent)
                Text(Days.fmt(b.today, "EEE M/d")).font(.subheadline).foregroundStyle(Theme.faint)
            }
            .padding(.leading, 6).padding(.top, 2)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(main) { TaskRow(t: $0, plain: true) }
                if main.isEmpty && stretch.isEmpty {
                    Text("Nothing for today.").font(.callout).foregroundStyle(Theme.faint).padding(.leading, 6).padding(.vertical, 3)
                }
                if !stretch.isEmpty {
                    HStack(spacing: 6) {
                        Text("If there's time").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted)
                        Rectangle().fill(Theme.line).frame(height: 1)
                    }
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    ForEach(stretch) { TaskRow(t: $0, plain: true) }
                }
                if hidden > 0 { Text("+\(hidden) more").font(.subheadline).foregroundStyle(Theme.faint).padding(.leading, 6) }
            }
            Divider()
            HStack {
                Button("Open Tasks") { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
                    .keyboardShortcut("o")
                Spacer()
                Text("⌃⌥Space adds from anywhere").font(.caption).foregroundStyle(Theme.faint)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.plain).font(.callout.weight(.medium)).foregroundStyle(Theme.accent)
            .padding(.horizontal, 4)
        }
        .padding(10)
        .frame(width: 330)
        .foregroundStyle(Theme.ink)
        .onAppear { store.pull() }
    }
}
#endif
