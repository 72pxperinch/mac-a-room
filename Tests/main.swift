import Foundation
import Darwin

// Self-tests for mac-a-room's engine. Build with:
//   xcrun swiftc -O Sources/Core/*.swift Tests/main.swift -o build/mac-a-room-tests
// and run with a scratch folder:  build/mac-a-room-tests <scratch-dir> [--real]

var failures = 0

func check(_ condition: Bool, _ message: String) {
    if condition {
        print("  ✓ \(message)")
    } else {
        failures += 1
        print("  ✗ FAILED: \(message)")
    }
}

func section(_ title: String) { print("\n▸ \(title)") }

func shell(_ command: String) -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", command]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try? process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
}

func duBytes(_ path: String) -> Int64 {
    let output = shell("du -sk '\(path)' 2>/dev/null | tail -1 | cut -f1")
    return (Int64(output) ?? 0) * 1024
}

func checkInvariants(_ node: FileNode) -> Bool {
    if node.isContainer && !node.children.isEmpty {
        let sum = node.children.reduce(Int64(0)) { $0 + $1.size }
        if sum != node.size {
            print("    size mismatch at \(node.path): children \(sum) vs \(node.size)")
            return false
        }
        for index in 1..<max(node.children.count, 1) where node.children[index - 1].size < node.children[index].size {
            print("    children not sorted at \(node.path)")
            return false
        }
        for child in node.children where child.parent !== node {
            print("    broken parent link at \(child.path)")
            return false
        }
    }
    return node.children.allSatisfy(checkInvariants)
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    print("usage: mac-a-room-tests <scratch-dir> [--real]")
    exit(2)
}
let scratch = arguments[1]
let runReal = arguments.contains("--real")
let fm = FileManager.default

// MARK: Treemap layout

section("Treemap layout")
do {
    let values: [Double] = [500, 300, 120, 80, 50, 30, 10, 5, 3, 1]
    let rect = CGRect(x: 10, y: 20, width: 400, height: 300)
    let rects = Squarify.layout(values, in: rect)
    let total = values.reduce(0, +)
    var proportional = true
    var inside = true
    var overlapping = false
    for (index, frame) in rects.enumerated() {
        let expected = values[index] / total * Double(rect.width * rect.height)
        if abs(Double(frame.width * frame.height) - expected) > expected * 0.01 + 0.5 { proportional = false }
        if !rect.insetBy(dx: -0.01, dy: -0.01).contains(frame) { inside = false }
    }
    for i in rects.indices {
        for j in rects.indices where j > i
            && rects[i].insetBy(dx: 0.01, dy: 0.01).intersects(rects[j].insetBy(dx: 0.01, dy: 0.01)) {
            overlapping = true
        }
    }
    check(proportional, "box areas match their sizes")
    check(inside, "boxes stay inside the frame")
    check(!overlapping, "boxes don't overlap")
    let worst = rects.map { max($0.width / $0.height, $0.height / $0.width) }.max() ?? 0
    check(worst < 12, "boxes are reasonably square (worst ratio \(String(format: "%.1f", worst)))")
}

// MARK: Scanner on a fixture

section("Scanner on a test folder")
let fixture = scratch + "/fixture"
try? fm.removeItem(atPath: fixture)
func write(_ relativePath: String, bytes: Int) {
    let path = fixture + "/" + relativePath
    try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    fm.createFile(atPath: path, contents: Data(repeating: 7, count: bytes))
}
write("a/big1.bin", bytes: 3_000_000)
write("a/big2.bin", bytes: 2_000_000)
write("a/b/c/d/deep.bin", bytes: 1_500_000)
for index in 0..<200 { write("many/file\(index).txt", bytes: 8_192) }
write("target.bin", bytes: 2_000_000)
_ = link(fixture + "/target.bin", fixture + "/a/hardlink.bin")
_ = symlink(fixture + "/a/big1.bin", fixture + "/symlink.bin")
write("Foo.app/Contents/MacOS/foo", bytes: 1_200_000)
write("locked/secret.bin", bytes: 1_000_000)
try? fm.createDirectory(atPath: fixture + "/empty", withIntermediateDirectories: true)
write("sparse.bin", bytes: 1)
if let handle = FileHandle(forWritingAtPath: fixture + "/sparse.bin") {
    handle.seek(toFileOffset: 50_000_000)
    handle.write(Data([1]))
    handle.closeFile()
}
chmod(fixture + "/locked", 0)

let fixtureScan = DiskScanner(rootPath: fixture).run()
let expected = duBytes(fixture) // measured while the folder is still unreadable, like the scan
chmod(fixture + "/locked", 0o755)
let difference = abs(fixtureScan.root.size - expected)
print("    scanner: \(fixtureScan.root.size) bytes, du: \(expected) bytes")
check(difference <= max(expected / 100, 200_000), "total matches du (difference \(difference) bytes)")
check(fixtureScan.skipped.contains { $0.path.hasSuffix("/locked") && $0.isPermissionProblem },
      "unreadable folder is reported as skipped")
check(checkInvariants(fixtureScan.root), "every folder's children add up and are sorted")
let hardLinked = [fixtureScan.root.descendant(atPath: fixture + "/target.bin"),
                  fixtureScan.root.descendant(atPath: fixture + "/a/hardlink.bin")].compactMap { $0 }
check(hardLinked.count == 1, "a hard-linked file is counted once")
check(fixtureScan.root.descendant(atPath: fixture + "/Foo.app")?.kind == .package, "apps are recognised as packages")
check((fixtureScan.root.descendant(atPath: fixture + "/sparse.bin")?.size ?? 0) < 1_000_000,
      "sparse files count only the space they really use")
check(fixtureScan.root.descendant(atPath: fixture + "/many")?.children.first?.isAggregate == true,
      "small files are folded into a 'smaller items' block")
check(fixtureScan.root.fileCount == 200 + 8, "file count is right (\(fixtureScan.root.fileCount))")

// MARK: Scanner on real folders (read-only)

if runReal {
    section("Scanner vs du on real folders (read-only)")
    for path in ["/Applications", NSHomeDirectory() + "/Library/Caches", "/usr"] {
        guard fm.fileExists(atPath: path) else { continue }
        let start = Date()
        let scan = DiskScanner(rootPath: path).run()
        let seconds = Date().timeIntervalSince(start)
        let duStart = Date()
        let reference = duBytes(path)
        let duSeconds = Date().timeIntervalSince(duStart)
        let gap = reference > 0 ? Double(abs(scan.root.size - reference)) / Double(reference) * 100 : 0
        print(String(format: "    %@: mac-a-room %@ in %.1fs (%d files) · du %@ in %.1fs · gap %.2f%%",
                     path, Fmt.bytes(scan.root.size), seconds, scan.fileCount, Fmt.bytes(reference), duSeconds, gap))
        check(gap < 2.0, "\(path) matches du within 2%")
        check(checkInvariants(scan.root), "\(path) tree is consistent")
    }
}

// MARK: Classifier

section("Classification and suggestions")
let home = "/Users/tester"
func dir(_ name: String, _ children: [FileNode]) -> FileNode {
    let node = FileNode(name: name, kind: PackageDetector.isPackage(name) ? .package : .directory)
    for child in children {
        child.parent = node
        node.children.append(child)
        node.size += child.size
        node.fileCount += child.fileCount
    }
    return node
}
func file(_ name: String, _ megabytes: Double) -> FileNode {
    FileNode(name: name, kind: .file, size: Int64(megabytes * 1_000_000), fileCount: 1)
}

let tree = dir(home, [
    dir("Library", [
        dir("Caches", [
            dir("com.spotify.client", [file("data", 300)]),
            dir("CloudKit", [file("db", 200)]),
            dir("tiny", [file("x", 2)])
        ]),
        dir("Developer", [dir("Xcode", [dir("DerivedData", [file("Build", 5_000)])])]),
        dir("Containers", [
            dir("com.removed.app", [dir("Data", [file("stuff", 100)])]),
            dir("com.apple.Notes", [dir("Data", [file("notes", 100)])]),
            dir("com.installed.app", [dir("Data", [dir("Library", [dir("Caches", [file("c", 60)])]), file("docs", 40)])])
        ]),
        dir("Application Support", [
            dir("Slack", [dir("Cache", [file("c", 80)]), file("db", 30)]),
            dir("MobileSync", [dir("Backup", [dir("00008110-ABC", [file("Manifest.db", 4_000)])])])
        ])
    ]),
    dir("Downloads", [file("big.dmg", 500), file("small.txt", 1)]),
    dir("Documents", [
        dir("proj", [dir("node_modules", [file("a", 100), dir("node_modules", [file("b", 100)])]), file("index.js", 1)]),
        file("taxes.pdf", 40)
    ]),
    dir(".cache", [dir("huggingface", [file("model", 2_000)]), dir("pip", [file("wheels", 300)])]),
    dir(".vscode", [dir("extensions", [dir("node_modules", [file("x", 90)])])])
])
tree.sortRecursively()

let inventory = AppInventory(useLaunchServices: false, installed: ["com.installed.app": "Installed", "com.tinyspeck.slackmacgap": "Slack"])
let groups = Classifier(home: home, inventory: inventory).classify(root: tree)
func group(containing path: String) -> CleanupGroup? {
    groups.first { $0.items.contains { $0.path == home + "/" + path } }
}
func node(_ path: String) -> FileNode? { tree.descendant(atPath: home + "/" + path) }

check(group(containing: "Library/Caches/com.spotify.client")?.id == "app-caches", "Spotify cache is a safe app cache")
check(group(containing: "Library/Caches/com.spotify.client")?.items.first?.title == "Spotify", "cache is named after its app")
check(group(containing: "Library/Caches/CloudKit") == nil && node("Library/Caches/CloudKit")?.category == .keep,
      "iCloud's cache is left alone")
check(group(containing: "Library/Caches/tiny") == nil, "tiny caches aren't suggested")
check(group(containing: "Library/Developer/Xcode/DerivedData")?.category == .safe, "Xcode DerivedData is safe")
check(group(containing: "Downloads/big.dmg")?.id == "downloads", "big downloads are suggested for review")
check(group(containing: "Downloads/small.txt") == nil, "small downloads are not suggested")
check(group(containing: "Documents/proj/node_modules")?.id == "node-modules", "node_modules is suggested")
check(group(containing: "Documents/proj/node_modules")?.items.first?.title == "proj", "node_modules is named after its project")
check(group(containing: "Documents/proj/node_modules/node_modules") == nil, "nested node_modules isn't double counted")
check(group(containing: ".vscode/extensions/node_modules") == nil, "node_modules inside tool folders is left alone")
check(group(containing: ".cache/huggingface")?.id == "ai-models", "AI models are grouped for review")
check(group(containing: ".cache/pip")?.id == "dev-caches", "pip cache is a safe developer cache")
check(group(containing: "Library/Containers/com.removed.app")?.id == "leftovers", "data from a deleted app is found")
check(group(containing: "Library/Containers/com.apple.Notes") == nil, "Apple's own app data is not a leftover")
check(group(containing: "Library/Containers/com.installed.app") == nil, "installed app data is not a leftover")
check(group(containing: "Library/Containers/com.installed.app/Data/Library/Caches")?.id == "sandbox-caches",
      "caches inside an app container are suggested")
check(group(containing: "Library/Application Support/Slack/Cache")?.id == "web-caches", "Slack's web cache is suggested")
check(group(containing: "Library/Application Support/Slack/Cache")?.items.first?.bundleIDs.contains("com.tinyspeck.slackmacgap") == true,
      "Slack's cache knows which app to quit")
check(group(containing: "Library/Application Support/MobileSync/Backup/00008110-ABC")?.category == .review,
      "iPhone backups need review")
check(node("Documents")?.category == .keep && node("Documents/taxes.pdf")?.category == .keep, "your documents are kept")
check(node("Library/Caches/com.spotify.client/data")?.category == .safe, "files inside a cache inherit 'safe'")
let safeLeaves = tree.safeBytes
let expectedSafeMB: Int64 = 300 + 5_000 + 60 + 80 + 300 + 2
check(safeLeaves == expectedSafeMB * 1_000_000, "safe bytes add up (\(Fmt.bytes(safeLeaves)))")
check(groups.first?.category == .safe, "safe groups are listed first")

// MARK: Selection

section("Selection rules")
var selectionGroups = groups
for index in selectionGroups.indices {
    for item in selectionGroups[index].items.indices { selectionGroups[index].items[item].selected = true }
}
let manualParent = CleanupItem(path: home + "/Library/Caches", title: "Caches", size: 502_000_000,
                               category: .safe, bundleIDs: [], ref: NodeRef(nil), selected: true)
selectionGroups.append(CleanupGroup.manual(items: [manualParent]))
let effective = CleanupPlanner.effectiveSelection(selectionGroups)
check(!effective.contains { $0.path.hasPrefix(home + "/Library/Caches/") }, "items inside a selected folder aren't counted twice")
check(effective.contains { $0.path == home + "/Library/Caches" }, "the selected folder itself is kept")
check(CleanupPlanner.hasAncestor(of: "/a/b/c", in: ["/a"]) && !CleanupPlanner.hasAncestor(of: "/ab/c", in: ["/a"]),
      "ancestor check respects folder boundaries")

// MARK: Safety

section("Safety guard")
let realHome = NSHomeDirectory()
for path in ["/", "/Users", "/System/Library/CoreServices", "/Applications", "/Volumes/Backup", realHome,
             realHome + "/Library", realHome + "/Library/Caches", realHome + "/Documents", realHome + "/Desktop/",
             realHome + "/Pictures/Photos Library.photoslibrary/originals/0/x.heic", realHome + "/.Trash/old.zip"] {
    check(SafetyGuard.isProtected(path), "protects \(Fmt.tilde(path))")
}
for path in [realHome + "/Library/Caches/com.spotify.client", realHome + "/Downloads/Xcode.xip",
             realHome + "/Documents/proj/node_modules", "/Applications/Old Game.app"] {
    check(!SafetyGuard.isProtected(path), "allows \(Fmt.tilde(path))")
}

// MARK: Trash round trip

section("Move to Trash and put back")
let victimFolder = scratch + "/trash-test"
try? fm.createDirectory(atPath: victimFolder, withIntermediateDirectories: true)
let victim = victimFolder + "/mac-a-room self-test \(UUID().uuidString.prefix(6)).txt"
fm.createFile(atPath: victim, contents: Data("mac-a-room test file — safe to delete.".utf8))
let outcomes = TrashService.moveToTrash([(path: victim, title: "test", size: 1)])
check(outcomes.first?.succeeded == true, "file moves to the Trash (\(outcomes.first?.error ?? "ok"))")
check(!fm.fileExists(atPath: victim), "original location is empty")
let restore = TrashService.restore(outcomes)
check(restore.restored == 1 && fm.fileExists(atPath: victim), "file can be put back from the Trash")
if restore.restored == 0, let trashed = outcomes.first?.trashedURL {
    print("    note: test file left in the Trash at \(trashed.path)")
}
try? fm.removeItem(atPath: victimFolder)
// A protected path that doesn't exist, so a guard bug could never touch real data.
let protectedOutcome = TrashService.moveToTrash([(path: "/Volumes/mac-a-room-nonexistent-test-disk", title: "disk", size: 0)])
check(protectedOutcome.first?.error?.hasPrefix("mac-a-room protects") == true, "protected folders are refused before anything happens")

try? fm.removeItem(atPath: fixture)
print(failures == 0 ? "\nAll checks passed." : "\n\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)
