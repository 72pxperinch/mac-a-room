import SwiftUI
import AppKit

enum AppSection: String, Hashable, CaseIterable {
    case overview
    case explore
    case cleanup
    case history

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .explore: return "Explore"
        case .cleanup: return "Clean Up"
        case .history: return "History"
        }
    }

    var icon: String {
        switch self {
        case .overview: return "internaldrive"
        case .explore: return "rectangle.split.3x3"
        case .cleanup: return "sparkles"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

enum ScanPhase: Equatable {
    case idle
    case scanning
    case ready
    case failed(String)
}

enum EmptyTrashState: Equatable {
    case idle
    case running
    case finished(before: Int64, after: Int64)
    case notAllowed
    case failed(String)
}

struct TrashSession: Identifiable {
    let id = UUID()
    let date: Date
    let outcomes: [TrashOutcome]
    let availableBefore: Int64
    let historyID: UUID?

    var moved: [TrashOutcome] { outcomes.filter(\.succeeded) }
    var failures: [TrashOutcome] { outcomes.filter { !$0.succeeded } }
    var movedBytes: Int64 { moved.reduce(0) { $0 + $1.size } }
}

struct ScanPayload {
    let result: ScanResult
    let groups: [CleanupGroup]
    let folders: [FileNode]
    let files: [FileNode]
}

/// The app's state. Everything here runs on the main thread; scanning and
/// moving to the Trash happen in the background and report back.
@MainActor
final class AppModel: ObservableObject {
    @Published var section: AppSection? = .overview
    @Published private(set) var phase: ScanPhase = .idle
    @Published private(set) var progress = ScanProgress()
    @Published private(set) var volume: VolumeStatus?
    @Published private(set) var baseline: VolumeStatus?
    @Published private(set) var root: FileNode?
    @Published private(set) var scannedPath = NSHomeDirectory()
    @Published private(set) var skipped: [SkippedFolder] = []
    @Published private(set) var scanDuration: TimeInterval = 0
    @Published private(set) var treeVersion = 0
    @Published var focus: FileNode?
    @Published var selection: FileNode?
    @Published var groups: [CleanupGroup] = []
    @Published private(set) var largestFolders: [FileNode] = []
    @Published private(set) var largestFiles: [FileNode] = []
    @Published private(set) var history: [HistoryEntry] = []
    @Published private(set) var hasFullDiskAccess = false
    @Published private(set) var runningBundleIDs: Set<String> = []
    @Published private(set) var isTrashing = false
    @Published private(set) var trashSession: TrashSession?
    @Published private(set) var emptyState: EmptyTrashState = .idle
    /// Bytes mac-a-room moved to the Trash since the last scan.
    @Published private(set) var trashAddedBytes: Int64 = 0
    @Published var showResults = false
    @Published var notice: String?

    /// Demo mode (used to render screenshots) never touches the file system.
    let isDemo: Bool

    private var scanner: DiskScanner?
    private var progressTask: Task<Void, Never>?
    private var clockTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    init(demo: Bool = false) {
        isDemo = demo
        guard !demo else { return }
        history = HistoryStore.load()
        hasFullDiskAccess = Permissions.hasFullDiskAccess()
        volume = VolumeStatus.current()
        startClock()
        observeSystem()
    }

    // MARK: - Derived values

    var isScanning: Bool { phase == .scanning }
    var selectedItems: [CleanupItem] { CleanupPlanner.effectiveSelection(groups) }
    var selectedCount: Int { selectedItems.count }

    var scannedOnStartupDisk: Bool { !scannedPath.hasPrefix("/Volumes/") }

    var trashNode: FileNode? { root?.descendant(atPath: NSHomeDirectory() + "/.Trash") }

    func suggestedBytes(_ category: Category) -> Int64 {
        groups.filter { !$0.isManual && $0.category == category }.reduce(0) { $0 + $1.totalSize }
    }

    func suggestionCount(_ category: Category) -> Int {
        groups.filter { !$0.isManual && $0.category == category }.reduce(0) { $0 + $1.items.count }
    }

    /// What mac-a-room knows about the size of the Trash, or nil if it can't see inside.
    var trashBytes: (bytes: Int64, exact: Bool)? {
        if let node = trashNode, !node.flags.contains(.unreadable) {
            return (node.size + trashAddedBytes, true)
        }
        return trashAddedBytes > 0 ? (trashAddedBytes, false) : nil
    }

    // MARK: - Background refresh

    private func startClock() {
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                self?.refreshVolume()
            }
        }
    }

    private func observeSystem() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshRunningApps() }
            })
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.hasFullDiskAccess = Permissions.hasFullDiskAccess()
                    self.refreshVolume()
                    self.refreshRunningApps()
                }
            })
        refreshRunningApps()
    }

    func refreshVolume() {
        guard !isDemo else { return }
        Task {
            let status = await Task.detached(priority: .utility) { VolumeStatus.current() }.value
            if let status { self.volume = status }
        }
    }

    func refreshRunningApps() {
        guard !isDemo else { return }
        runningBundleIDs = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })
    }

    // MARK: - Scanning

    func startScan(path: String? = nil) {
        guard !isScanning, !isTrashing, !isDemo else { return }
        let target = path ?? NSHomeDirectory()
        scannedPath = target
        phase = .scanning
        progress = ScanProgress()
        notice = nil
        hasFullDiskAccess = Permissions.hasFullDiskAccess()
        baseline = VolumeStatus.current()
        if let baseline { volume = baseline }

        let scanner = DiskScanner(rootPath: target)
        self.scanner = scanner
        progressTask?.cancel()
        progressTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard let self, let current = self.scanner else { return }
                self.progress = current.snapshot()
            }
        }

        let home = NSHomeDirectory()
        let thread = Thread { [weak self] in
            let payload = AppModel.analyze(scanner.run(), home: home)
            Task { @MainActor in self?.finishScan(payload) }
        }
        thread.name = "mac-a-room scan"
        thread.stackSize = 16 << 20
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    nonisolated static func analyze(_ result: ScanResult, home: String) -> ScanPayload {
        guard !result.cancelled else { return ScanPayload(result: result, groups: [], folders: [], files: []) }
        AppInventory.shared.loadIfNeeded()
        let groups = Classifier(home: home).classify(root: result.root)
        return ScanPayload(result: result, groups: groups,
                           folders: Insights.largestFolders(in: result.root),
                           files: Insights.largestFiles(in: result.root))
    }

    func cancelScan() {
        scanner?.cancel()
    }

    private func finishScan(_ payload: ScanPayload) {
        progressTask?.cancel()
        progressTask = nil
        scanner = nil
        let result = payload.result
        if result.cancelled {
            phase = root == nil ? .idle : .ready
            if let root { scannedPath = root.path }
            return
        }
        if result.root.flags.contains(.unreadable) {
            phase = .failed("mac-a-room couldn't open \(Fmt.tilde(result.rootPath)). Check that it still exists and that mac-a-room is allowed to read it.")
            return
        }
        apply(payload)
    }

    func apply(_ payload: ScanPayload) {
        let result = payload.result
        root = result.root
        scannedPath = result.rootPath
        focus = result.root
        selection = nil
        skipped = result.skipped.filter(\.isPermissionProblem)
        scanDuration = result.duration
        progress = ScanProgress(files: result.fileCount, folders: result.folderCount, bytes: result.root.size,
                                currentPath: "", elapsed: result.duration)
        groups = payload.groups
        largestFolders = payload.folders
        largestFiles = payload.files
        trashSession = nil
        emptyState = .idle
        trashAddedBytes = 0
        treeVersion += 1
        phase = .ready
        refreshVolume()
        refreshRunningApps()
    }

    func chooseFolderAndScan() {
        guard !isScanning, !isDemo else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Scan"
        panel.message = "Choose a folder or disk for mac-a-room to measure."
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        if panel.runModal() == .OK, let url = panel.url {
            section = .overview
            startScan(path: url.path)
        }
    }

    // MARK: - Navigation

    /// Opens the map at the folder that contains `node` and selects it.
    func show(_ node: FileNode) {
        focus = node.parent ?? node
        selection = node
        section = .explore
    }

    func zoom(into node: FileNode) {
        guard node.hasVisibleChildren else {
            selection = node
            return
        }
        focus = node
        selection = nil
    }

    func zoomOut() {
        guard let current = focus, let parent = current.parent else { return }
        focus = parent
        selection = current
    }

    func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func openTrash() {
        NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/.Trash", isDirectory: true))
    }

    // MARK: - The clean up list

    func toggleGroup(_ id: String) {
        guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
        let newValue = groups[index].selectionState != .on
        for item in groups[index].items.indices { groups[index].items[item].selected = newValue }
    }

    func toggleItem(_ itemID: String, in groupID: String) {
        guard let group = groups.firstIndex(where: { $0.id == groupID }),
              let item = groups[group].items.firstIndex(where: { $0.id == itemID }) else { return }
        groups[group].items[item].selected.toggle()
    }

    func setAll(_ category: Category, selected: Bool) {
        for group in groups.indices where groups[group].category == category && !groups[group].isManual {
            for item in groups[group].items.indices { groups[group].items[item].selected = selected }
        }
    }

    func isAllSelected(_ category: Category) -> Bool {
        let matching = groups.filter { $0.category == category && !$0.isManual }
        return !matching.isEmpty && matching.allSatisfy { $0.selectionState == .on }
    }

    func deselectAll() {
        for group in groups.indices {
            for item in groups[group].items.indices { groups[group].items[item].selected = false }
        }
    }

    func cleanupStatus(for node: FileNode) -> (canAdd: Bool, reason: String?) {
        if node.isAggregate { return (false, "This block groups many small items. Pick something specific instead.") }
        if node.isRoot { return (false, "This is the folder you scanned. Pick items inside it instead.") }
        if SafetyGuard.isProtected(node.path) { return (false, "mac-a-room protects this folder. Pick items inside it instead.") }
        return (true, nil)
    }

    func isSelected(_ node: FileNode) -> Bool {
        let path = node.path
        return groups.contains { group in group.items.contains { $0.path == path && $0.selected } }
    }

    func addToCleanup(_ node: FileNode) {
        guard cleanupStatus(for: node).canAdd else { return }
        let path = node.path
        for group in groups.indices {
            if let item = groups[group].items.firstIndex(where: { $0.path == path }) {
                groups[group].items[item].selected = true
                return
            }
        }
        let item = CleanupItem(path: path, title: Fmt.displayName(node), size: node.size, category: node.category,
                               bundleIDs: [], ref: NodeRef(node), selected: true)
        if let manual = groups.firstIndex(where: { $0.isManual }) {
            groups[manual].items.insert(item, at: 0)
        } else {
            groups.append(.manual(items: [item]))
        }
    }

    func removeFromCleanup(_ node: FileNode) {
        let path = node.path
        for group in groups.indices {
            for item in groups[group].items.indices where groups[group].items[item].path == path {
                groups[group].items[item].selected = false
            }
        }
        if let manual = groups.firstIndex(where: { $0.isManual }) {
            groups[manual].items.removeAll { $0.path == path }
            if groups[manual].items.isEmpty { groups.remove(at: manual) }
        }
    }

    // MARK: - Running apps

    func runningAppIDs(for items: [CleanupItem]) -> [String] {
        let ids = Set(items.flatMap(\.bundleIDs)).intersection(runningBundleIDs)
        return ids.sorted()
    }

    func appNames(for bundleIDs: [String]) -> [String] {
        let wanted = Set(bundleIDs)
        var names: [String: String] = [:]
        for app in NSWorkspace.shared.runningApplications {
            guard let id = app.bundleIdentifier?.lowercased(), wanted.contains(id), let name = app.localizedName else { continue }
            names[id] = name
        }
        for id in wanted where names[id] == nil {
            names[id] = AppInventory.shared.friendlyName(for: id)
        }
        return Array(Set(names.values)).sorted()
    }

    func quitApps(_ bundleIDs: [String]) {
        guard !isDemo else { return }
        let protected: Set<String> = ["com.apple.finder", Bundle.main.bundleIdentifier?.lowercased() ?? ""]
        for app in NSWorkspace.shared.runningApplications {
            guard let id = app.bundleIdentifier?.lowercased(), bundleIDs.contains(id), !protected.contains(id) else { continue }
            app.terminate()
        }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            self?.refreshRunningApps()
        }
    }

    // MARK: - Moving to the Trash

    func moveSelectionToTrash() {
        let items = selectedItems
        guard !items.isEmpty, !isTrashing, !isScanning, !isDemo else { return }
        isTrashing = true
        emptyState = .idle
        let before = VolumeStatus.current()?.available ?? volume?.available ?? 0
        let work = items.map { (path: $0.path, title: $0.title, size: $0.size) }
        Task {
            let outcomes = await Task.detached(priority: .userInitiated) { TrashService.moveToTrash(work) }.value
            self.finishTrash(outcomes, items: items, availableBefore: before)
        }
    }

    private func finishTrash(_ outcomes: [TrashOutcome], items: [CleanupItem], availableBefore: Int64) {
        isTrashing = false
        let movedPaths = Set(outcomes.filter(\.succeeded).map(\.path))

        if let root {
            for item in items where movedPaths.contains(item.path) {
                guard let node = item.ref.node ?? root.descendant(atPath: item.path),
                      node.topmostAncestor === root, let parent = node.parent else { continue }
                parent.removeChild(node)
            }
            largestFolders = Insights.largestFolders(in: root)
            largestFiles = Insights.largestFiles(in: root)
        }
        for group in groups.indices.reversed() {
            groups[group].items.removeAll { movedPaths.contains($0.path) || CleanupPlanner.hasAncestor(of: $0.path, in: movedPaths) }
            if groups[group].items.isEmpty {
                groups.remove(at: group)
                continue
            }
            // A folder that lost something inside it is smaller now.
            for index in groups[group].items.indices {
                let item = groups[group].items[index]
                guard let node = item.ref.node, node.size < item.size, node.topmostAncestor === root else { continue }
                groups[group].items[index] = CleanupItem(path: item.path, title: item.title, size: node.size,
                                                         category: item.category, bundleIDs: item.bundleIDs,
                                                         ref: item.ref, selected: item.selected)
            }
        }
        if let current = focus, current.topmostAncestor !== root { focus = root }
        if let current = selection, current.topmostAncestor !== root { selection = nil }
        treeVersion += 1

        let moved = outcomes.filter(\.succeeded)
        trashAddedBytes += moved.reduce(0) { $0 + $1.size }
        var historyID: UUID?
        if !moved.isEmpty {
            let entry = HistoryEntry(id: UUID(), date: Date(), itemCount: moved.count,
                                     bytesMoved: moved.reduce(0) { $0 + $1.size },
                                     availableBefore: availableBefore, availableAfter: nil,
                                     emptiedTrash: false, titles: Array(moved.prefix(6).map(\.title)))
            history.insert(entry, at: 0)
            HistoryStore.save(history)
            historyID = entry.id
        }
        trashSession = TrashSession(date: Date(), outcomes: outcomes, availableBefore: availableBefore, historyID: historyID)
        showResults = true
        refreshVolume()
    }

    var canUndo: Bool {
        guard let session = trashSession, !session.moved.isEmpty else { return false }
        if case .finished = emptyState { return false }
        return emptyState != .running
    }

    func undoLastTrash() {
        guard !isDemo, canUndo, let session = trashSession else { return }
        let moved = session.moved
        Task {
            let result = await Task.detached(priority: .userInitiated) { TrashService.restore(moved) }.value
            showResults = false
            trashSession = nil
            trashAddedBytes = 0
            if let id = session.historyID {
                history.removeAll { $0.id == id }
                HistoryStore.save(history)
            }
            if result.failed == 0 {
                notice = "Put back \(Fmt.items(result.restored, "item")). mac-a-room is scanning again to refresh the map."
            } else {
                notice = "Put back \(Fmt.items(result.restored, "item")). \(Fmt.items(result.failed, "item")) couldn't be put back. Open the Trash in Finder, select them and choose File › Put Back."
            }
            section = .overview
            startScan(path: scannedPath)
        }
    }

    // MARK: - Emptying the Trash

    func emptyTrash() {
        guard !isDemo, emptyState != .running else { return }
        emptyState = .running
        let before = trashSession?.availableBefore ?? VolumeStatus.current()?.available ?? volume?.available ?? 0
        TrashService.emptyTrash { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                switch result {
                case .success:
                    await self.measureAfterEmptying(before: before)
                case .notAllowed:
                    self.emptyState = .notAllowed
                case .failed(let message):
                    self.emptyState = .failed(message)
                }
            }
        }
    }

    private func measureAfterEmptying(before: Int64) async {
        var after = before
        for _ in 0..<6 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if let status = VolumeStatus.current() {
                volume = status
                after = max(after, status.available)
            }
        }
        emptyState = .finished(before: before, after: after)
        trashAddedBytes = 0
        if let trash = trashNode, !trash.children.isEmpty {
            trash.removeAllChildren()
            treeVersion += 1
        }
        if let id = trashSession?.historyID, let index = history.firstIndex(where: { $0.id == id }) {
            history[index].availableAfter = after
            history[index].emptiedTrash = true
        } else {
            history.insert(HistoryEntry(id: UUID(), date: Date(), itemCount: 0, bytesMoved: 0,
                                        availableBefore: before, availableAfter: after,
                                        emptiedTrash: true, titles: []), at: 0)
        }
        HistoryStore.save(history)
    }

    func clearHistory() {
        history = []
        if !isDemo { HistoryStore.save(history) }
    }
}

/// The scanner guards its own state with a lock, so it can be shared with the scan thread.
extension DiskScanner: @unchecked Sendable {}

#if SNAPSHOTS
extension AppModel {
    func debugSetVolume(_ status: VolumeStatus) {
        volume = status
        baseline = status
    }

    func debugSetScanning(_ value: ScanProgress) {
        phase = .scanning
        progress = value
        scannedPath = NSHomeDirectory()
    }

    func debugSetHistory(_ entries: [HistoryEntry]) { history = entries }
    func debugSetTrashSession(_ session: TrashSession?) { trashSession = session }
    func debugSetEmptyState(_ state: EmptyTrashState) { emptyState = state }
    func debugSetFullDiskAccess(_ value: Bool) { hasFullDiskAccess = value }
    func debugSetRunning(_ ids: Set<String>) { runningBundleIDs = ids }
}
#endif
