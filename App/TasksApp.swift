import SwiftUI

@main
struct TasksApp: App {
    init() { TasksShortcuts.updateAppShortcutParameters() }
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    #endif

    var body: some Scene {
        #if os(macOS)
        Window("Tasks", id: "main") {
            MainView()
                .frame(minWidth: 270, minHeight: 300)
                .background(WindowChrome())
                .ignoresSafeArea(.container, edges: .top)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 370, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Quick Add") { QuickAddPanel.shared.show() }.keyboardShortcut("n")
            }
        }
        MenuBarExtra("Tasks", systemImage: "checklist") { MenuBarView() }
            .menuBarExtraStyle(.window)
        #else
        WindowGroup {
            MainView().onOpenURL { url in if url.host == "add" { UIState.shared.focusAdd += 1 } }
        }
        #endif
    }
}
