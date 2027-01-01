import SwiftUI

/// Everything about one task on one screen: title, day or list, stretch, repeat, labels, subtasks.
/// Changes save as they're made.
struct TaskDetail: View {
    let id: String
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var notes = ""
    @State private var newSub = ""
    @State private var confirmDelete = false
    @State private var newLabel = false

    /// "date" or a list id.
    private static let dated = "\u{0}date"

    var body: some View {
        NavigationStack {
            Group {
                if let t = store.item(id) { form(t) } else {
                    ContentUnavailableView("Task Not Found", systemImage: "questionmark.circle", description: Text("It may have been finished or deleted on another device."))
                }
            }
            .navigationTitle("Details")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { commitTitle(); store.setNotes(id, notes); dismiss() } }
            }
        }
        .onAppear { title = store.item(id)?.title ?? ""; notes = store.item(id)?.notes ?? "" }
        .onDisappear { commitTitle(); store.setNotes(id, notes) }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 480)
        #endif
    }

    @ViewBuilder private func form(_ t: TaskItem) -> some View {
        let top = t.meta.parent == nil
        let day = store.effectiveDay(t)
        Form {
            Section {
                TextField("Title", text: $title, prompt: Text("Title"), axis: .vertical)
                    .labelsHidden()   // on the Mac a grouped form would caption it and push the text right
                    .font(.headline)
                    .onSubmit(commitTitle)
                    .disabled(t.done)
                TextField("Notes", text: $notes, prompt: Text("Notes"), axis: .vertical)
                    .labelsHidden()
                    .lineLimit(2...8)
                    .foregroundStyle(Theme.muted)
            }
            if top && !t.done {
                Section {
                    Picker("When", selection: Binding(
                        get: { day != nil ? TaskDetail.dated : (t.meta.list ?? "") },
                        set: { v in
                            if v == TaskDetail.dated { store.move(id, to: .date(store.today, stretch: false)) } else { store.move(id, to: .list(v)) }
                        })) {
                        Text("On a Day").tag(TaskDetail.dated)
                        ForEach(store.settings.lists) { l in Text("No Date · " + l.name).tag(l.id) }
                    }
                    if let day {
                        DatePicker("Day", selection: Binding(
                            get: { Days.date(day) },
                            set: { store.move(id, to: .date(Days.day($0), stretch: false)) }),
                                   in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                        if day < store.today {
                            Text("Left over from " + Days.rel(day, today: store.today)).font(.footnote).foregroundStyle(Theme.warnInk)
                        }
                        Toggle("Time", isOn: Binding(
                            get: { t.hour != nil },
                            set: { on in store.setTime(id, hour: on ? 9 : nil) }))
                        if let h = t.hour {
                            DatePicker("At", selection: Binding(
                                get: { Calendar.current.date(from: DateComponents(hour: h, minute: t.minute ?? 0)) ?? Date() },
                                set: { d in
                                    let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                                    store.setTime(id, hour: c.hour ?? h, minute: c.minute ?? 0)
                                }), displayedComponents: .hourAndMinute)
                        }
                        if day == store.today {
                            Toggle("Only If There's Time", isOn: Binding(get: { t.meta.stretch }, set: { _ in store.toggleStretch(id) }))
                        }
                        Picker("Repeat", selection: Binding(
                            get: { t.repeatRule.map { $0.interval == 1 ? $0.unit : "custom" } ?? "" },
                            set: { v in if v != "custom" { store.setRepeat(id, v.isEmpty ? nil : v) } })) {
                            Text("Never").tag("")
                            Text("Daily").tag("daily")
                            Text("Weekly").tag("weekly")
                            Text("Monthly").tag("monthly")
                            Text("Yearly").tag("yearly")
                            if let r = t.repeatRule, r.interval != 1 { Text(r.label.capitalized).tag("custom") }
                        }
                        if t.repeatRule != nil {
                            Button("Skip to Next Time") { store.skip(id) }
                        }
                    }
                    if t.meta.slips > 0 {
                        LabeledContent("Moved", value: "\(t.meta.slips)x")
                    }
                }
            }
            Section("Labels") {
                ForEach(store.allLabels) { l in
                    Button { store.toggleLabel(id, l.id) } label: {
                        HStack {
                            Image(systemName: "circle.fill").foregroundStyle(Palette.color(l.color)).imageScale(.small)
                            Text(l.name).foregroundStyle(Theme.ink)
                            Spacer()
                            if t.meta.labels.contains(l.id) { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(t.meta.labels.contains(l.id) ? .isSelected : [])
                }
                Button("New Label…") { newLabel = true }
            }
            if top {
                Section("Subtasks") {
                    ForEach(store.kids(of: id).sorted { ($0.meta.order ?? .max, $0.created ?? .distantPast) < ($1.meta.order ?? .max, $1.created ?? .distantPast) }) { k in
                        HStack {
                            Button { store.toggleDone(k.id) } label: {
                                Image(systemName: k.done ? "checkmark.circle.fill" : "circle").foregroundStyle(k.done ? Theme.accent : Theme.faint)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(k.done ? "Mark not done" : "Mark done")
                            Text(k.title).strikethrough(k.done).foregroundStyle(k.done ? Theme.muted : Theme.ink)
                        }
                    }
                    .onDelete { idx in
                        let kids = store.kids(of: id).sorted { ($0.meta.order ?? .max, $0.created ?? .distantPast) < ($1.meta.order ?? .max, $1.created ?? .distantPast) }
                        idx.map { kids[$0].id }.forEach(store.delete)
                    }
                    if !t.done {
                        TextField("Add Subtask", text: $newSub)
                            .onSubmit {
                                let v = newSub.trimmingCharacters(in: .whitespaces)
                                guard !v.isEmpty else { return }
                                store.add(Parsed(title: v), parent: id)
                                newSub = ""
                            }
                    }
                }
            }
            Section {
                Button(t.done ? "Mark Not Done" : "Mark as Done") { store.toggleDone(id); if !t.done { dismiss() } }
                Button("Delete Task", role: .destructive) { confirmDelete = true }
                    .confirmationDialog("Delete \"\(t.title)\"?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { dismiss(); store.delete(id) }
                    } message: { Text("You can undo this right after.") }
            }
        }
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .newLabelPrompt(isPresented: $newLabel) { lid in
            if store.item(id)?.meta.labels.contains(lid) == false { store.toggleLabel(id, lid) }
        }
    }

    private func commitTitle() { store.rename(id, title) }
}
