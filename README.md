# Tasks

A week-note style task manager for Mac and iPhone. The "Tasks" list in Apple Reminders is its only database,
so Siri, Claude, the stock Reminders app and both devices always see the same tasks (iCloud does the syncing).

## Layout

- `Shared/` model, quick add parser and the Reminders store (used by the app and the widget)
- `App/` the Mac and iPhone app
  - `MacShell.swift` Mac window (sidebar, toolbar, Task menu), `PhoneShell.swift` iPhone tabs, New Task sheet and swipes
  - `MainView.swift` the week page, `Pages.swift` list, label and search pages, `TaskDetail.swift` the details sheet
  - `Rows.swift` task rows and menus, `Drag.swift` drag and drop, `Shell.swift` keyboard commands shared by both
  - `Mac.swift` menu bar dropdown and quick add panel, `Intents.swift` Siri
- `Widget/` the Today widget (tick off tasks, + opens quick add)
- `Config/` Info.plists and Mac entitlements

## Where the extras live

Reminders has no fields for labels, stretch, slips, the undated list, subtask links or manual order.
They are stored as the last line of each reminder's notes, e.g. `#employment ~stretch ↻2 /owe ^<parent id> =3`.
Label names and colors live in one completed reminder titled "⚙︎ Tasks app settings" (don't delete it).
A reminder with no date and no `/list` shows under Today.

## Using it

- Mac: select a task and use the keys (also listed in the Task menu): Space or X done, T today, M tomorrow,
  N next Monday, U no date, S stretch, Return rename, Delete, Option-Up / Option-Down to reorder, Cmd-I details.
  Command- or Shift-click to pick several and drag them together. Cmd-N new task, Shift-Cmd-N or
  Control-Option-Space quick add from anywhere. Labels are edited in Settings.
- iPhone: tap a task for its details. Swipe right a little for "if there's time" today (or to commit a stretch),
  a long way for tomorrow. Swipe left a little for Owe (or back to today from Owe), a long way to delete.
  Press and hold to drag; hold and let go for the menu.

## Build

- Mac: `./install.sh` builds a Release copy, installs it in /Applications and restarts it.
- iPhone: `xcodebuild -project Tasks.xcodeproj -scheme Tasks -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build-device -allowProvisioningUpdates build`
  then `xcrun devicectl device install app --device <UDID> build-device/Build/Products/Release-iphoneos/Tasks.app`.
  With a free Apple developer team the install lasts 7 days; with the paid program, a year.

## Claude

The Reminders connector in `~/Library/Application Support/Tasks Reminders/` reads and writes the same list,
including labels, stretch and undated lists.

## Siri

Phrases must include the app name ("Tasks"); Apple requires it for any app that isn't Reminders.

- Add: "Add a task in Tasks" → Siri asks "What's the task?" → "Email Victoria on Friday".
  The answer understands days ("tomorrow", "on Friday", "November 20th", "every Sunday"),
  lists ("to my Owe list") and "as a stretch" (`SpokenParser` in `Shared/Parser.swift`).
- Shortcuts with the choice in the phrase: "Add a task for tomorrow in Tasks", "Add to my Owe list in Tasks",
  "Add a stretch task in Tasks".
- Today: "What do I have to do today in Tasks", "What's on my Tasks today", "Read my Tasks".
- Finish: "Finish [task] in Tasks", or "Finish a task in Tasks" and Siri asks which.
- Move: "Move [task] in Tasks" → "To which day?" → "Friday".
- Control Center and Lock Screen: an Add Task button (iOS 18).

## License

MIT. See [LICENSE](LICENSE).
