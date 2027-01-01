# Tasks

A week-note style task manager for Mac and iPhone. You see the whole week on one page: what's left over,
what's on today (and what you'll do only if there's time), the next six days, later weeks, and undated lists
like "Owe" and "Someday".

The "Tasks" list in Apple Reminders is its only database, so Siri, Claude, the stock Reminders app and
both devices always see the same tasks. iCloud does the syncing.

<img src="screenshots/mac-week.png" width="720" alt="The Mac window: sidebar with lists and labels, and the week with left over, today, if there's time and the next days">

<p>
  <img src="screenshots/iphone-week.png" width="240" alt="The week on iPhone: left over, today, if there's time, and the next days">
  <img src="screenshots/iphone-week-dark.png" width="240" alt="The same week in dark mode">
  <img src="screenshots/iphone-lists.png" width="240" alt="The Lists tab: undated lists and labels">
</p>

## Contents

- [How the week works](#how-the-week-works)
- [Install](#install)
- [Adding tasks: shorthand](#adding-tasks-shorthand)
- [On the Mac](#on-the-mac)
- [On iPhone](#on-iphone)
- [Labels](#labels)
- [Widget and Control Center](#widget-and-control-center)
- [Siri](#siri)
- [Claude](#claude)
- [How it stores things](#how-it-stores-things)
- [Project layout](#project-layout)

## How the week works

From top to bottom, the week page shows:

| Section | What's in it |
|---|---|
| **Today, X done** | The most recent day you finished things (**Yesterday** if nothing's done yet today). **All Done** or **Earlier Days** opens everything you've finished. |
| **Left Over** | Tasks from earlier days you didn't finish. Each has buttons to settle it: **Did It**, **Today**, **Tomorrow**, **Skip** (repeating tasks), **Pick Date…** or **No Date**. **Move All to Today** moves them all at once. |
| **Today** | What you've committed to today. |
| **If there's time** | Stretch tasks for today: nice to do, fine to skip. They don't count as pushed back if you move them. |
| **The next six days** | One section per day. Empty days shrink to a single line. |
| **Later** | Tasks beyond this week, grouped by week ("Jan 11 – 17"). |
| **No Date** | The undated lists (Owe, Blockers, Someday, …). On iPhone these are in the Lists tab. |

Under each task's title, a second line shows its labels (in their colors), time, day, repeat, and
**Moved 2x** if a committed task has been pushed to a later day twice.

Almost every change shows a message at the bottom with **Undo**: moving, finishing, deleting, adding.

## Install

Needs macOS 15 or later, iOS 18 or later, and Xcode. On first launch, allow access to Reminders; the app
creates the "Tasks" list if it doesn't exist.

- **Mac:** `./install.sh` builds a Release copy, installs it in /Applications and restarts it.
- **iPhone:** put your phone's ID (from `xcrun devicectl list devices`) in a file named `.iphone-id` next to
  the script, then run `./install-iphone.sh`. The phone must be unlocked and plugged in or on the same Wi-Fi.
  With a free Apple developer team the install lasts 7 days; with the paid program, a year.
- `./build.sh` just builds the Mac app (Debug) to check for errors.

## Adding tasks: shorthand

Type a task and add shorthand at the end. It works in the Mac's add box, the floating Quick Add panel,
the menu bar, and the iPhone's New Task sheet.

| Type at the end | Does |
|---|---|
| `today`, `tomorrow` (`tom`), `fri`, `friday` | That day. With no day, a task goes on today. |
| `next week` | Next Monday. |
| `11/20`, `11/20/27` | That date (next year if it's already passed). |
| `every day`, `every sun`, `daily`, `weekly` | Repeats. |
| `/owe`, `/someday` | No date, on that list (the start of the name is enough). |
| `#conflict` | That label (the start of the name is enough). Use several if you like. |
| `~` | Today, only if there's time. |

Examples: `Apply: MoeGo fri` · `Call Alex /owe` · `Read IRA guide ~` · `Water the plants every sun` · `Dentist 11/20 #conflict`

While you type, a preview (**→ Fri · Conflict**) shows what the shorthand will do. On the Mac, the **ⓘ**
in the empty add box lists the shorthand; hover for a tooltip or click for a cheat sheet.

## On the Mac

<p>
  <img src="screenshots/mac-week-dark.png" width="520" alt="The Mac window in dark mode">
  <img src="screenshots/mac-slim.png" width="245" alt="With the sidebar hidden: the slim week note">
</p>

### The window

- **Sidebar:** **This Week**, **Done**, your undated lists and your labels. Click one to see it.
  Hide the sidebar (toolbar button or **View ▸ Hide Sidebar**) for a slim week note; the window shrinks by the
  sidebar's width, and grows back when you show it.
- **Toolbar:** **pin** keeps the window on top of other windows, **+** (⌘N) puts the cursor in the add box,
  and **Search** finds open and finished tasks by title or notes.
- The add box sits at the top of the week. On a list's or label's page, it adds to that list or label.

### Selecting and the keys

Click a task to select it, then use the keys. Every command is also in the **Task** menu with its key.

| Key | Does |
|---|---|
| ↑ ↓ | Select the task above or below |
| Space or X | Mark done |
| T | Today |
| M | Tomorrow |
| N | Next Monday |
| U | No date (to its list, or the first list) |
| S | Make it a stretch, or commit a stretch to today |
| Return | Rename |
| Delete | Delete (with Undo) |
| ⌥↑ ⌥↓ | Move up or down within its day or list |
| ⌘I | Details |
| Esc | Clear the selection |

Single-letter keys only work while the task list has focus, so they never get in the way of typing.

### Editing a task

<p>
  <img src="screenshots/mac-rename.png" width="480" alt="Editing a task's title in place on the Mac">
  <img src="screenshots/mac-detail.png" width="300" alt="The details sheet on the Mac">
</p>

- **Rename:** click a selected task again, press Return, or choose **Rename** from its menu. The title becomes
  a field with a blue outline. Return or clicking away saves; Esc cancels.
- **Menu:** right-click a task, or click the **⋯** that appears when you point at it: Today, Tomorrow,
  Next Monday, Pick Date…, No Date, stretch, Skip to Next Time, Labels, Repeat, Add Subtask, Details…,
  Rename, Delete.
- **Details** (⌘I or **Details…**): title, notes, day or list, time (with an alert), stretch, repeat,
  labels and subtasks in one place. Changes save as you make them.

### Drag and drop

- Drag a task onto a day, a list, or between two tasks. The landing spot shows a line naming where it will go
  (**Saturday, Jan 2**), and warns if a repeat will stop (undated tasks can't repeat).
- ⌘-click or ⇧-click to select several, then drag them together (a badge shows how many).
- Drop on a list or **This Week** in the sidebar to move there; drop on a label to add that label.
  Hover over a sidebar item for a moment to open it while dragging.
- Drag text in from another app to make tasks, one per line. Drag a task out to another app to get its title.
- Every drop, even of several tasks, is one Undo.

### Menu bar and Quick Add

<img src="screenshots/mac-quickadd.png" width="400" alt="The floating Quick Add box">

- The **checklist** icon in the menu bar shows today's tasks and an add box. **Open Tasks** (⌘O) brings up the window.
- **Control-Option-Space** from any app (or **File ▸ Quick Add**, ⇧⌘N) opens a small floating add box.
- The app keeps running in the menu bar when you close its window.

## On iPhone

<p>
  <img src="screenshots/iphone-newtask.png" width="240" alt="The New Task sheet with shorthand and its preview">
  <img src="screenshots/iphone-detail.png" width="240" alt="A task's details: notes, day, time, repeat, labels">
  <img src="screenshots/iphone-rename.png" width="240" alt="Editing a task's title in place">
</p>

### Tabs

- **Week:** the week page. **+** opens New Task.
- **Lists:** your undated lists and labels. Open one to see its tasks; its **+** adds straight to it.
  **New Label…** and **Edit Labels…** are at the bottom.
- **Done:** everything you've finished, newest at the bottom, with search.
- **Search:** open and finished tasks by title or notes.

### Adding

Tap **+**. Type the task (shorthand works, with a preview under the field), then optionally pick **When**
(a day, a date or an undated list), **Only If There's Time**, **Repeat** and **Labels**. Tap **Add**.

### Touching a task

| Do this | What happens |
|---|---|
| Tap the circle | Mark done (with Undo) |
| Tap the title's words | Edit the title in place. Tap ✓, Return or anywhere else to save. |
| Tap elsewhere on the row | Details |
| Hold, then move | Drag it to another day, list or spot. Hold over a tab to switch to it. |
| Hold, then let go | The task menu |
| Tap **⋯** | The task menu |

### Swipes

Each direction has two stages. The color and label behind the row change as you cross into the second, with a
tick you can feel.

| Swipe | A little | A long way |
|---|---|---|
| Right → | **If There's Time** today (on a stretch task: **Today**, to commit to it) | **Tomorrow** |
| ← Left | **Owe** (on a task already in Owe: **Today**) | **Delete** |

Subtasks and finished tasks only have Delete. VoiceOver offers the same actions in the Actions rotor.

## Labels

Labels are colored tags like **Conflict** or **Health**. A task can have several.

- **Put a label on a task:** type `#name` at the end when adding, pick it under **Labels** in the task's menu or
  details, or (Mac) drag the task onto the label in the sidebar.
- **Make a label:** **New Label…** in any task's Labels menu (it goes on that task), in details, in the
  New Task sheet, the **+** on the sidebar's Labels header (Mac), or **New Label…** in the Lists tab (iPhone).
- **Rename, recolor or delete:** **Edit Labels…** (in any task's Labels menu, the sidebar, the Lists tab, or
  Settings ⌘, on the Mac). Tap the color dot for a color menu; edit the name and it saves when you leave the
  field. Renaming keeps the `#tag`, so tasks keep the label. Deleting takes it off every task, after asking.
- See all tasks with a label: click it in the sidebar (Mac) or open it in the Lists tab (iPhone).

<img src="screenshots/iphone-labels.png" width="240" alt="The label editor: color, name, tag and delete for each label">

## Widget and Control Center

- **Today widget** (small, medium, large) for the Home Screen and the Mac desktop: tick tasks off right there,
  and tap **+** to add one (Quick Add on the Mac, New Task on iPhone).
- **Add Task control** (iOS 18) for Control Center, the Lock Screen or the Action button: opens New Task.

## Siri

Phrases must include the app name ("Tasks"); Apple requires it for any app that isn't Reminders.

| Say | Then |
|---|---|
| "Add a task in Tasks" | Siri asks "What's the task?" Answer with the task and when: "Email Victoria on Friday", "Call Alex to my Owe list", "Read the IRA guide as a stretch", "Water the plants every Sunday". |
| "Add a task for tomorrow in Tasks", "Add to my Owe list in Tasks", "Add a stretch task in Tasks" | The choice is in the phrase; Siri asks only for the task. |
| "Finish [task] in Tasks" | Marks it done. "Finish a task in Tasks" and Siri asks which one. |
| "Move [task] in Tasks" | Siri asks "To which day?" Answer "Friday", "tomorrow", "next week". |
| "What do I have to do today in Tasks", "Read my Tasks" | Reads out today, what's left over and what's done. |

After Finish and Move, a card shows what happened with an **Undo** button. Siri can't delete tasks.

## Claude

The Reminders connector in `~/Library/Application Support/Tasks Reminders/` reads and writes the same list,
including labels, stretch and undated lists, so you can ask Claude to add, move or review tasks.

## How it stores things

Reminders has no fields for labels, stretch, moves, the undated list, subtask links or manual order.
They are stored as the last line of each reminder's notes, e.g. `#employment ~stretch ↻2 /owe ^<parent id> =3`.
Label names and colors live in one completed reminder titled "⚙︎ Tasks app settings" (don't delete it).
A reminder with no date and no `/list` (say, one added in the Reminders app) shows under Today.

## Project layout

- `Shared/` model, shorthand parser and the Reminders store (used by the app and the widget)
- `App/` the Mac and iPhone app
  - `MacShell.swift` Mac window (sidebar, toolbar, Task menu), `PhoneShell.swift` iPhone tabs, New Task sheet and swipes
  - `MainView.swift` the week page and label editor, `Pages.swift` list, label and search pages, `TaskDetail.swift` details
  - `Rows.swift` task rows, menus and the add box, `PhoneRow.swift` iPhone hold-to-drag and hold-for-menu,
    `Drag.swift` drag and drop, `Shell.swift` keyboard commands shared by both
  - `Mac.swift` menu bar dropdown and Quick Add panel, `Intents.swift` Siri
- `Widget/` the Today widget and the Add Task control
- `Config/` Info.plists and entitlements
- `screenshots/` the pictures in this README (sample tasks, not real ones)

## License

MIT. See [LICENSE](LICENSE).
