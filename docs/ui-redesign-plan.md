# UI redesign plan

Status: proposed, waiting for approval. No app code has changed.

## Direction

Keep the one-page week. Replace hand-drawn structure with standard macOS and iOS structure.

- Mac: `NavigationSplitView` with a sidebar (This Week, Done, lists, labels), a standard toolbar (pin, search, +),
  a Task menu listing every command with its key, labels in Settings. With the sidebar hidden it is today's slim pinned note.
- iPhone: tabs (Week, Lists, Done, Search), a New Task sheet, a task details sheet, two-stage swipes.
  Right: short = today if there's time (stretch), long = tomorrow. On a task that is already a stretch, short commits it to today.
  Left: short = Owe, long = delete. On a task already in Owe, short moves it to today. Subtasks and finished tasks only delete.
  SwiftUI's built-in swipe actions can't run two actions by distance, so this needs a custom gesture, with matching VoiceOver actions.
- Both: system colors and text styles, named labels, "Moved 2x" instead of the second repeat-like symbol, compact empty days.

## Unchanged

Reminders as the only database, the notes metadata format, `QuickParser` / `SpokenParser` shorthand, Siri intents,
iCloud syncing, the Claude connector, Control-Option-Space, and the T, M, N, U, S and X keys.

## Steps (one commit each; run `./build.sh` after each)

1. Colors and type: `Shared/Model.swift` (`Theme`, `fs`), asset catalog accent color.
2. Rows and sections: `App/Rows.swift`, `App/MainView.swift`. Later groups show the dates they cover.
   Undo for "Move All to Today" (`Shared/Store.swift`).
3. Mac window: `App/TasksApp.swift`, `App/Mac.swift`, new `App/MacShell.swift`.
4. iPhone: new `App/PhoneShell.swift`, `App/TaskDetail.swift`.
   Also `Shared/Store.swift`: moving a task to an undated list removes its repeat and alerts, and Undo does not restore them.
   Fix Undo before adding the swipe to Owe.
5. Menu bar, quick add, widget: `App/Mac.swift`, `Widget/TasksWidget.swift`.
6. Final pass: VoiceOver, largest text sizes, dark mode, Reduce Motion, narrow windows, macOS 15 and iOS 18.

Picking a date, repeats, subtasks, drag and drop and undo all carry over.

## Open decisions

1. iPhone: tabs (suggested) or one long page?
2. Mac: sidebar open on first launch (suggested) or closed?
3. Add notes and times to task details as a last step (suggested), or leave out?
