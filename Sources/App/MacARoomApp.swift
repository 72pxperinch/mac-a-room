import SwiftUI
import AppKit

@main
struct MacARoomApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("mac-a-room", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 1000, minHeight: 660)
        }
        .defaultSize(width: 1240, height: 820)
        .commands { MacARoomCommands(model: model) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// True while the development build renders screenshots, so closing those windows doesn't quit.
    private var automating = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        #if SNAPSHOTS
        let arguments = CommandLine.arguments
        automating = arguments.contains("--snapshot") || arguments.contains("--selftest")
        if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
            SnapshotRunner.run(outputDirectory: arguments[index + 1])
            exit(0)
        }
        if let index = arguments.firstIndex(of: "--selftest"), index + 2 < arguments.count {
            let passed = SnapshotRunner.selfTest(scratch: arguments[index + 1], output: arguments[index + 2])
            exit(passed ? 0 : 1)
        }
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !automating }
}

struct MacARoomCommands: Commands {
    @ObservedObject var model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Scan Home Folder") { model.startScan() }
                .keyboardShortcut("r")
                .disabled(model.isScanning)
            Button("Scan a Folder…") { model.chooseFolderAndScan() }
                .keyboardShortcut("o")
                .disabled(model.isScanning)
        }
        CommandMenu("Go") {
            Button("Overview") { model.section = .overview }.keyboardShortcut("1")
            Button("Explore") { model.section = .explore }.keyboardShortcut("2")
            Button("Clean Up") { model.section = .cleanup }.keyboardShortcut("3")
            Button("History") { model.section = .history }.keyboardShortcut("4")
            Divider()
            Button("Up One Level") { model.zoomOut() }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .disabled(model.focus?.parent == nil)
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            DetailView()
        }
        .sheet(isPresented: $model.showResults) {
            ResultsSheet().environmentObject(model)
        }
    }
}

struct DetailView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            switch model.section ?? .overview {
            case .overview: OverviewView()
            case .explore: ExploreView()
            case .cleanup: CleanupView()
            case .history: HistoryView()
            }
        }
        .navigationTitle((model.section ?? .overview).title)
        .navigationSubtitle(model.root == nil ? "" : (model.scannedPath == Fmt.homePath ? "Home folder" : Fmt.tilde(model.scannedPath)))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if model.isScanning {
                    Button { model.cancelScan() } label: {
                        Label("Stop Scan", systemImage: "stop.circle")
                    }
                    .help("Stop scanning")
                } else {
                    Button { model.startScan(path: model.root == nil ? nil : model.scannedPath) } label: {
                        Label(model.root == nil ? "Scan Home Folder" : "Scan Again", systemImage: "arrow.clockwise")
                    }
                    .help(model.root == nil ? "Scan your home folder" : "Scan \(Fmt.place(model.scannedPath)) again")
                }
                Button { model.chooseFolderAndScan() } label: {
                    Label("Scan a Folder…", systemImage: "folder.badge.plus")
                }
                .help("Choose a different folder or disk to scan")
                .disabled(model.isScanning)
            }
        }
    }
}

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List(selection: $model.section) {
            Section {
                ForEach(AppSection.allCases, id: \.self) { section in
                    row(section).tag(section)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) { SidebarFooter() }
    }

    @ViewBuilder
    private func row(_ section: AppSection) -> some View {
        if section == .cleanup && model.selectedCount > 0 {
            Label(section.title, systemImage: section.icon).badge(model.selectedCount)
        } else {
            Label(section.title, systemImage: section.icon)
        }
    }
}

struct SidebarFooter: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let volume = model.volume {
                VStack(alignment: .leading, spacing: 5) {
                    Text(volume.name).font(.caption.weight(.semibold))
                    StackedBar(segments: [
                        .init(value: Double(volume.used), color: Theme.scanned),
                        .init(value: Double(volume.available), color: Theme.track)
                    ], height: 6)
                    Text("\(Fmt.bytes(volume.available)) available of \(Fmt.bytes(volume.total))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Label("Works offline", systemImage: "wifi.slash")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
