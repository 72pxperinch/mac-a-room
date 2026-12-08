#if SNAPSHOTS
import Foundation

/// A made-up but realistic home folder, used only to render screenshots.
/// Nothing here touches the real disk.
enum DemoData {
    struct Sample {
        let payload: ScanPayload
        let volume: VolumeStatus
        let history: [HistoryEntry]
    }

    static let gb: Int64 = 1_000_000_000
    static let mb: Int64 = 1_000_000

    static func make() -> Sample {
        let home = NSHomeDirectory()
        let root = FileNode(name: home, kind: .directory)

        func dir(_ name: String, _ parent: FileNode, kind: FileNode.Kind = .directory, _ build: (FileNode) -> Void = { _ in }) -> FileNode {
            let node = FileNode(name: name, kind: kind)
            node.parent = parent
            parent.children.append(node)
            build(node)
            return node
        }
        func file(_ name: String, _ bytes: Int64, _ parent: FileNode) {
            let node = FileNode(name: name, kind: .file, size: bytes, fileCount: 1)
            node.parent = parent
            parent.children.append(node)
        }
        func blob(_ name: String, _ bytes: Int64, files: Int, _ parent: FileNode, kind: FileNode.Kind = .directory) {
            let node = FileNode(name: name, kind: kind, size: bytes, fileCount: files)
            node.parent = parent
            parent.children.append(node)
            if kind == .directory {
                // Give folders some contents so they can be opened on the map.
                let parts: [Double] = [0.46, 0.27, 0.15, 0.12]
                for (index, part) in parts.enumerated() {
                    let child = FileNode(name: index == parts.count - 1 ? "\(Fmt.count(files / 3)) smaller items" : "\(name)-\(index + 1)",
                                         kind: index == parts.count - 1 ? .aggregate : .directory,
                                         size: Int64(Double(bytes) * part), fileCount: max(files / 4, 1))
                    child.parent = node
                    node.children.append(child)
                }
            }
        }
        func small(_ count: Int, _ bytes: Int64, _ parent: FileNode) {
            let node = FileNode(name: "\(Fmt.count(count)) smaller items", kind: .aggregate, size: bytes, fileCount: count)
            node.parent = parent
            parent.children.append(node)
        }

        _ = dir("Library", root) { library in
            _ = dir("Caches", library) { caches in
                blob("com.spotify.client", 3_200 * mb, files: 2_100, caches)
                _ = dir("Google", caches) { google in blob("Chrome", 1_650 * mb, files: 9_800, google) }
                blob("Homebrew", 2_400 * mb, files: 310, caches)
                blob("Yarn", 1_100 * mb, files: 48_000, caches)
                blob("pip", 900 * mb, files: 5_400, caches)
                blob("com.apple.Safari", 410 * mb, files: 3_100, caches)
                blob("com.microsoft.VSCode.ShipIt", 380 * mb, files: 12, caches)
                blob("CloudKit", 260 * mb, files: 900, caches)
                small(4_812, 640 * mb, caches)
            }
            _ = dir("Developer", library) { developer in
                _ = dir("Xcode", developer) { xcode in
                    _ = dir("DerivedData", xcode) { derived in
                        blob("Weather-gbxqzvkmdhaxfo", 9_100 * mb, files: 41_000, derived)
                        blob("Notes-cdjrkwqzpyyfmw", 5_900 * mb, files: 28_000, derived)
                        blob("ModuleCache.noindex", 3_400 * mb, files: 12_000, derived)
                    }
                    _ = dir("iOS DeviceSupport", xcode) { support in
                        blob("iPhone15,2 17.5.1 (21F90)", 4_300 * mb, files: 1_900, support)
                        blob("iPhone15,2 18.1 (22B83)", 4_400 * mb, files: 1_950, support)
                        blob("iPhone15,2 18.3 (22D63)", 4_350 * mb, files: 1_930, support)
                    }
                    blob("Archives", 6_200 * mb, files: 2_400, xcode)
                }
                _ = dir("CoreSimulator", developer) { simulator in
                    blob("Devices", 22_500 * mb, files: 160_000, simulator)
                    blob("Caches", 3_100 * mb, files: 4_000, simulator)
                }
            }
            _ = dir("Application Support", library) { support in
                _ = dir("MobileSync", support) { sync in
                    _ = dir("Backup", sync) { backup in
                        blob("00008110-001A2B3C4D5E801E", 48_300 * mb, files: 210_000, backup)
                    }
                }
                _ = dir("Slack", support) { slack in
                    blob("Cache", 920 * mb, files: 6_400, slack)
                    _ = dir("Service Worker", slack) { worker in blob("CacheStorage", 710 * mb, files: 2_200, worker) }
                    blob("IndexedDB", 180 * mb, files: 300, slack)
                }
                _ = dir("Code", support) { code in
                    blob("Cache", 450 * mb, files: 3_000, code)
                    blob("CachedData", 610 * mb, files: 1_400, code)
                    blob("User", 140 * mb, files: 900, code)
                }
                _ = dir("Google", support) { google in
                    _ = dir("Chrome", google) { chrome in
                        blob("Default", 3_400 * mb, files: 21_000, chrome)
                        blob("OptGuideOnDeviceModel", 3_900 * mb, files: 12, chrome)
                    }
                }
                small(9_204, 2_100 * mb, support)
            }
            _ = dir("Containers", library) { containers in
                _ = dir("com.docker.docker", containers) { docker in
                    _ = dir("Data", docker) { data in blob("vms", 38_000 * mb, files: 14, data) }
                }
                _ = dir("com.example.RetiredPhotoEditor", containers) { old in
                    _ = dir("Data", old) { data in blob("Library", 2_300 * mb, files: 3_400, data) }
                }
                _ = dir("com.apple.Notes", containers) { notes in blob("Data", 640 * mb, files: 2_100, notes) }
                small(18_402, 3_800 * mb, containers)
            }
            blob("Mail", 6_500 * mb, files: 88_000, library)
            blob("Messages", 9_800 * mb, files: 31_000, library)
            _ = dir("Logs", library) { logs in
                blob("DiagnosticReports", 640 * mb, files: 2_300, logs)
                blob("CoreSimulator", 410 * mb, files: 800, logs)
                small(1_204, 120 * mb, logs)
            }
            small(52_004, 4_600 * mb, library)
        }

        _ = dir("Downloads", root) { downloads in
            file("Xcode_16.2.xip", 7_400 * mb, downloads)
            file("ubuntu-24.04-desktop-arm64.iso", 5_800 * mb, downloads)
            file("Project Photos.zip", 2_300 * mb, downloads)
            file("Install Figma.dmg", 410 * mb, downloads)
            file("Zoom.pkg", 120 * mb, downloads)
            small(612, 1_400 * mb, downloads)
        }

        _ = dir("Documents", root) { documents in
            blob("Client Work", 14_200 * mb, files: 9_100, documents)
            _ = dir("Projects", documents) { projects in
                _ = dir("website", projects) { site in
                    blob("node_modules", 1_800 * mb, files: 120_000, site)
                    blob("src", 90 * mb, files: 800, site)
                }
                _ = dir("ml-experiments", projects) { ml in
                    blob(".venv", 3_400 * mb, files: 41_000, ml)
                    blob("data", 6_100 * mb, files: 120, ml)
                }
            }
            blob("Taxes", 1_200 * mb, files: 400, documents)
            small(2_302, 2_900 * mb, documents)
        }

        _ = dir("Pictures", root) { pictures in
            blob("Photos Library.photoslibrary", 62_000 * mb, files: 98_000, pictures, kind: .package)
            blob("Screenshots", 1_100 * mb, files: 900, pictures)
        }
        _ = dir("Movies", root) { movies in
            blob("Final Cut Projects", 24_000 * mb, files: 3_400, movies)
            blob("Screen Recordings", 3_100 * mb, files: 60, movies)
        }
        _ = dir("Music", root) { music in blob("Music", 8_200 * mb, files: 4_100, music) }
        _ = dir("Desktop", root) { desktop in
            file("Keynote Draft.key", 640 * mb, desktop)
            small(80, 300 * mb, desktop)
        }
        _ = dir(".cache", root) { cache in
            blob("huggingface", 12_400 * mb, files: 300, cache)
        }
        _ = dir(".ollama", root) { ollama in blob("models", 18_200 * mb, files: 40, ollama) }
        _ = dir(".npm", root) { npm in blob("_cacache", 2_200 * mb, files: 64_000, npm) }
        _ = dir(".gradle", root) { gradle in blob("caches", 3_300 * mb, files: 22_000, gradle) }
        blob("Parallels", 64_000 * mb, files: 30, root)
        blob(".Trash", 3_400 * mb, files: 210, root)
        small(3_208, 900 * mb, root)

        total(root)
        root.sortRecursively()

        let inventory = AppInventory(useLaunchServices: false, installed: [
            "com.spotify.client": "Spotify",
            "com.tinyspeck.slackmacgap": "Slack",
            "com.microsoft.vscode": "Visual Studio Code",
            "com.google.chrome": "Google Chrome",
            "com.docker.docker": "Docker",
            "com.apple.notes": "Notes",
            "com.parallels.desktop.console": "Parallels Desktop"
        ])
        AppInventory.shared.addKnownApps([
            "com.spotify.client": "Spotify",
            "com.tinyspeck.slackmacgap": "Slack",
            "com.microsoft.vscode": "Visual Studio Code",
            "com.google.chrome": "Google Chrome",
            "com.docker.docker": "Docker"
        ])
        let groups = Classifier(home: home, inventory: inventory).classify(root: root)
        let result = ScanResult(root: root, rootPath: home, skipped: [
            SkippedFolder(path: home + "/Library/Mail", code: EPERM),
            SkippedFolder(path: home + "/Library/Safari", code: EPERM),
            SkippedFolder(path: home + "/Library/Suggestions", code: EPERM)
        ], cancelled: false, duration: 11.6, fileCount: root.fileCount, folderCount: 182_442)
        let payload = ScanPayload(result: result, groups: groups,
                                  folders: Insights.largestFolders(in: root),
                                  files: Insights.largestFiles(in: root))

        let volume = VolumeStatus(name: "Macintosh HD", total: 994_662_584_320,
                                  available: 186_400_000_000, free: 171_900_000_000)
        let now = Date()
        let history = [
            HistoryEntry(id: UUID(), date: now.addingTimeInterval(-3 * 86_400), itemCount: 14,
                         bytesMoved: 31_800 * mb, availableBefore: 152_100 * mb, availableAfter: 184_600 * mb,
                         emptiedTrash: true, titles: ["Xcode DerivedData", "Old iPhone support files", "Spotify cache", "npm cache"]),
            HistoryEntry(id: UUID(), date: now.addingTimeInterval(-26 * 86_400), itemCount: 3,
                         bytesMoved: 9_200 * mb, availableBefore: 141_000 * mb, availableAfter: nil,
                         emptiedTrash: false, titles: ["ubuntu-22.04.iso", "Install macOS Sonoma.app", "Zoom.pkg"])
        ]
        return Sample(payload: payload, volume: volume, history: history)
    }

    @discardableResult
    private static func total(_ node: FileNode) -> (Int64, Int) {
        guard !node.children.isEmpty else { return (node.size, node.fileCount) }
        var bytes: Int64 = 0
        var files = 0
        for child in node.children {
            let (childBytes, childFiles) = total(child)
            bytes += childBytes
            files += childFiles
        }
        node.size = bytes
        node.fileCount = files
        return (bytes, files)
    }
}
#endif
