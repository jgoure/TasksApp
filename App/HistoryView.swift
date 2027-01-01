import SwiftUI

/// Everything finished, one section per day, oldest at the top. Opens at the bottom (newest).
/// Days in the past week start open; older days start collapsed.
struct HistoryView: View {
    /// Shown as a page (Mac sidebar, iPhone tab) rather than a sheet: no title row or Done button.
    var embedded = false
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    /// Days whose open/closed state the user flipped from the default.
    @State private var flipped: Set<Day> = []
    @State private var query = ""

    private var days: [(day: Day, items: [TaskItem])] {
        var dd: [Day: [TaskItem]] = [:]
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        for t in store.done where q.isEmpty || t.title.lowercased().contains(q) {
            if let d = t.doneDay { dd[d, default: []].append(t) }
        }
        return dd.keys.sorted().map { d in (d, dd[d]!.sorted { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) }) }
    }

    var body: some View {
        let today = store.today
        let weekStart = Days.add(today, -6)
        let all = days
        let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if !embedded { Text("Done").font(.title3.weight(.bold)) }
                Text("\(all.reduce(0) { $0 + $1.items.count }) \(searching ? "found" : "finished")").font(.subheadline).foregroundStyle(Theme.muted)
                Spacer()
                if !embedded { Button("Close") { dismiss() }.keyboardShortcut(.defaultAction) }
            }
            .padding(.horizontal, 16).padding(.top, embedded ? 8 : 14).padding(.bottom, 8)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.subheadline).foregroundStyle(Theme.faint)
                TextField("Search everything you've finished", text: $query).textFieldStyle(.plain).font(.callout)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").font(.subheadline).foregroundStyle(Theme.faint) }
                        .buttonStyle(.plain).help("Clear search")
                }
            }
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 12).padding(.bottom, 6)
            if all.isEmpty {
                Spacer()
                Text(query.isEmpty ? "Nothing finished yet." : "Nothing finished matches.").font(.callout).foregroundStyle(Theme.faint)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(all, id: \.day) { d in
                            // While searching, every matching day is open.
                            let open = searching || (d.day >= weekStart) != flipped.contains(d.day)
                            section(d.day, d.items, open: open, today: today)
                        }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 12)
                }
                .defaultScrollAnchor(.bottom)
                .id(searching) // start again at the bottom (newest) when search starts or ends
            }
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.ink)
        #if os(macOS)
        .frame(minWidth: embedded ? nil : 360, idealWidth: embedded ? nil : 420, minHeight: embedded ? nil : 420, idealHeight: embedded ? nil : 640)
        #endif
    }

    @ViewBuilder private func section(_ day: Day, _ items: [TaskItem], open: Bool, today: Day) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Button {
                withAnimation(Motion.reduced ? nil : .easeOut(duration: 0.15)) {
                    if flipped.contains(day) { flipped.remove(day) } else { flipped.insert(day) }
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold)).foregroundStyle(Theme.faint)
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .frame(width: 10)
                    Text(title(day, today: today)).font(.body.weight(.bold))
                        .foregroundStyle(open ? Theme.ink : Theme.muted)
                    Text("\(items.count) done").font(.subheadline).foregroundStyle(Theme.faint)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 9).padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                ForEach(items) { t in TaskRow(t: t) }
            }
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func title(_ day: Day, today: Day) -> String {
        if day >= Days.add(today, -6) { return Days.rel(day, today: today) }
        return Days.fmt(day, Days.fmt(day, "yyyy") == Days.fmt(today, "yyyy") ? "EEE, MMM d" : "EEE, MMM d, yyyy")
    }
}
