# UI redesign plan

Status: implemented on the `ui-redesign` branch, with the suggested answer to each open decision
(tabs on iPhone, sidebar open on first launch, notes and times added as a last step). Still to confirm on devices: see "Check on a device" below.

## Direction

Keep the one-page week. Replace hand-drawn structure with standard macOS and iOS structure.

- Mac: `NavigationSplitView` with a sidebar (This Week, Done, lists, labels), a standard toolbar (pin, search, +),
  a Task menu listing every command with its key, labels in Settings. With the sidebar hidden it is today's slim pinned note.
- iPhone: tabs (Week, Lists, Done, Search), a New Task sheet, a task details sheet, two-stage swipes.
  Right: short = today if there's time (stretch), long = tomorrow. On a task that is already a stretch, short commits it to today.
  Left: short = Owe, long = delete. On a task already in Owe, short moves it to today. Subtasks and finished tasks only delete.
  SwiftUI's built-in swipe actions can't run two actions by distance, so this needs a custom gesture, with matching VoiceOver actions.
- Both: system colors and text styles, named labels, "Moved 2x" instead of the second repeat-like symbol, compact empty days.

## Drag and drop

- The dragged task is a see-through card that names its destination ("Saturday, Jan 2") and warns when a repeat will stop.
- Mac: lifts after about 3 points of movement, insertion line, list highlighted in the sidebar, Command- or Shift-click to drag several (count badge).
- iPhone: press and hold to lift (with haptic), rows open a gap. Hold and release without moving shows the task menu.
- Both: one highlighted target at a time, auto-scroll near the edges, hold over a list or tab to open it, subtasks travel with the parent.
- Invalid drop or Esc returns the task. Every drop, including a group, is one Undo. Dropped tasks stay selected on the Mac.
- Same result without dragging: menus, Move Up / Move Down (Option-Up, Option-Down), VoiceOver actions.
- Text dragged in from another app becomes a task (Mac). Today unknown text is ignored.
- A task dragged out to another app gives its title. Today `.draggable(t.id)` gives the internal Reminders ID.
  Use a custom `Transferable` type for in-app moves with the title as the text version.
- To confirm on a device: hovering over the standard iPhone tab bar to switch tabs mid-drag, and hold-to-drag next to the custom swipe.

## Siri and quick buttons

Target phone: iPhone 14, which does not support Siri AI. Build on App Shortcuts first.

Today: three App Intents (add, add stretch, read today) with fixed phrases. App Shortcuts phrases are not supported on macOS.

- New App Shortcuts with one optional task parameter: "Finish [task] in Tasks" and "Move [task] in Tasks" (then asks "To which day?").
  Needs a `TaskEntity` whose query suggests open tasks, and `updateAppShortcutParameters()` whenever tasks change.
  With no task named, Siri asks which one.
- Adding stays two steps, because a phrase cannot contain free text. Keep the three existing shortcuts and their phrases.
- Writes go through the same rules as the app: slip counts, repeat copies, stretch only for today.
- Replace the hard-coded `ListChoice` enum with lists read from settings. Saved shortcuts that use it need checking.
- Answers: short, complete without a screen, no app name, specific errors.
- Result cards: tick off today's tasks, Undo after changes. No delete by voice.
- Add Task control for Control Center and the Lock Screen (iOS 18 and later).
- Tip in the app, shown occasionally, that a phrase exists.

Prove first, in this order:
1. "Finish [task]" on the iPhone 14, with real task names of different lengths.
2. Whether Siri still speaks when a card is shown (see the comment in `TodayTasksIntent`). If not, keep that answer voice only.

Later, on a device with Siri AI: adopt the iOS 27 / macOS 27 `.reminders` schemas (`createReminder`, `updateReminder`, `deleteReminders`)
on the same `TaskEntity`, and annotate on-screen rows so "move this to Monday" works. Check first that Siri accepts `createReminder`
(one report of trouble: https://developer.apple.com/forums/thread/844505), that it does not answer from Apple's Reminders instead,
and that Spotlight does not list a task twice.

## Unchanged

Reminders as the only database, the notes metadata format, `QuickParser` / `SpokenParser` shorthand, existing Siri phrases,
iCloud syncing, the Claude connector, Control-Option-Space, and the T, M, N, U, S and X keys.

## Steps (one commit each; run `./build.sh` after each)

1. Colors and type: `Shared/Model.swift` (`Theme`, `fs`), asset catalog accent color.
2. Rows and sections: `App/Rows.swift`, `App/MainView.swift`. Later groups show the dates they cover.
   Undo for "Move All to Today" (`Shared/Store.swift`).
3. Mac window: `App/TasksApp.swift`, `App/Mac.swift`, new `App/MacShell.swift`.
4. iPhone: new `App/PhoneShell.swift`, `App/TaskDetail.swift`.
   Also `Shared/Store.swift`: moving a task to an undated list removes its repeat and alerts, and Undo does not restore them.
   Fix Undo before adding the swipe to Owe.
5. Drag and drop: `App/Rows.swift`, both shell files, `Shared/Store.swift` (group moves with one Undo).
6. Siri and quick buttons: `App/Intents.swift`, `Shared/Light.swift`, `Widget/TasksWidget.swift`.
7. Menu bar, quick add, widget: `App/Mac.swift`, `Widget/TasksWidget.swift`.
8. Final pass: VoiceOver, largest text sizes, dark mode, Reduce Motion, narrow windows, macOS 15 and iOS 18.

Picking a date, repeats, subtasks, drag and drop and undo all carry over.

## Open decisions

1. iPhone: tabs (suggested) or one long page?
2. Mac: sidebar open on first launch (suggested) or closed?
3. Add notes and times to task details as a last step (suggested), or leave out?

## Check on a device

These can't be confirmed from a build alone:

1. "Finish [task]" on the iPhone 14 with real task names of different lengths, and "Move [task]".
2. Whether Siri still speaks when the Finish and Move cards show. If not, drop the card for that answer.
   "What's on today" stays voice-only until this is known (`TodayTasksIntent`).
3. The Undo button on a Siri card, and the Add Task control in Control Center.
4. Drag and drop: hover over a tab to switch mid-drag, hold-to-drag next to the custom swipe, and that iOS scrolls
   near the edges on its own (the Mac has its own edge scrolling).
5. Saved shortcuts that used the old fixed list choice (Owe / Blockers / Someday) need the list picked again.

Not done as planned: the dragged card can't change while dragging (the system fixes its image when the drag starts),
so the destination and the repeat warning show at the landing spot instead.
