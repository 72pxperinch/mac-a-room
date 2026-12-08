import SwiftUI

/// Shown right after items are moved to the Trash.
struct ResultsSheet: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmEmpty = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let session = model.trashSession {
                header(session)
                if !session.failures.isEmpty {
                    failures(session.failures)
                }
                if !session.moved.isEmpty {
                    emptyPanel(session)
                }
            }
            HStack {
                if model.canUndo {
                    Button("Put Everything Back") { model.undoLastTrash() }
                        .help("Move the items back to where they were")
                }
                Spacer()
                Button("Done") { model.showResults = false }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 540)
        .confirmationDialog("Empty the Trash?", isPresented: $confirmEmpty, titleVisibility: .visible) {
            Button("Empty Trash", role: .destructive) { model.emptyTrash() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everything in the Trash is erased for good, including things that were already there. This can't be undone.")
        }
    }

    @ViewBuilder
    private func header(_ session: TrashSession) -> some View {
        let moved = session.moved
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: moved.isEmpty ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 40))
                .foregroundStyle(moved.isEmpty ? Theme.color(.review) : Theme.color(.safe))
            VStack(alignment: .leading, spacing: 4) {
                Text(moved.isEmpty ? "Nothing was moved" : "Moved \(Fmt.items(moved.count, "item")) to the Trash")
                    .font(.title2.weight(.bold))
                Text(subtitle(session))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func subtitle(_ session: TrashSession) -> String {
        if session.moved.isEmpty { return "macOS didn't allow mac-a-room to move these items. Details are below." }
        if case .finished = model.emptyState {
            return "\(Fmt.bytes(session.movedBytes)) went to the Trash, and the Trash has been emptied."
        }
        return "\(Fmt.bytes(session.movedBytes)) is waiting in the Trash. Empty it to get the space back."
    }

    private func failures(_ items: [TrashOutcome]) -> some View {
        let rows = VStack(alignment: .leading, spacing: 8) {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).fontWeight(.medium)
                    Text(item.error ?? "Unknown problem").font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(Fmt.items(items.count, "item")) couldn't be moved")
                .font(.headline)
            if items.count > 4 {
                ScrollView { rows }.frame(height: 150)
            } else {
                rows
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.color(.review).opacity(0.1)))
    }

    @ViewBuilder
    private func emptyPanel(_ session: TrashSession) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            switch model.emptyState {
            case .idle:
                Text("Empty the Trash now?").font(.headline)
                Text("This erases everything in the Trash for good, including things that were there before. If you're not sure yet, you can do it later from the Dock.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    confirmEmpty = true
                } label: {
                    Label("Empty Trash…", systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isDemo)
            case .running:
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Emptying the Trash and measuring the space…")
                }
            case .finished(let before, let after):
                Label("The Trash is empty", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(Theme.color(.safe))
                HStack(spacing: 24) {
                    Metric(title: "Available before", value: Fmt.bytes(before))
                    Metric(title: "Available now", value: Fmt.bytes(after))
                    Metric(title: "Gained", value: Fmt.signedBytes(after - before))
                }
                if after - before < session.movedBytes / 2 {
                    Text("macOS can take a minute to report the new free space, and Time Machine may keep a temporary copy for a while. That space is released automatically when it's needed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .notAllowed:
                EmptyTrashStatus()
            case .failed:
                EmptyTrashStatus()
                Button("Open Trash") { model.openTrash() }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color(nsColor: .separatorColor)))
    }
}
