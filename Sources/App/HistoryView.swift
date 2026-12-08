import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmClear = false

    var body: some View {
        if model.history.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 46, weight: .light))
                    .foregroundStyle(.secondary)
                Text("No clean-ups yet").font(.title2.weight(.semibold))
                Text("Each time you move things to the Trash, mac-a-room notes it here so you can see how much space you got back.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 400)
            }
            .padding(40)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    summary
                    ForEach(model.history) { entry in
                        HistoryRow(entry: entry)
                    }
                    HStack {
                        Spacer()
                        Button("Clear History…") { confirmClear = true }
                            .buttonStyle(.link)
                    }
                }
                .padding(24)
                .frame(maxWidth: 860)
                .frame(maxWidth: .infinity)
            }
            .confirmationDialog("Clear the history?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear History", role: .destructive) { model.clearHistory() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Only mac-a-room's notes are removed. Nothing on your Mac changes.")
            }
        }
    }

    private var summary: some View {
        let moved = model.history.reduce(Int64(0)) { $0 + $1.bytesMoved }
        let cleanups = model.history.filter { $0.itemCount > 0 }.count
        let gained = model.history.reduce(Int64(0)) { total, entry in
            guard let after = entry.availableAfter else { return total }
            return total + max(after - entry.availableBefore, 0)
        }
        return Card {
            HStack(spacing: 36) {
                Metric(title: "Moved to the Trash", value: Fmt.bytes(moved))
                Metric(title: "Clean-ups", value: Fmt.count(cleanups))
                Metric(title: "Space gained after emptying", value: Fmt.bytes(gained))
                Spacer()
            }
        }
    }
}

struct HistoryRow: View {
    let entry: HistoryEntry

    var body: some View {
        Card(padding: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: entry.itemCount > 0 ? "sparkles" : "trash")
                    .font(.title3)
                    .foregroundStyle(Theme.color(.safe))
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 4) {
                    Text(headline).font(.headline)
                    Text("\(Fmt.dateTime(entry.date)) · \(Fmt.relative(entry.date))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !entry.titles.isEmpty {
                        Text(titles)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    if let after = entry.availableAfter {
                        Text(Fmt.signedBytes(after - entry.availableBefore))
                            .font(.headline)
                            .foregroundStyle(Theme.color(.safe))
                            .monospacedDigit()
                        Text("\(Fmt.bytes(entry.availableBefore)) → \(Fmt.bytes(after)) available")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    } else if entry.itemCount > 0 {
                        Text("In the Trash").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var headline: String {
        if entry.itemCount == 0 { return "Emptied the Trash" }
        let base = "Moved \(Fmt.items(entry.itemCount, "item")) · \(Fmt.bytes(entry.bytesMoved))"
        return entry.emptiedTrash ? base + " · Trash emptied" : base
    }

    private var titles: String {
        let shown = entry.titles.joined(separator: ", ")
        let more = entry.itemCount - entry.titles.count
        return more > 0 ? "\(shown) and \(Fmt.count(more)) more" : shown
    }
}
