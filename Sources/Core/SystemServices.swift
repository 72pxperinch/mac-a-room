import AppKit
import Darwin

// MARK: - Disk space

struct VolumeStatus: Equatable, Codable {
    var name: String
    var total: Int64
    /// What Finder calls "available": free space plus space macOS can free on its own.
    var available: Int64
    /// Space that is free right now.
    var free: Int64

    var used: Int64 { max(total - available, 0) }
    var purgeable: Int64 { max(available - free, 0) }

    static func current(path: String = "/") -> VolumeStatus? {
        let url = URL(fileURLWithPath: path)
        let keys: Set<URLResourceKey> = [
            .volumeLocalizedNameKey, .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey
        ]
        guard let values = try? url.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity, total > 0 else { return nil }
        let free = Int64(values.volumeAvailableCapacity ?? 0)
        let important = values.volumeAvailableCapacityForImportantUsage ?? free
        return VolumeStatus(name: values.volumeLocalizedName ?? "Macintosh HD",
                            total: Int64(total), available: max(important, free), free: free)
    }
}

// MARK: - Privacy permissions

enum Permissions {
    /// True when mac-a-room can read folders that macOS keeps private
    /// (Mail, Messages, Safari, the Trash…). There is no prompt for this;
    /// the user turns it on in System Settings.
    static func hasFullDiskAccess() -> Bool {
        let fd = Darwin.open("/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
        if fd >= 0 {
            close(fd)
            return true
        }
        if errno == ENOENT, let dir = opendir(NSHomeDirectory() + "/.Trash") {
            closedir(dir)
            return true
        }
        return false
    }

    static func openFullDiskAccessSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
    }

    static func openAutomationSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
    }

    private static func open(_ link: String) {
        if let url = URL(string: link) { NSWorkspace.shared.open(url) }
    }
}

// MARK: - Things mac-a-room never moves to the Trash

enum SafetyGuard {
    private static let protectedInHome = [
        "", "/Library", "/Library/Caches", "/Library/Logs", "/Library/Application Support",
        "/Library/Containers", "/Library/Group Containers", "/Library/Preferences",
        "/Library/Keychains", "/Library/Mobile Documents", "/Library/CloudStorage",
        "/Library/Developer", "/Library/Mail", "/Library/Messages", "/Library/Accounts",
        "/Desktop", "/Documents", "/Downloads", "/Movies", "/Music", "/Pictures",
        "/Public", "/Applications", "/.Trash"
    ]

    private static let systemPrefixes = [
        "/System/", "/usr/", "/bin/", "/sbin/", "/dev/", "/private/var/db/", "/Library/Apple/"
    ]

    private static let libraryMarkers = [
        ".photoslibrary/", ".photolibrary/", ".musiclibrary/", ".tvlibrary/"
    ]

    /// True for folders that must never be trashed as a whole: the disk itself,
    /// macOS, home folders, the main folders inside your home, and the insides
    /// of photo and music libraries.
    static func isProtected(_ rawPath: String, home: String = NSHomeDirectory()) -> Bool {
        var path = (rawPath as NSString).standardizingPath
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        if path.isEmpty || path == "/" { return true }

        let components = path.split(separator: "/")
        if components.count == 1 { return true }
        if components.count == 2 && (components[0] == "Volumes" || components[0] == "Users") { return true }
        if systemPrefixes.contains(where: { path.hasPrefix($0) }) { return true }

        if protectedInHome.contains(where: { path == home + $0 }) { return true }
        if path.hasPrefix(home + "/Library/Keychains/") || path.hasPrefix(home + "/.Trash/") { return true }

        let lower = path.lowercased()
        return libraryMarkers.contains { lower.contains($0) }
    }
}

// MARK: - Moving to the Trash

struct TrashOutcome: Identifiable {
    let id = UUID()
    let path: String
    let title: String
    let size: Int64
    let trashedURL: URL?
    let error: String?
    var succeeded: Bool { error == nil }
}

enum EmptyTrashResult {
    case success
    case notAllowed
    case failed(String)
}

enum TrashService {
    static let permissionMessage = "macOS didn't allow this. Quit the app that uses it, or give mac-a-room Full Disk Access, then try again."

    /// Moves each item to the Trash. Nothing is deleted permanently.
    static func moveToTrash(_ items: [(path: String, title: String, size: Int64)]) -> [TrashOutcome] {
        items.map { item in
            func outcome(_ url: URL?, _ error: String?) -> TrashOutcome {
                TrashOutcome(path: item.path, title: item.title, size: item.size, trashedURL: url, error: error)
            }
            if SafetyGuard.isProtected(item.path) {
                return outcome(nil, "mac-a-room protects this folder. Pick items inside it instead.")
            }
            var info = stat()
            if lstat(item.path, &info) != 0 {
                return outcome(nil, errno == ENOENT ? "It's already gone." : permissionMessage)
            }
            do {
                var resulting: NSURL?
                try FileManager.default.trashItem(at: URL(fileURLWithPath: item.path), resultingItemURL: &resulting)
                return outcome(resulting as URL?, nil)
            } catch {
                return outcome(nil, describe(error))
            }
        }
    }

    /// Puts trashed items back where they were.
    static func restore(_ outcomes: [TrashOutcome]) -> (restored: Int, failed: Int) {
        let manager = FileManager.default
        var restored = 0
        var failed = 0
        for outcome in outcomes where outcome.succeeded {
            guard let source = outcome.trashedURL else {
                failed += 1
                continue
            }
            let destination = URL(fileURLWithPath: outcome.path)
            do {
                try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try manager.moveItem(at: source, to: destination)
                restored += 1
            } catch {
                failed += 1
            }
        }
        return (restored, failed)
    }

    /// Asks Finder to empty the Trash (macOS asks the user once to allow this).
    static func emptyTrash(completion: @escaping (EmptyTrashResult) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = [
                "-e", "with timeout of 3600 seconds",
                "-e", "tell application \"Finder\" to empty trash",
                "-e", "end timeout"
            ]
            let errorPipe = Pipe()
            process.standardError = errorPipe
            process.standardOutput = Pipe()
            do {
                try process.run()
            } catch {
                completion(.failed(error.localizedDescription))
                return
            }
            process.waitUntilExit()
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if process.terminationStatus == 0 {
                completion(.success)
            } else if message.contains("-1743") || message.contains("-10004") || message.localizedCaseInsensitiveContains("not authorized") {
                completion(.notAllowed)
            } else {
                completion(.failed(message.isEmpty ? "Finder couldn't empty the Trash." : message))
            }
        }
    }

    static func describe(_ error: Error) -> String {
        let nsError = error as NSError
        var errors = [nsError]
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError { errors.append(underlying) }
        for item in errors {
            switch (item.domain, item.code) {
            case (NSPOSIXErrorDomain, Int(EPERM)), (NSPOSIXErrorDomain, Int(EACCES)),
                 (NSCocoaErrorDomain, NSFileWriteNoPermissionError), (NSCocoaErrorDomain, NSFileReadNoPermissionError):
                return permissionMessage
            case (NSPOSIXErrorDomain, Int(EBUSY)):
                return "It's in use. Quit the app that uses it and try again."
            case (NSCocoaErrorDomain, NSFileNoSuchFileError), (NSCocoaErrorDomain, NSFileReadNoSuchFileError):
                return "It's already gone."
            case (NSCocoaErrorDomain, NSFileWriteVolumeReadOnlyError):
                return "This disk is read-only."
            default:
                continue
            }
        }
        return nsError.localizedDescription
    }
}

// MARK: - Cleanup history

struct HistoryEntry: Codable, Identifiable, Equatable {
    var id: UUID
    var date: Date
    var itemCount: Int
    var bytesMoved: Int64
    var availableBefore: Int64
    var availableAfter: Int64?
    var emptiedTrash: Bool
    var titles: [String]
}

enum HistoryStore {
    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("mac-a-room", isDirectory: true).appendingPathComponent("history.json")
    }

    static func load() -> [HistoryEntry] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([HistoryEntry].self, from: data)) ?? []
    }

    static func save(_ entries: [HistoryEntry]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(entries) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}

// MARK: - Installed apps

/// Knows which apps are installed, so mac-a-room can name caches and spot data
/// left behind by apps you already deleted.
final class AppInventory {
    static let shared = AppInventory()

    private let lock = NSLock()
    private var loaded = false
    private var bundleIDs = Set<String>()
    private var namesByID: [String: String] = [:]
    private var idsByName: [String: String] = [:]
    private let useLaunchServices: Bool

    init(useLaunchServices: Bool = true, installed: [String: String] = [:]) {
        self.useLaunchServices = useLaunchServices
        for (id, name) in installed {
            bundleIDs.insert(id.lowercased())
            namesByID[id.lowercased()] = name
            idsByName[name.lowercased()] = id.lowercased()
        }
        loaded = !useLaunchServices
    }

    func addKnownApps(_ apps: [String: String]) {
        lock.lock()
        for (id, name) in apps {
            bundleIDs.insert(id.lowercased())
            namesByID[id.lowercased()] = name
            idsByName[name.lowercased()] = id.lowercased()
        }
        lock.unlock()
    }

    func loadIfNeeded() {
        lock.lock()
        let done = loaded
        lock.unlock()
        guard !done else { return }

        var found: [String: String] = [:]
        for folder in ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"] {
            collect(in: folder, depth: 3, into: &found)
        }
        lock.lock()
        for (id, name) in found {
            bundleIDs.insert(id)
            if namesByID[id] == nil { namesByID[id] = name }
            if idsByName[name.lowercased()] == nil { idsByName[name.lowercased()] = id }
        }
        loaded = true
        lock.unlock()
    }

    private func collect(in folder: String, depth: Int, into found: inout [String: String]) {
        guard depth > 0, let entries = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return }
        for entry in entries where !entry.hasPrefix(".") {
            let path = folder + "/" + entry
            if entry.hasSuffix(".app") {
                if let info = NSDictionary(contentsOfFile: path + "/Contents/Info.plist"),
                   let id = info["CFBundleIdentifier"] as? String {
                    found[id.lowercased()] = String(entry.dropLast(4))
                }
            } else {
                var isDirectory: ObjCBool = false
                if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
                    collect(in: path, depth: depth - 1, into: &found)
                }
            }
        }
    }

    /// True if an app with this bundle ID (or the app it belongs to) is installed.
    func isInstalled(bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        lock.lock()
        let ids = bundleIDs
        lock.unlock()
        if ids.contains(id) { return true }
        if ids.contains(where: { id.hasPrefix($0 + ".") }) { return true }
        if useLaunchServices && NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil {
            return true
        }
        return false
    }

    func appName(for bundleID: String) -> String? {
        let id = bundleID.lowercased()
        lock.lock()
        let cached = namesByID[id]
        lock.unlock()
        if let cached { return cached }
        if useLaunchServices, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let name = url.deletingPathExtension().lastPathComponent
            lock.lock()
            namesByID[id] = name
            lock.unlock()
            return name
        }
        return KnownApps.names[id]
    }

    func bundleID(forAppNamed name: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return idsByName[name.lowercased()] ?? KnownApps.idsByFolderName[name.lowercased()]
    }

    /// A readable name for a bundle ID: "com.spotify.client" → "Spotify".
    func friendlyName(for bundleID: String) -> String {
        if let name = appName(for: bundleID) { return name }
        return AppInventory.prettify(bundleID)
    }

    static func prettify(_ identifier: String) -> String {
        if let known = KnownApps.names[identifier.lowercased()] { return known }
        let parts = identifier.split(separator: ".").map(String.init)
        guard parts.count >= 2 else { return identifier }
        let filler: Set<String> = ["com", "org", "net", "io", "app", "apps", "co", "dev", "de", "uk", "me", "us",
                                   "mac", "macos", "osx", "desktop", "client", "helper", "agent", "inc", "ltd"]
        if let best = parts.reversed().first(where: { !filler.contains($0.lowercased()) && $0.count > 2 }) {
            return best.prefix(1).uppercased() + best.dropFirst()
        }
        return identifier
    }
}

enum KnownApps {
    static let names: [String: String] = [
        "com.tinyspeck.slackmacgap": "Slack",
        "us.zoom.xos": "Zoom",
        "notion.id": "Notion",
        "com.brave.browser": "Brave",
        "company.thebrowser.browser": "Arc",
        "com.microsoft.teams2": "Microsoft Teams",
        "com.microsoft.teams": "Microsoft Teams",
        "com.microsoft.edgemac": "Microsoft Edge",
        "com.microsoft.vscode": "Visual Studio Code",
        "com.microsoft.word": "Microsoft Word",
        "com.microsoft.excel": "Microsoft Excel",
        "com.microsoft.powerpoint": "Microsoft PowerPoint",
        "com.microsoft.outlook": "Microsoft Outlook",
        "com.google.chrome": "Google Chrome",
        "com.spotify.client": "Spotify",
        "com.apple.dt.xcode": "Xcode",
        "com.apple.safari": "Safari",
        "com.apple.mail": "Mail",
        "com.apple.music": "Music",
        "com.apple.tv": "TV",
        "com.apple.podcasts": "Podcasts",
        "com.apple.photos": "Photos",
        "com.apple.iphonesimulator": "Simulator",
        "com.apple.appstore": "App Store",
        "com.docker.docker": "Docker Desktop",
        "net.whatsapp.whatsapp": "WhatsApp",
        "desktop.whatsapp": "WhatsApp",
        "ru.keepcoder.telegram": "Telegram",
        "com.hnc.discord": "Discord",
        "com.figma.desktop": "Figma",
        "com.openai.chat": "ChatGPT",
        "com.anthropic.claudefordesktop": "Claude",
        "com.google.android.studio": "Android Studio",
        "org.mozilla.firefox": "Firefox",
        "com.operasoftware.opera": "Opera",
        "com.valvesoftware.steam": "Steam",
        "com.adobe.acc.adobecreativecloud": "Creative Cloud",
        "com.utmapp.utm": "UTM",
        "dev.kdrag0n.macvirt": "OrbStack",
        "homebrew": "Homebrew"
    ]

    /// Folder names apps use inside Application Support, mapped to bundle IDs.
    static let idsByFolderName: [String: String] = [
        "slack": "com.tinyspeck.slackmacgap",
        "discord": "com.hnc.discord",
        "code": "com.microsoft.vscode",
        "spotify": "com.spotify.client",
        "figma": "com.figma.desktop",
        "notion": "notion.id",
        "zoom.us": "us.zoom.xos",
        "whatsapp": "net.whatsapp.whatsapp",
        "chatgpt": "com.openai.chat",
        "claude": "com.anthropic.claudefordesktop"
    ]
}
