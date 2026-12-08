import Foundation

/// How a cleanup item is named in the list.
enum MemberTitle {
    case name
    /// A path component (counted from the home folder).
    case component(Int)
    /// A bundle ID in that path component, shown as the app's name.
    case app(Int)
    /// The folder that contains the match (e.g. the project of a node_modules).
    case parent
    case fixed(String)
    /// Device name and date read from an iPhone backup's Info.plist.
    case iosBackup
}

enum Matcher {
    /// Relative to the home folder; each component may use * and ? wildcards.
    case path(String)
    /// Any folder with this exact name inside your own folders.
    case name(String)
    /// ~/Library/Containers/<id> of an app that isn't installed anymore.
    case leftoverContainer
}

struct Rule {
    let id: String
    let matcher: Matcher
    let category: Category
    let title: String
    let reason: String
    let consequence: String
    var tip: String? = nil
    /// Offer matches as cleanup suggestions.
    var suggest = false
    var minSize: Int64 = 20_000_000
    var group: String? = nil
    var member: MemberTitle = .name
    /// Apps to quit before removing.
    var apps: [String] = []
    var icon = "folder"

    var groupID: String { group ?? id }
}

struct GroupInfo {
    let title: String
    let reason: String
    let consequence: String
    var tip: String? = nil
    let icon: String
}

/// Everything mac-a-room knows about common folders on a Mac. Works fully offline.
enum RuleBook {
    private static let yours = "mac-a-room never suggests removing your own files, but you can add items yourself after checking them."
    private static let xcode = ["com.apple.dt.xcode"]

    static let all: [Rule] = yourFiles + library + systemCaches + caches + developer + nameRules + [leftover]

    // MARK: Your own files

    private static let yourFiles: [Rule] = [
        Rule(id: "desktop", matcher: .path("Desktop"), category: .keep, title: "Desktop",
             reason: "Your own files on the Desktop.", consequence: yours, icon: "menubar.dock.rectangle"),
        Rule(id: "documents", matcher: .path("Documents"), category: .keep, title: "Documents",
             reason: "Your own documents and projects.", consequence: yours, icon: "doc"),
        Rule(id: "pictures", matcher: .path("Pictures"), category: .keep, title: "Pictures",
             reason: "Your pictures and photo libraries.", consequence: yours, icon: "photo"),
        Rule(id: "photos-library", matcher: .path("Pictures/*.photoslibrary"), category: .keep, title: "Photos library",
             reason: "Every photo and video in the Photos app.",
             consequence: "Never remove this by hand — it would delete your photos.",
             tip: "To save space, turn on iCloud Photos with “Optimize Mac Storage”, or delete photos inside the Photos app.",
             icon: "photo.on.rectangle"),
        Rule(id: "movies", matcher: .path("Movies"), category: .keep, title: "Movies",
             reason: "Your videos and video projects.", consequence: yours,
             tip: "iMovie and Final Cut can delete their render files from inside the app.", icon: "film"),
        Rule(id: "music", matcher: .path("Music"), category: .keep, title: "Music",
             reason: "Your music library and audio projects.", consequence: yours, icon: "music.note"),
        Rule(id: "public", matcher: .path("Public"), category: .keep, title: "Public",
             reason: "Files you share with other people on this Mac.", consequence: yours),
        Rule(id: "home-apps", matcher: .path("Applications"), category: .keep, title: "Your apps",
             reason: "Apps installed just for your account.",
             consequence: "Removing an app deletes it. You can add an app you no longer use to the list after checking.",
             icon: "app"),
        Rule(id: "downloads", matcher: .path("Downloads"), category: .review, title: "Downloads",
             reason: "Files you downloaded from the web, Mail or Messages.",
             consequence: "mac-a-room lists the large items inside so you can decide one at a time.",
             icon: "arrow.down.circle"),
        Rule(id: "downloads-item", matcher: .path("Downloads/*"), category: .review, title: "Downloaded item",
             reason: "Something you downloaded. Installers (.dmg, .pkg, .zip) usually aren't needed once the app is installed.",
             consequence: "It's gone from Downloads. You can download it again if you ever need it.",
             suggest: true, minSize: 50_000_000, group: "downloads", icon: "arrow.down.circle"),
        Rule(id: "trash", matcher: .path(".Trash"), category: .safe, title: "Trash",
             reason: "Things you already deleted.",
             consequence: "Emptying the Trash frees this space for good.", icon: "trash")
    ]

    // MARK: Library

    private static let library: [Rule] = [
        Rule(id: "library", matcher: .path("Library"), category: .keep, title: "Library",
             reason: "Settings, data and caches that macOS and your apps rely on.",
             consequence: "Removing the whole Library would break apps. mac-a-room suggests specific caches inside it instead.",
             icon: "building.columns"),
        Rule(id: "app-support", matcher: .path("Library/Application Support"), category: .keep, title: "Application Support",
             reason: "Settings, databases and downloads that apps need to work.",
             consequence: "Removing things here can reset an app or delete data saved in it."),
        Rule(id: "containers", matcher: .path("Library/Containers"), category: .keep, title: "App containers",
             reason: "Data for App Store apps and other sandboxed apps.",
             consequence: "Removing a container resets that app and deletes what it stored.", icon: "shippingbox"),
        Rule(id: "container", matcher: .path("Library/Containers/*"), category: .keep, title: "App data",
             reason: "Everything one sandboxed app has stored: settings, documents and caches.",
             consequence: "Removing it resets the app and deletes what it stored. mac-a-room only suggests the caches inside.",
             member: .app(2), icon: "shippingbox"),
        Rule(id: "group-containers", matcher: .path("Library/Group Containers"), category: .keep, title: "Shared app data",
             reason: "Data that a family of apps (like Office or WhatsApp) share.",
             consequence: "Removing it can delete chats, documents or settings."),
        Rule(id: "mail", matcher: .path("Library/Mail"), category: .keep, title: "Mail",
             reason: "Your email messages and attachments.",
             consequence: "Removing this folder deletes your mail on this Mac.",
             tip: "Delete large emails inside the Mail app instead.", icon: "envelope"),
        Rule(id: "messages", matcher: .path("Library/Messages"), category: .keep, title: "Messages",
             reason: "Your iMessage and SMS history, including photos and attachments.",
             consequence: "Removing it deletes conversations on this Mac.",
             tip: "In Messages › Settings you can choose to keep messages for 1 year instead of forever.", icon: "message"),
        Rule(id: "preferences", matcher: .path("Library/Preferences"), category: .keep, title: "Preferences",
             reason: "Settings for macOS and your apps.", consequence: "Removing them resets apps to their defaults."),
        Rule(id: "keychains", matcher: .path("Library/Keychains"), category: .keep, title: "Keychains",
             reason: "Your saved passwords and certificates.", consequence: "Never remove this.", icon: "key"),
        Rule(id: "icloud-drive", matcher: .path("Library/Mobile Documents"), category: .keep, title: "iCloud Drive",
             reason: "Files you keep in iCloud Drive.",
             consequence: "Deleting them here deletes them from iCloud on all your devices.",
             tip: "To free space but keep them in iCloud, Control-click a file in Finder and choose “Remove Download”.",
             icon: "icloud"),
        Rule(id: "cloud-storage", matcher: .path("Library/CloudStorage"), category: .keep, title: "Cloud storage",
             reason: "Files synced by Dropbox, Google Drive, OneDrive and similar apps.",
             consequence: "Deleting them here can delete them from the cloud as well.",
             tip: "Use the app's “online-only” option to free space instead.", icon: "cloud"),
        Rule(id: "developer", matcher: .path("Library/Developer"), category: .keep, title: "Developer data",
             reason: "Data for Xcode and other developer tools.",
             consequence: "mac-a-room suggests the parts inside that are safe to clear.", icon: "hammer"),
        Rule(id: "caches", matcher: .path("Library/Caches"), category: .safe, title: "App caches",
             reason: "Temporary files apps keep so they open and load faster.",
             consequence: "mac-a-room suggests the caches inside one by one instead of the whole folder.", icon: "archivebox"),
        Rule(id: "logs", matcher: .path("Library/Logs"), category: .safe, title: "Logs",
             reason: "Activity and crash records written by apps and macOS.",
             consequence: "mac-a-room suggests the logs inside one by one.", icon: "doc.text")
    ]

    // MARK: Caches macOS needs for iCloud and accounts (left alone)

    private static let systemCaches: [Rule] = [
        "CloudKit", "com.apple.bird", "com.apple.cloudd", "com.apple.akd", "com.apple.HomeKit", "com.apple.homed",
        "FamilyCircle", "com.apple.containermanagerd", "com.apple.ap.adprivacyd", "com.apple.passd"
    ].map { name in
        Rule(id: "system-cache-\(name)", matcher: .path("Library/Caches/\(name)"), category: .keep,
             title: "System cache", reason: "A cache macOS uses for iCloud, accounts or Home.",
             consequence: "Removing it can make iCloud sync everything again, so mac-a-room leaves it alone.",
             icon: "gearshape")
    }

    // MARK: Caches and app data

    private static let webCacheFolders = [
        "Cache", "Code Cache", "GPUCache", "DawnCache", "DawnGraphiteCache", "DawnWebGPUCache",
        "GrShaderCache", "ShaderCache", "CachedData", "CachedExtensionVSIXs"
    ]

    private static let webCaches: [Rule] = {
        var patterns: [String] = []
        for folder in webCacheFolders {
            patterns.append("Library/Application Support/*/\(folder)")
            patterns.append("Library/Application Support/*/*/\(folder)")
        }
        patterns.append("Library/Application Support/*/Service Worker/CacheStorage")
        patterns.append("Library/Application Support/*/*/Service Worker/CacheStorage")
        patterns.append("Library/Application Support/*/*/*/Service Worker/CacheStorage")
        return patterns.enumerated().map { index, pattern in
            Rule(id: "web-cache-\(index)", matcher: .path(pattern), category: .safe, title: "Web cache",
                 reason: "Cached pages, images and scripts kept by an app built on web technology.",
                 consequence: "The app downloads what it needs again. Quit it first.",
                 suggest: true, minSize: 10_000_000, group: "web-caches", member: .component(2), icon: "globe")
        }
    }()

    private static let caches: [Rule] = [
        Rule(id: "app-caches", matcher: .path("Library/Caches/*"), category: .safe, title: "App cache",
             reason: "Temporary files this app keeps so it opens and loads faster. It rebuilds them automatically.",
             consequence: "The app may start a little slower once and re-download things like thumbnails. Quit it first.",
             suggest: true, minSize: 5_000_000, group: "app-caches", member: .app(2), icon: "archivebox"),
        Rule(id: "app-logs", matcher: .path("Library/Logs/*"), category: .safe, title: "Log files",
             reason: "Activity and crash records apps write for troubleshooting.",
             consequence: "Old diagnostic records are gone. Nothing else changes.",
             suggest: true, minSize: 5_000_000, group: "logs", icon: "doc.text"),
        Rule(id: "container-caches", matcher: .path("Library/Containers/*/Data/Library/Caches"), category: .safe,
             title: "App cache", reason: "Temporary files an App Store app keeps so it loads faster.",
             consequence: "The app rebuilds them when needed. Quit it first.",
             suggest: true, minSize: 10_000_000, group: "sandbox-caches", member: .app(2), icon: "archivebox"),
        Rule(id: "group-container-caches", matcher: .path("Library/Group Containers/*/Library/Caches"), category: .safe,
             title: "Shared app cache", reason: "Temporary files shared by a family of apps.",
             consequence: "The apps rebuild them when needed. Quit them first.",
             suggest: true, minSize: 10_000_000, group: "sandbox-caches", member: .component(2), icon: "archivebox"),
        Rule(id: "mail-downloads", matcher: .path("Library/Containers/com.apple.mail/Data/Library/Mail Downloads"),
             category: .safe, title: "Mail attachment copies",
             reason: "Copies of attachments you opened from Mail. The originals stay in your email.",
             consequence: "Nothing is lost — Mail makes a fresh copy when you open an attachment again.",
             suggest: true, minSize: 10_000_000, member: .fixed("Mail Downloads"), apps: ["com.apple.mail"], icon: "paperclip"),
        Rule(id: "ios-updates-iphone", matcher: .path("Library/iTunes/iPhone Software Updates"), category: .safe,
             title: "iPhone update files", reason: "Firmware files downloaded to update or restore an iPhone.",
             consequence: "Finder downloads them again if you update or restore that device.",
             suggest: true, group: "ios-updates", icon: "iphone"),
        Rule(id: "ios-updates-ipad", matcher: .path("Library/iTunes/iPad Software Updates"), category: .safe,
             title: "iPad update files", reason: "Firmware files downloaded to update or restore an iPad.",
             consequence: "Finder downloads them again if you update or restore that device.",
             suggest: true, group: "ios-updates", icon: "ipad"),
        Rule(id: "ios-updates-ipod", matcher: .path("Library/iTunes/iPod Software Updates"), category: .safe,
             title: "iPod update files", reason: "Firmware files downloaded to update or restore an iPod.",
             consequence: "Finder downloads them again if you update or restore that device.",
             suggest: true, group: "ios-updates", icon: "ipod"),
        Rule(id: "ios-backups", matcher: .path("Library/Application Support/MobileSync/Backup/*"), category: .review,
             title: "iPhone or iPad backup", reason: "A full backup of an iPhone or iPad made with Finder.",
             consequence: "That backup is gone. Keep at least one recent backup unless the device backs up to iCloud.",
             suggest: true, minSize: 50_000_000, group: "ios-backups", member: .iosBackup, icon: "iphone"),
        Rule(id: "spotify", matcher: .path("Library/Application Support/Spotify/PersistentCache"), category: .review,
             title: "Spotify storage",
             reason: "Music Spotify cached for quick playback, including songs downloaded for offline listening.",
             consequence: "Spotify streams songs again, and downloaded playlists may need to download again.",
             suggest: true, member: .fixed("Spotify storage"), apps: ["com.spotify.client"], icon: "music.note"),
        Rule(id: "chrome-ai", matcher: .path("Library/Application Support/Google/Chrome/OptGuideOnDeviceModel"),
             category: .review, title: "Chrome's on-device AI model",
             reason: "A model Chrome downloads for its built-in AI features.",
             consequence: "Chrome downloads it again if those features are on.",
             suggest: true, group: "ai-models", member: .fixed("Chrome on-device AI model"),
             apps: ["com.google.chrome"], icon: "cpu"),
        Rule(id: "adobe-media-cache", matcher: .path("Library/Application Support/Adobe/Common/Media Cache Files"),
             category: .safe, title: "Video editing cache",
             reason: "Preview and audio files Premiere Pro and After Effects generate.",
             consequence: "They're rebuilt when you open a project (which can take a while).",
             suggest: true, group: "media-caches", member: .fixed("Adobe media cache files"), icon: "film"),
        Rule(id: "adobe-media-cache-db", matcher: .path("Library/Application Support/Adobe/Common/Media Cache"),
             category: .safe, title: "Video editing cache",
             reason: "The index of Adobe's media cache.",
             consequence: "It's rebuilt when you open a project.",
             suggest: true, group: "media-caches", member: .fixed("Adobe media cache index"), icon: "film"),
        Rule(id: "whatsapp-media", matcher: .path("Library/Group Containers/group.net.whatsapp.WhatsApp.shared/Message/Media"),
             category: .review, title: "WhatsApp media",
             reason: "Photos, videos and files from your WhatsApp chats.",
             consequence: "They disappear from chats on this Mac unless you saved them somewhere else.",
             suggest: true, group: "chat-media", member: .fixed("WhatsApp media"),
             apps: ["net.whatsapp.whatsapp", "desktop.whatsapp"], icon: "bubble.left.and.bubble.right"),
        Rule(id: "telegram-media", matcher: .path("Library/Group Containers/*.ru.keepcoder.Telegram/*/*/postbox/media"),
             category: .review, title: "Telegram media cache",
             reason: "Photos and videos Telegram saved from your chats.",
             consequence: "Telegram downloads them again from the cloud when you open a chat.",
             suggest: true, group: "chat-media", member: .fixed("Telegram media"),
             apps: ["ru.keepcoder.telegram"], icon: "bubble.left.and.bubble.right"),
        Rule(id: "podcasts", matcher: .path("Library/Group Containers/243LU875E5.groups.com.apple.podcasts/Library/Cache"),
             category: .review, title: "Downloaded podcast episodes",
             reason: "Episodes the Podcasts app downloaded.",
             consequence: "Episodes stream or download again when you play them.",
             suggest: true, member: .fixed("Podcast downloads"), apps: ["com.apple.podcasts"], icon: "mic")
    ] + webCaches

    // MARK: Developer tools

    private static let deviceSupport: [Rule] = ["iOS", "watchOS", "tvOS", "visionOS", "macOS"].map { platform in
        Rule(id: "device-support-\(platform)", matcher: .path("Library/Developer/Xcode/\(platform) DeviceSupport/*"),
             category: .safe, title: "Xcode device support",
             reason: "Debug symbols Xcode copied from a device you connected.",
             consequence: "Xcode copies them again (it takes a few minutes) the next time you debug on that device.",
             suggest: true, group: "device-support", apps: xcode, icon: "iphone")
    }

    private static func devCache(_ id: String, _ path: String, _ title: String) -> Rule {
        Rule(id: id, matcher: .path(path), category: .safe, title: title,
             reason: "Packages and downloads a developer tool keeps to work faster.",
             consequence: "The tool downloads what it needs again, so the next build may take longer.",
             suggest: true, group: "dev-caches", member: .fixed(title), icon: "shippingbox")
    }

    private static func devTool(_ id: String, _ path: String, _ title: String, apps: [String] = []) -> Rule {
        Rule(id: id, matcher: .path(path), category: .review, title: title,
             reason: "Developer SDKs or language versions you installed.",
             consequence: "Tools that depend on them stop working until you reinstall them.",
             suggest: true, minSize: 50_000_000, group: "dev-tools", member: .fixed(title), apps: apps,
             icon: "wrench.and.screwdriver")
    }

    private static func aiModels(_ id: String, _ path: String, _ title: String, apps: [String] = []) -> Rule {
        Rule(id: id, matcher: .path(path), category: .review, title: title,
             reason: "Large AI models downloaded by apps and developer tools.",
             consequence: "You'd have to download them again — often several GB each.",
             suggest: true, minSize: 50_000_000, group: "ai-models", member: .fixed(title), apps: apps, icon: "cpu")
    }

    private static func virtualMachine(_ id: String, _ path: String, _ title: String, apps: [String] = [],
                                       tip: String? = nil) -> Rule {
        Rule(id: id, matcher: .path(path), category: .review, title: title,
             reason: "Disk images for containers, emulators or virtual machines.",
             consequence: "Everything inside those machines is erased.", tip: tip,
             suggest: true, minSize: 50_000_000, group: "virtual-machines", member: .fixed(title), apps: apps,
             icon: "server.rack")
    }

    private static let developer: [Rule] = [
        Rule(id: "xcode-derived-data", matcher: .path("Library/Developer/Xcode/DerivedData"), category: .safe,
             title: "Xcode build files", reason: "Build products and indexes Xcode creates for your projects.",
             consequence: "Xcode rebuilds everything the next time you build, so the first build is slower. Quit Xcode first.",
             suggest: true, member: .fixed("DerivedData"), apps: xcode, icon: "hammer"),
        Rule(id: "xcode-archives", matcher: .path("Library/Developer/Xcode/Archives"), category: .review,
             title: "Xcode archives", reason: "App builds you archived for TestFlight or the App Store.",
             consequence: "You can't re-export these builds or symbolicate their crash reports anymore.",
             suggest: true, member: .fixed("Archives"), apps: xcode, icon: "archivebox"),
        Rule(id: "xcode-docs", matcher: .path("Library/Developer/Xcode/DocumentationCache"), category: .safe,
             title: "Xcode documentation cache", reason: "Documentation Xcode downloaded for Quick Help.",
             consequence: "Xcode downloads it again when needed.",
             suggest: true, member: .fixed("DocumentationCache"), apps: xcode, icon: "book"),
        Rule(id: "xcode-previews", matcher: .path("Library/Developer/Xcode/UserData/Previews"), category: .safe,
             title: "SwiftUI preview data", reason: "Simulators and data Xcode uses to show SwiftUI previews.",
             consequence: "Previews are rebuilt the next time you open them.",
             suggest: true, member: .fixed("Previews"), apps: xcode, icon: "eye"),
        Rule(id: "simulator-caches", matcher: .path("Library/Developer/CoreSimulator/Caches"), category: .safe,
             title: "Simulator caches", reason: "Caches the iOS Simulator rebuilds by itself.",
             consequence: "They're rebuilt automatically.",
             suggest: true, member: .fixed("CoreSimulator caches"), apps: ["com.apple.iphonesimulator"], icon: "iphone"),
        Rule(id: "simulator-devices", matcher: .path("Library/Developer/CoreSimulator/Devices"), category: .review,
             title: "Simulator devices", reason: "Every simulator, with the apps and data you installed on it.",
             consequence: "All simulators are removed. Xcode recreates them, but you'll need to reinstall your test apps.",
             tip: "Xcode › Window › Devices and Simulators can delete just the old ones.",
             suggest: true, minSize: 50_000_000, member: .fixed("Simulator devices"),
             apps: xcode + ["com.apple.iphonesimulator"], icon: "iphone"),
        Rule(id: "xctest-devices", matcher: .path("Library/Developer/XCTestDevices"), category: .safe,
             title: "Test simulator copies", reason: "Temporary simulator copies made while running tests.",
             consequence: "Xcode makes new ones the next time you test.",
             suggest: true, member: .fixed("XCTestDevices"), apps: xcode, icon: "iphone"),
        devCache("npm-cache", ".npm/_cacache", "npm cache"),
        devCache("yarn-cache", ".yarn/berry/cache", "Yarn cache"),
        devCache("gradle-cache", ".gradle/caches", "Gradle cache"),
        devCache("gradle-wrapper", ".gradle/wrapper/dists", "Gradle downloads"),
        devCache("maven-repository", ".m2/repository", "Maven packages"),
        devCache("cargo-registry", ".cargo/registry", "Rust crate cache"),
        devCache("cargo-git", ".cargo/git", "Rust git checkouts"),
        devCache("go-modules", "go/pkg/mod", "Go module cache"),
        devCache("pub-cache", ".pub-cache", "Dart & Flutter packages"),
        devCache("cocoapods-repos", ".cocoapods/repos", "CocoaPods specs"),
        devCache("conda-mini", "miniconda3/pkgs", "Conda package cache"),
        devCache("conda-ana", "anaconda3/pkgs", "Conda package cache"),
        devCache("conda-forge", "miniforge3/pkgs", "Conda package cache"),
        devCache("conda-home", ".conda/pkgs", "Conda package cache"),
        devCache("unity-cache", "Library/Unity/cache", "Unity cache"),
        Rule(id: "dot-cache", matcher: .path(".cache/*"), category: .safe, title: "Tool cache",
             reason: "Downloads and temporary files kept by command-line tools.",
             consequence: "The tool downloads or rebuilds what it needs.",
             suggest: true, group: "dev-caches", icon: "shippingbox"),
        aiModels("huggingface", ".cache/huggingface", "Hugging Face models"),
        aiModels("torch", ".cache/torch", "PyTorch models"),
        aiModels("lm-studio-cache", ".cache/lm-studio", "LM Studio models"),
        aiModels("lm-studio", ".lmstudio/models", "LM Studio models"),
        aiModels("ollama", ".ollama/models", "Ollama models"),
        devTool("pnpm-store", "Library/pnpm/store", "pnpm package store"),
        devTool("android-sdk", "Library/Android/sdk", "Android SDK", apps: ["com.google.android.studio"]),
        devTool("rustup", ".rustup/toolchains", "Rust toolchains"),
        devTool("nvm", ".nvm/versions", "Node.js versions (nvm)"),
        devTool("pyenv", ".pyenv/versions", "Python versions (pyenv)"),
        virtualMachine("docker", "Library/Containers/com.docker.docker/Data/vms", "Docker Desktop disk",
                       apps: ["com.docker.docker"],
                       tip: "To remove only unused data, use Docker Desktop › Troubleshoot › Clean / Purge data, or run “docker system prune”."),
        virtualMachine("android-avd", ".android/avd", "Android emulators", apps: ["com.google.android.studio"]),
        virtualMachine("orbstack", ".orbstack", "OrbStack data", apps: ["dev.kdrag0n.macvirt"]),
        virtualMachine("colima", ".colima", "Colima machines"),
        virtualMachine("lima", ".lima", "Lima machines"),
        virtualMachine("vagrant", ".vagrant.d/boxes", "Vagrant boxes"),
        virtualMachine("virtualbox", "VirtualBox VMs", "VirtualBox machines", apps: ["org.virtualbox.app.virtualbox"]),
        virtualMachine("parallels", "Parallels", "Parallels machines", apps: ["com.parallels.desktop.console"]),
        virtualMachine("utm", "Library/Containers/com.utmapp.UTM/Data/Documents", "UTM machines", apps: ["com.utmapp.utm"])
    ] + deviceSupport

    // MARK: Found anywhere in your folders

    private static let nameRules: [Rule] = [
        Rule(id: "node-modules", matcher: .name("node_modules"), category: .review, title: "node_modules",
             reason: "Packages downloaded for a JavaScript project.",
             consequence: "Run “npm install” (or yarn / pnpm install) in the project to get them back.",
             suggest: true, minSize: 50_000_000, group: "node-modules", member: .parent, icon: "shippingbox"),
        Rule(id: "python-venv", matcher: .name(".venv"), category: .review, title: "Python environment",
             reason: "A self-contained Python setup for a project.",
             consequence: "Recreate it with “python3 -m venv .venv” and reinstall the requirements.",
             suggest: true, minSize: 50_000_000, group: "python-envs", member: .parent, icon: "terminal")
    ]

    private static let leftover = Rule(
        id: "leftover", matcher: .leftoverContainer, category: .review, title: "Data from a deleted app",
        reason: "This app data belongs to an app mac-a-room couldn't find on your Mac.",
        consequence: "If you reinstall the app later, it starts fresh without its old settings and data.",
        suggest: true, minSize: 20_000_000, group: "leftovers", member: .app(2), icon: "app.dashed")

    // MARK: Groups made of several rules

    static let groups: [String: GroupInfo] = [
        "app-caches": GroupInfo(title: "App caches",
            reason: "Temporary files apps keep so they open and load faster. Apps rebuild them automatically.",
            consequence: "Apps may start a little slower once and re-download things like thumbnails.",
            tip: "Quit the apps first for the cleanest result.", icon: "archivebox"),
        "logs": GroupInfo(title: "Log files",
            reason: "Activity and crash records apps write for troubleshooting.",
            consequence: "Old diagnostic records are gone. Nothing else changes.", icon: "doc.text"),
        "sandbox-caches": GroupInfo(title: "App Store app caches",
            reason: "Temporary files kept by App Store apps and app families.",
            consequence: "The apps rebuild them when needed.", tip: "Quit the apps first.", icon: "archivebox"),
        "web-caches": GroupInfo(title: "Web caches",
            reason: "Cached pages, images and scripts kept by apps built on web technology — Slack, Discord, VS Code, Teams and others.",
            consequence: "The apps download what they need again.", tip: "Quit the apps first.", icon: "globe"),
        "downloads": GroupInfo(title: "Large items in Downloads",
            reason: "Things you downloaded. Installers (.dmg, .pkg, .zip) usually aren't needed once the app is installed.",
            consequence: "They're gone from Downloads. You can download them again if you need them.",
            icon: "arrow.down.circle"),
        "device-support": GroupInfo(title: "Xcode device support",
            reason: "Debug symbols Xcode copied from iPhones and other devices you've connected.",
            consequence: "Xcode copies them again (a few minutes) the next time you debug on that device.",
            icon: "iphone"),
        "ios-updates": GroupInfo(title: "iOS update files",
            reason: "Firmware files downloaded to update or restore a device.",
            consequence: "Finder downloads them again if you need to update or restore.", icon: "iphone"),
        "ios-backups": GroupInfo(title: "iPhone & iPad backups",
            reason: "Full device backups made with Finder.",
            consequence: "Those backups are gone. Keep at least one recent backup unless your devices back up to iCloud.",
            icon: "iphone"),
        "chat-media": GroupInfo(title: "Chat media",
            reason: "Photos, videos and files that chat apps saved on this Mac.",
            consequence: "Media you didn't save elsewhere may disappear from chats on this Mac.",
            icon: "bubble.left.and.bubble.right"),
        "media-caches": GroupInfo(title: "Video editing caches",
            reason: "Preview and audio files that video editors generate.",
            consequence: "They're rebuilt when you open a project (which can take a while).", icon: "film"),
        "dev-caches": GroupInfo(title: "Developer tool caches",
            reason: "Packages and downloads cached by npm, Gradle, Cargo, Go, pip and other tools.",
            consequence: "Tools download what they need again, so the next build may take longer.",
            icon: "shippingbox"),
        "dev-tools": GroupInfo(title: "SDKs & toolchains",
            reason: "Developer SDKs and language versions you installed.",
            consequence: "Tools that depend on them stop working until you reinstall them.",
            icon: "wrench.and.screwdriver"),
        "ai-models": GroupInfo(title: "Downloaded AI models",
            reason: "Large AI models downloaded by apps and developer tools.",
            consequence: "You'd have to download them again — often several GB each.", icon: "cpu"),
        "virtual-machines": GroupInfo(title: "Virtual machines & emulators",
            reason: "Disk images for Docker, emulators and virtual machines.",
            consequence: "Everything inside those machines is erased.",
            tip: "If you can, remove them from the app that created them instead.", icon: "server.rack"),
        "node-modules": GroupInfo(title: "node_modules folders",
            reason: "Packages downloaded for JavaScript projects.",
            consequence: "Run “npm install” (or yarn / pnpm install) in a project to get them back.",
            icon: "shippingbox"),
        "python-envs": GroupInfo(title: "Python virtual environments",
            reason: "Self-contained Python setups for projects.",
            consequence: "Recreate them with “python3 -m venv .venv” and reinstall the requirements.",
            icon: "terminal"),
        "leftovers": GroupInfo(title: "Data from apps you've deleted",
            reason: "App data that belongs to apps mac-a-room couldn't find on your Mac.",
            consequence: "If you reinstall one of these apps, it starts fresh without its old settings and data.",
            icon: "app.dashed")
    ]
}
