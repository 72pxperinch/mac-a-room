#if SNAPSHOTS
import SwiftUI
import AppKit

/// Renders every screen with demo data to PNG files, then quits.
/// Only built into the development snapshot build, never into the shipped app.
@MainActor
enum SnapshotRunner {
    static func run(outputDirectory: String) {
        NSApplication.shared.setActivationPolicy(.accessory)
        IconCache.shared.offline = true
        try? FileManager.default.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)

        let sample = DemoData.make()
        let size = CGSize(width: 1240, height: 820)

        func model() -> AppModel {
            let model = AppModel(demo: true)
            model.apply(sample.payload)
            model.debugSetVolume(sample.volume)
            model.debugSetHistory(sample.history)
            model.debugSetRunning(["com.tinyspeck.slackmacgap"])
            return model
        }

        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            let state = model()
            state.setAll(.safe, selected: true)
            for section in AppSection.allCases {
                state.section = section
                if section == .explore, let root = state.root {
                    state.focus = root
                    state.selection = root.descendant(atPath: NSHomeDirectory() + "/Library/Developer/Xcode/DerivedData")
                }
                render(ContentView().environmentObject(state), size: size, dark: dark,
                       to: "\(outputDirectory)/\(section.rawValue)-\(suffix).png")
            }
            if let library = state.root?.descendant(atPath: NSHomeDirectory() + "/Library") {
                state.section = .explore
                state.focus = library
                state.selection = library.descendant(atPath: NSHomeDirectory() + "/Library/Application Support/MobileSync/Backup/00008110-001A2B3C4D5E801E")
                render(ContentView().environmentObject(state), size: size, dark: dark,
                       to: "\(outputDirectory)/explore-library-\(suffix).png")
            }
        }

        let welcome = AppModel(demo: true)
        welcome.debugSetVolume(sample.volume)
        render(ContentView().environmentObject(welcome), size: size, dark: false, to: "\(outputDirectory)/welcome-light.png")

        let scanning = AppModel(demo: true)
        scanning.debugSetVolume(sample.volume)
        scanning.debugSetScanning(ScanProgress(files: 412_331, folders: 61_204, bytes: 182_400_000_000,
                                               currentPath: NSHomeDirectory() + "/Library/Developer/Xcode/DerivedData/Weather-gbxqzvkmdhaxfo/Build",
                                               elapsed: 7.4))
        render(ContentView().environmentObject(scanning), size: size, dark: false, to: "\(outputDirectory)/scanning-light.png")

        let results = model()
        let moved = results.selectedItems.isEmpty ? Array(results.groups.flatMap(\.items).prefix(8)) : results.selectedItems
        let outcomes = moved.map { TrashOutcome(path: $0.path, title: $0.title, size: $0.size, trashedURL: nil, error: nil) }
            + [TrashOutcome(path: "/x", title: "Slack cache", size: 1, trashedURL: nil, error: "Slack is using this. Quit Slack and try again.")]
        results.debugSetTrashSession(TrashSession(date: Date(), outcomes: outcomes, availableBefore: 186_400_000_000, historyID: nil))
        for (name, state) in [("idle", EmptyTrashState.idle), ("finished", .finished(before: 186_400_000_000, after: 214_900_000_000)), ("blocked", .notAllowed)] {
            results.debugSetEmptyState(state)
            render(ResultsSheet().environmentObject(results), size: CGSize(width: 540, height: 470), dark: false,
                   to: "\(outputDirectory)/results-\(name)-light.png")
        }
        print("Snapshots written to \(outputDirectory)")
    }

    static func render<V: View>(_ view: V, size: CGSize, dark: Bool, to path: String) {
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hosting.frame = CGRect(origin: .zero, size: size)
        // A real window, ordered in but placed far outside every screen, so AppKit
        // draws the title bar and toolbar too, without anything appearing on screen.
        let window = OffscreenWindow(contentRect: CGRect(x: -30_000, y: -30_000, width: size.width, height: size.height),
                                     styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                     backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.backgroundColor = .windowBackgroundColor
        window.title = "mac-a-room"
        window.contentView = hosting
        window.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
        window.orderFrontRegardless()
        for _ in 0..<8 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        let target: NSView = hosting.superview ?? hosting
        let bounds = target.bounds
        if let rep = target.bitmapImageRepForCachingDisplay(in: bounds) {
            target.cacheDisplay(in: bounds, to: rep)
            if let data = rep.representation(using: .png, properties: [:]) {
                try? data.write(to: URL(fileURLWithPath: path))
            }
        }
        window.orderOut(nil)
        window.close()
    }

    /// Runs the event loop until `condition` is true or the time runs out.
    @discardableResult
    static func wait(seconds: TimeInterval = 60, until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() > deadline { return false }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        return true
    }

    /// End-to-end check of the real app model: scan a throwaway folder, move one of its
    /// files to the Trash, put it back. Also renders a real scan of ~/Library/Caches.
    /// Never touches anything except the throwaway folder (and its trip through the Trash).
    static func selfTest(scratch: String, output: String) -> Bool {
        NSApplication.shared.setActivationPolicy(.accessory)
        let fm = FileManager.default
        try? fm.createDirectory(atPath: output, withIntermediateDirectories: true)
        var passed = true
        func check(_ condition: Bool, _ label: String) {
            print((condition ? "PASS  " : "FAIL  ") + label)
            if !condition { passed = false }
        }

        let historyURL = HistoryStore.fileURL
        let supportDir = historyURL.deletingLastPathComponent()
        let hadSupportDir = fm.fileExists(atPath: supportDir.path)
        let savedHistory = try? Data(contentsOf: historyURL)
        defer {
            if let savedHistory {
                try? savedHistory.write(to: historyURL)
            } else {
                try? fm.removeItem(at: historyURL)
                if !hadSupportDir { try? fm.removeItem(at: supportDir) }
            }
        }

        let fixture = scratch + "/mac-a-room-selftest"
        try? fm.removeItem(atPath: fixture)
        try? fm.createDirectory(atPath: fixture + "/inner", withIntermediateDirectories: true)
        fm.createFile(atPath: fixture + "/big-download.bin", contents: Data(repeating: 0xAB, count: 6_000_000))
        fm.createFile(atPath: fixture + "/inner/keep-me.bin", contents: Data(repeating: 0x5C, count: 3_000_000))
        defer { try? fm.removeItem(atPath: fixture) }

        let model = AppModel()
        model.startScan(path: fixture)
        check(wait { model.phase == .ready }, "scan of the test folder finished")
        guard let root = model.root, let file = root.child(named: "big-download.bin") else {
            check(false, "test file appears in the scan")
            return false
        }
        check(root.size >= 9_000_000, "measured \(Fmt.bytes(root.size)) in the test folder")
        check(model.cleanupStatus(for: root).canAdd == false, "the scanned folder itself can't be added")

        let historyBefore = model.history.count
        model.addToCleanup(file)
        check(model.selectedCount == 1 && model.groups.contains { $0.isManual }, "file added to the clean up list")
        model.moveSelectionToTrash()
        check(wait { model.trashSession != nil }, "move to Trash finished")
        check(model.trashSession?.moved.count == 1, "one item moved to the Trash")
        check(!fm.fileExists(atPath: fixture + "/big-download.bin"), "file is no longer in its folder")
        check(root.child(named: "big-download.bin") == nil && root.size < 9_000_000, "map no longer shows it")
        check(!model.groups.contains { $0.isManual }, "clean up list no longer shows it")
        check(model.history.first?.itemCount == 1, "history recorded the clean-up")
        check(model.showResults, "results sheet opens")
        render(ResultsSheet().environmentObject(model), size: CGSize(width: 540, height: 420), dark: false,
               to: output + "/selftest-results.png")

        model.undoLastTrash()
        check(wait { model.trashSession == nil }, "put back finished")
        check(wait { model.phase == .ready }, "rescan after putting back finished")
        check(fm.fileExists(atPath: fixture + "/big-download.bin"), "file is back where it was")
        check(model.root?.child(named: "big-download.bin") != nil, "map shows it again")
        check(model.history.count == historyBefore, "history entry removed after undo")

        let real = AppModel()
        let caches = NSHomeDirectory() + "/Library/Caches"
        real.startScan(path: caches)
        check(wait(seconds: 180) { real.phase == .ready }, "real scan of ~/Library/Caches finished")
        if let root = real.root {
            check(root.size > 0, "~/Library/Caches holds \(Fmt.bytes(root.size)), \(real.groups.count) suggestion groups")
            for section in [AppSection.overview, .explore, .cleanup] {
                real.section = section
                render(ContentView().environmentObject(real), size: CGSize(width: 1240, height: 820), dark: false,
                       to: output + "/real-\(section.rawValue).png")
            }
        }
        print(passed ? "All self-tests passed." : "Some self-tests FAILED.")
        return passed
    }
}

/// A window that may sit outside every screen.
final class OffscreenWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
#endif
