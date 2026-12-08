import SwiftUI

struct OverviewView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let notice = model.notice {
                    NoticeBanner(text: notice) { model.notice = nil }
                }
                DiskCard()
                switch model.phase {
                case .idle:
                    WelcomeCard()
                case .scanning:
                    ScanningCard()
                case .failed(let message):
                    FailedCard(message: message)
                case .ready:
                    if model.root != nil {
                        FindingsCard()
                        if !model.skipped.isEmpty { PermissionCard() }
                        HStack(alignment: .top, spacing: 16) {
                            RankCard(title: "Largest folders", icon: "folder", nodes: model.largestFolders)
                            RankCard(title: "Largest files", icon: "doc", nodes: model.largestFiles)
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 1080)
            .frame(maxWidth: .infinity)
        }
    }
}

struct NoticeBanner: View {
    let text: String
    let close: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "info.circle.fill").foregroundStyle(Theme.scanned)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(action: close) { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("Dismiss")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.scanned.opacity(0.1)))
    }
}

// MARK: - Disk

struct DiskCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Card {
            if let volume = model.volume {
                HStack(alignment: .firstTextBaseline) {
                    Label(volume.name, systemImage: "internaldrive").font(.headline)
                    Spacer()
                    if case .finished(let before, let after) = model.emptyState, after > before {
                        Label("\(Fmt.bytes(after - before)) freed", systemImage: "checkmark.circle.fill")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Theme.color(.safe))
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Fmt.bytes(volume.available))
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("available of \(Fmt.bytes(volume.total))")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                StackedBar(segments: segments(volume), height: 18)
                HStack(spacing: 20) {
                    if let scanned = scannedBytes(volume), let root = model.root {
                        LegendItem(color: Theme.scanned, title: Fmt.displayName(root), value: Fmt.bytes(scanned))
                        LegendItem(color: Theme.otherUsed, title: "Everything else", value: Fmt.bytes(volume.used - scanned))
                    } else {
                        LegendItem(color: Theme.scanned, title: "Used", value: Fmt.bytes(volume.used))
                    }
                    LegendItem(color: Theme.track, title: "Available", value: Fmt.bytes(volume.available))
                    Spacer()
                }
                .font(.callout)
                if volume.purgeable > 1_000_000_000 {
                    Text("Available space includes \(Fmt.bytes(volume.purgeable)) that macOS frees by itself when it's needed, like iCloud copies and old system snapshots.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Label("mac-a-room couldn't read this disk's capacity.", systemImage: "internaldrive")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func scannedBytes(_ volume: VolumeStatus) -> Int64? {
        guard let root = model.root, model.scannedOnStartupDisk else { return nil }
        return min(root.size, volume.used)
    }

    private func segments(_ volume: VolumeStatus) -> [StackedBar.Segment] {
        if let scanned = scannedBytes(volume) {
            return [
                .init(value: Double(scanned), color: Theme.scanned),
                .init(value: Double(volume.used - scanned), color: Theme.otherUsed),
                .init(value: Double(volume.available), color: Theme.track)
            ]
        }
        return [
            .init(value: Double(volume.used), color: Theme.scanned),
            .init(value: Double(volume.available), color: Theme.track)
        ]
    }
}

// MARK: - Before and during a scan

struct WelcomeCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Card(padding: 28) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("See what's filling your Mac")
                        .font(.system(size: 26, weight: .bold))
                    Text("mac-a-room measures everything in your home folder, colours it by how safe it is to remove, and moves only what you pick to the Trash.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 10) {
                    CategoryLine(category: .safe, text: "Caches, logs and leftovers that apps rebuild on their own.")
                    CategoryLine(category: .review, text: "Big things only you can judge, like downloads, old backups and virtual machines.")
                    CategoryLine(category: .keep, text: "Your documents, photos and anything mac-a-room doesn't recognise.")
                }
                HStack(spacing: 12) {
                    Button {
                        model.startScan()
                    } label: {
                        Label("Scan Home Folder", systemImage: "magnifyingglass").padding(.horizontal, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    Button("Scan a Folder…") { model.chooseFolderAndScan() }
                        .controlSize(.large)
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    TipRow(icon: "hand.raised", text: "macOS may ask whether mac-a-room can see your Desktop, Documents, Downloads and data from other apps. Allow it so those folders are counted. mac-a-room only reads their sizes.")
                    TipRow(icon: "wifi.slash", text: "Everything happens on this Mac. mac-a-room never connects to the internet.")
                    TipRow(icon: "arrow.uturn.backward", text: "Nothing is deleted straight away. Items go to the Trash, so you can put them back.")
                }
            }
        }
    }
}

struct CategoryLine: View {
    let category: Category
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            CategoryDot(category: category, size: 10)
            Text(category.title).fontWeight(.semibold).frame(width: 118, alignment: .leading)
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ScanningCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Card(padding: 24) {
            HStack(spacing: 12) {
                ProgressView().controlSize(.small)
                Text("Scanning \(Fmt.place(model.scannedPath))…").font(.headline)
                Spacer()
                Button("Stop") { model.cancelScan() }
            }
            HStack(spacing: 36) {
                Metric(title: "Found so far", value: Fmt.bytes(model.progress.bytes))
                Metric(title: "Files", value: Fmt.count(model.progress.files))
                Metric(title: "Folders", value: Fmt.count(model.progress.folders))
                Metric(title: "Time", value: model.progress.elapsed < 1 ? "0 s" : Fmt.duration(model.progress.elapsed))
            }
            if !model.progress.currentPath.isEmpty {
                PathLabel(path: model.progress.currentPath)
            }
            Text("mac-a-room only reads sizes. Nothing changes on your Mac while it scans.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct FailedCard: View {
    @EnvironmentObject private var model: AppModel
    let message: String

    var body: some View {
        Card(tint: Theme.color(.review)) {
            Label("The scan didn't finish", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(Theme.color(.review))
            Text(message).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Try Again") { model.startScan(path: model.scannedPath) }
                Button("Scan Home Folder") { model.startScan() }
            }
        }
    }
}

/// Shown on screens that need results while a scan is running.
struct ScanningPlaceholder: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text("Scanning \(Fmt.place(model.scannedPath))…").font(.title3.weight(.semibold))
            Text("\(Fmt.bytes(model.progress.bytes)) in \(Fmt.items(model.progress.files, "file")) so far")
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Button("Stop") { model.cancelScan() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Results

struct FindingsCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let root = model.root {
            let safe = model.suggestedBytes(.safe)
            let review = model.suggestedBytes(.review)
            let rest = max(root.size - safe - review, 0)
            Card {
                HStack(alignment: .firstTextBaseline) {
                    Text("What's in \(Fmt.displayName(root))").font(.headline)
                    Spacer()
                    Text("\(Fmt.bytes(root.size)) in \(Fmt.items(root.fileCount, "file")) · scanned in \(Fmt.duration(model.scanDuration))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                StackedBar(segments: [
                    .init(value: Double(safe), color: Theme.color(.safe)),
                    .init(value: Double(review), color: Theme.color(.review)),
                    .init(value: Double(rest), color: Theme.color(.keep).opacity(0.45))
                ], height: 18)
                HStack(alignment: .top, spacing: 12) {
                    FindingTile(category: .safe, title: Category.safe.title, bytes: safe,
                                detail: suggestions(model.suggestionCount(.safe), fallback: "Nothing to clear right now."),
                                text: "Apps rebuild these on their own.")
                    FindingTile(category: .review, title: Category.review.title, bytes: review,
                                detail: suggestions(model.suggestionCount(.review), fallback: "Nothing big to review."),
                                text: "Worth a look. Only you can decide.")
                    FindingTile(category: .keep, title: "Everything else", bytes: rest,
                                detail: "Not suggested",
                                text: "Your files and things mac-a-room doesn't recognise.")
                }
                HStack(spacing: 10) {
                    Button {
                        model.section = .cleanup
                    } label: {
                        Label("Review Clean Up List", systemImage: "sparkles")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    Button {
                        model.focus = root
                        model.selection = nil
                        model.section = .explore
                    } label: {
                        Label("Open the Map", systemImage: "rectangle.split.3x3")
                    }
                    .controlSize(.large)
                }
                .padding(.top, 2)
            }
        }
    }

    private func suggestions(_ count: Int, fallback: String) -> String {
        count == 0 ? fallback : Fmt.items(count, "suggestion")
    }
}

struct FindingTile: View {
    let category: Category
    let title: String
    let bytes: Int64
    let detail: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                CategoryDot(category: category)
                Text(title).font(.subheadline.weight(.semibold))
            }
            Text(Fmt.bytes(bytes))
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text(detail).font(.caption.weight(.medium))
            Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.color(category).opacity(0.09)))
    }
}

struct PermissionCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var showList = false

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "lock.shield")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.headline)
                    Text(explanation)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        if !model.hasFullDiskAccess {
                            Button("Open Privacy Settings") { Permissions.openFullDiskAccessSettings() }
                        }
                        Button(showList ? "Hide Folders" : "Show Folders") { showList.toggle() }
                            .buttonStyle(.link)
                    }
                    if showList {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(model.skipped.prefix(40)) { folder in
                                PathLabel(path: folder.path)
                            }
                            if model.skipped.count > 40 {
                                Text("and \(Fmt.count(model.skipped.count - 40)) more")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private var title: String {
        let count = model.skipped.count
        if model.hasFullDiskAccess {
            return "mac-a-room couldn't read \(Fmt.items(count, "folder"))"
        }
        return count == 1 ? "1 folder is private to macOS" : "\(Fmt.count(count)) folders are private to macOS"
    }

    private var explanation: String {
        if model.hasFullDiskAccess {
            return "They may belong to another user or be in use by the system. Their sizes aren't included above."
        }
        return "Folders like Mail, Messages and Safari data are protected, so they aren't counted above. mac-a-room doesn't need them to clean up. To measure everything, turn on Full Disk Access for mac-a-room in System Settings, then scan again. It's optional."
    }
}

struct RankCard: View {
    let title: String
    let icon: String
    let nodes: [FileNode]

    var body: some View {
        Card(padding: 14) {
            Label(title, systemImage: icon).font(.headline).padding(.horizontal, 4)
            if nodes.isEmpty {
                Text("Nothing large found.").foregroundStyle(.secondary).padding(.horizontal, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(nodes.prefix(10))) { node in
                        RankRow(node: node, largest: nodes.first?.size ?? 1)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct RankRow: View {
    @EnvironmentObject private var model: AppModel
    let node: FileNode
    let largest: Int64
    @State private var hovering = false

    var body: some View {
        Button {
            model.show(node)
        } label: {
            HStack(spacing: 10) {
                FileIcon(path: node.path, size: 22, isFolder: node.isContainer)
                VStack(alignment: .leading, spacing: 1) {
                    Text(node.name).lineLimit(1).truncationMode(.middle)
                    PathLabel(path: node.parent?.path ?? node.path)
                }
                Spacer(minLength: 8)
                SizeBar(fraction: Double(node.size) / Double(max(largest, 1)), color: Theme.color(node.category), width: 54)
                Text(Fmt.bytes(node.size))
                    .monospacedDigit()
                    .frame(width: 70, alignment: .trailing)
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(hovering ? Color.primary.opacity(0.06) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu { NodeMenu(node: node, model: model) }
        .help("\(node.category.title) · click to show on the map")
    }
}
