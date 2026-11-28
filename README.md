# Tasks

A week-note style task manager for Mac and iPhone. The "Tasks" list in Apple Reminders is its only database,
so Siri, Claude, the stock Reminders app and both devices always see the same tasks (iCloud does the syncing).

## Layout

- `Shared/` model, quick add parser and the Reminders store (used by the app and the widget)
- `App/` the Mac and iPhone app: main screen, menu bar dropdown, quick add panel, "Add to Tasks" Siri action
- `Widget/` the Today widget (tick off tasks, + opens quick add)
- `Config/` Info.plists and Mac entitlements

## Where the extras live

Reminders has no fields for labels, stretch, slips, the undated list, subtask links or manual order.
They are stored as the last line of each reminder's notes, e.g. `#employment ~stretch ↻2 /owe ^<parent id> =3`.
Label names and colors live in one completed reminder titled "⚙︎ Tasks app settings" (don't delete it).
A reminder with no date and no `/list` shows under Today.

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
