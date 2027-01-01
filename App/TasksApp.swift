import SwiftUI
#if os(iOS)
import TipKit
#endif

@main
struct TasksApp: App {
    init() {
        TasksShortcuts.updateAppShortcutParameters()
        Store.titlesChanged = { TasksShortcuts.updateAppShortcutParameters() }
        #if os(iOS)
        try? Tips.configure([.displayFrequency(.weekly)])
        #endif
    }
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    #endif

    var body: some Scene {
        #if os(macOS)
        Window("Tasks", id: "main") {
            MacShell()
                .frame(minWidth: 270, minHeight: 300)
                .background(WindowChrome())
        }
        .defaultSize(width: 660, height: 720)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Task") { MacWindow.show(); Act.newTask() }.keyboardShortcut("n")
                Button("Quick Add") { QuickAddPanel.shared.show() }.keyboardShortcut("n", modifiers: [.command, .shift])
            }
            SidebarCommands()
            CommandMenu("Task") { TaskMenuCommands() }
        }
        Settings {
            TabView {
                LabelsView(embedded: true)
                    .tabItem { Label("Labels", systemImage: "tag") }
            }
            .frame(width: 440)
        }
        MenuBarExtra("Tasks", systemImage: "checklist") { MenuBarView() }
            .menuBarExtraStyle(.window)
        #else
        WindowGroup {
            PhoneShell()
        }
        #endif
    }
}
