import SwiftUI

struct CleanupView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmTrash = false

    var body: some View {
        if model.isScanning {
            ScanningPlaceholder()
        } else if model.root == nil {
            NeedsScanView(title: "No suggestions yet",
                          message: "Scan your home folder and mac-a-room will list caches, leftovers and big downloads you can remove.")
        } else {
            VStack(spacing: 0) {
                ScrollView {
                    list
                        .padding(24)
                        .frame(maxWidth: 1000)
                        .frame(maxWidth: .infinity)
                }
                Divider()
                bottomBar
            }
            .confirmationDialog(confirmTitle, isPresented: $confirmTrash, titleVisibility: .visible) {
                Button("Move to Trash", role: .destructive) { model.moveSelectionToTrash() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(confirmMessage)
            }
        }
    }

    private var safeGroups: [CleanupGroup] { model.groups.filter { !$0.isManual && $0.category == .safe } }
    private var reviewGroups: [CleanupGroup] { model.groups.filter { !$0.isManual && $0.category != .safe } }
    private var manualGroup: CleanupGroup? { model.groups.first { $0.isManual } }

    private var list: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Pick what to remove").font(.system(size: 22, weight: .bold))
                Text("Ticked items go to the Trash, so you can put them back. The space comes back when you empty the Trash.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if safeGroups.isEmpty && reviewGroups.isEmpty && manualGroup == nil {
                Card {
                    Label("Nothing to suggest", systemImage: "checkmark.seal").font(.headline)
                    Text("mac-a-room didn't find caches or leftovers worth removing. Open the map to look for big things yourself, then right-click to add them here.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open the Map") { model.section = .explore }
                }
            }

            if !safeGroups.isEmpty {
                CleanupSection(category: .safe, title: Category.safe.title,
                               subtitle: "Apps and macOS rebuild these on their own when they need them.",
                               groups: safeGroups)
            }
            if !reviewGroups.isEmpty {
                CleanupSection(category: .review, title: Category.review.title,
                               subtitle: "Big items only you can judge. Have a look before you tick them.",
                               groups: reviewGroups)
            }
            if let manualGroup {
                CleanupSection(category: nil, title: "Added by you",
                               subtitle: "Things you picked on the map.",
                               groups: [manualGroup])
            }
            TrashCard()
        }
    }

    private var bottomBar: some View {
        let count = model.selectedCount
        let bytes = model.selectedItems.reduce(Int64(0)) { $0 + $1.size }
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(count == 0 ? "Nothing selected" : "\(Fmt.items(count, "item")) selected · \(Fmt.bytes(bytes))")
                    .font(.headline)
                    .monospacedDigit()
                Text(count == 0 ? "Tick the things you want to remove." : "Goes to the Trash. You can put it back until you empty the Trash.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.isTrashing {
                ProgressView().controlSize(.small)
                Text("Moving to the Trash…").foregroundStyle(.secondary)
            } else {
                Button("Clear") { model.deselectAll() }
                    .disabled(count == 0)
                Button("Select All Safe") { model.setAll(.safe, selected: true) }
                    .disabled(safeGroups.isEmpty || model.isAllSelected(.safe))
                Button {
                    confirmTrash = true
                } label: {
                    Label("Move to Trash…", systemImage: "trash").padding(.horizontal, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(count == 0)
                .keyboardShortcut(.delete, modifiers: .command)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private var confirmTitle: String {
        "Move \(Fmt.items(model.selectedCount, "item")) to the Trash?"
    }

    private var confirmMessage: String {
        let items = model.selectedItems
        let bytes = items.reduce(Int64(0)) { $0 + $1.size }
        var text = "This moves \(Fmt.bytes(bytes)) to the Trash. You can put everything back from the Trash until you empty it."
        let review = items.filter { $0.category != .safe }.count
        if review > 0 {
            text += " \(Fmt.items(review, "item")) \(review == 1 ? "is" : "are") marked Review first, so make sure you don't need \(review == 1 ? "it" : "them")."
        }
        let running = model.appNames(for: model.runningAppIDs(for: items))
        if !running.isEmpty {
            text += " Quit \(ListFormatter.localizedString(byJoining: running)) first for the best result."
        }
        return text
    }
}

struct CleanupSection: View {
    @EnvironmentObject private var model: AppModel
    let category: Category?
    let title: String
    let subtitle: String
    let groups: [CleanupGroup]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let category {
                    CategoryDot(category: category, size: 11)
                } else {
                    Image(systemName: "hand.point.up.left").foregroundStyle(.secondary)
                }
                Text(title).font(.title3.weight(.semibold))
                Text(Fmt.bytes(groups.reduce(0) { $0 + $1.totalSize }))
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                if let category {
                    let all = model.isAllSelected(category)
                    Button(all ? "Deselect All" : "Select All") { model.setAll(category, selected: !all) }
                        .buttonStyle(.link)
                }
            }
            Text(subtitle).font(.callout).foregroundStyle(.secondary)
            VStack(spacing: 10) {
                ForEach(groups) { group in
                    GroupCard(group: group)
                }
            }
        }
    }
}

struct GroupCard: View {
    @EnvironmentObject private var model: AppModel
    let group: CleanupGroup
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                TriStateCheckbox(state: group.selectionState) { model.toggleGroup(group.id) }
                    .padding(.top, 6)
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.color(group.category).opacity(0.16))
                    Image(systemName: group.icon)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.color(group.category))
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(group.title).font(.headline)
                        if group.items.count > 1 {
                            Text(Fmt.items(group.items.count, "item"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if group.selectionState == .mixed {
                            Text("\(Fmt.bytes(group.selectedSize)) of")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Text(Fmt.bytes(group.totalSize)).font(.headline).monospacedDigit()
                    }
                    Text(group.reason)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: "arrow.uturn.backward")
                        Text(group.consequence).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    if let tip = group.tip {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Image(systemName: "lightbulb")
                            Text(tip).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    RunningAppsNote(items: group.items)
                    if group.items.count > 1 {
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                                    .font(.caption.weight(.semibold))
                                Text(expanded ? "Hide items" : summary)
                                    .lineLimit(1)
                            }
                            .font(.callout)
                            .foregroundColor(.accentColor)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                    }
                }
            }
            .padding(14)

            if group.items.count == 1 || expanded {
                Divider().padding(.leading, 60)
                VStack(spacing: 0) {
                    ForEach(group.items) { item in
                        ItemRow(item: item, groupID: group.id)
                    }
                }
                .padding(.vertical, 5)
                .padding(.leading, 46)
            }
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(group.selectionState == .off ? Color(nsColor: .separatorColor) : Color.accentColor.opacity(0.55),
                          lineWidth: 1))
    }

    private var summary: String {
        let names = group.items.prefix(3).map(\.title)
        let rest = group.items.count - names.count
        let joined = names.joined(separator: ", ")
        return rest > 0 ? "Show all: \(joined) and \(Fmt.count(rest)) more" : "Show all: \(joined)"
    }
}

struct RunningAppsNote: View {
    @EnvironmentObject private var model: AppModel
    let items: [CleanupItem]

    var body: some View {
        let ids = model.runningAppIDs(for: items)
        if !ids.isEmpty {
            let names = model.appNames(for: ids)
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.color(.review))
                Text("\(ListFormatter.localizedString(byJoining: names)) \(names.count == 1 ? "is" : "are") open. Quit first so nothing is in use.")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                Button(names.count == 1 ? "Quit \(names[0])" : "Quit Apps") { model.quitApps(ids) }
                    .controlSize(.small)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.color(.review).opacity(0.1)))
        }
    }
}

struct ItemRow: View {
    @EnvironmentObject private var model: AppModel
    let item: CleanupItem
    let groupID: String

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { item.selected }, set: { _ in model.toggleItem(item.id, in: groupID) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
            FileIcon(path: item.path, size: 20, isFolder: item.ref.node?.isContainer ?? true)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).lineLimit(1).truncationMode(.middle)
                PathLabel(path: item.path)
            }
            Spacer(minLength: 8)
            Text(Fmt.bytes(item.size)).monospacedDigit()
            Button {
                model.reveal(item.path)
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Reveal in Finder")
            Button {
                if let node = item.ref.node { model.show(node) }
            } label: {
                Image(systemName: "rectangle.split.3x3")
            }
            .buttonStyle(.borderless)
            .help("Show on the map")
            .disabled(item.ref.node == nil)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .contextMenu {
            Button("Reveal in Finder") { model.reveal(item.path) }
            if let node = item.ref.node {
                Button("Show on Map") { model.show(node) }
            }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.path, forType: .string)
            }
        }
    }
}

struct TrashCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmEmpty = false

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "trash")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Trash").font(.headline)
                    Text(description)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    EmptyTrashStatus()
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 8) {
                    Button("Empty Trash…") { confirmEmpty = true }
                        .disabled(model.emptyState == .running || model.isDemo)
                    Button("Open Trash") { model.openTrash() }
                        .buttonStyle(.link)
                }
            }
        }
        .confirmationDialog("Empty the Trash?", isPresented: $confirmEmpty, titleVisibility: .visible) {
            Button("Empty Trash", role: .destructive) { model.emptyTrash() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everything in the Trash is erased for good, including things you put there before. This can't be undone.")
        }
    }

    private var description: String {
        let base = "Things in the Trash still use space until you empty it."
        guard let trash = model.trashBytes else {
            return base + " mac-a-room can't see inside the Trash without Full Disk Access, but emptying it still works."
        }
        if trash.bytes == 0 { return "The Trash is empty." }
        return base + (trash.exact ? " It holds about \(Fmt.bytes(trash.bytes))." : " It holds at least \(Fmt.bytes(trash.bytes)).")
    }
}

/// What happened the last time mac-a-room emptied the Trash.
struct EmptyTrashStatus: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        switch model.emptyState {
        case .idle:
            EmptyView()
        case .running:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Emptying the Trash…").font(.callout)
            }
        case .finished(let before, let after):
            Label("Emptied. Available space: \(Fmt.bytes(before)) → \(Fmt.bytes(after)) (\(Fmt.signedBytes(after - before)))",
                  systemImage: "checkmark.circle.fill")
                .font(.callout.weight(.medium))
                .foregroundStyle(Theme.color(.safe))
        case .notAllowed:
            VStack(alignment: .leading, spacing: 6) {
                Label("macOS didn't let mac-a-room ask Finder to empty the Trash.", systemImage: "hand.raised.fill")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Theme.color(.review))
                Text("Turn on Finder for mac-a-room in System Settings › Privacy & Security › Automation, or empty the Trash from the Dock.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("Open Automation Settings") { Permissions.openAutomationSettings() }
                    Button("Open Trash") { model.openTrash() }
                }
                .controlSize(.small)
            }
        case .failed(let message):
            Label("Couldn't empty the Trash: \(message)", systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(Theme.color(.review))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
