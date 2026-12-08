import Foundation
import Darwin

struct ScanProgress: Equatable {
    var files = 0
    var folders = 0
    var bytes: Int64 = 0
    var currentPath = ""
    var elapsed: TimeInterval = 0
}

struct SkippedFolder: Hashable, Identifiable {
    let path: String
    let code: Int32
    var id: String { path }
    var isPermissionProblem: Bool { code == EACCES || code == EPERM }
}

struct ScanResult {
    let root: FileNode
    let rootPath: String
    let skipped: [SkippedFolder]
    let cancelled: Bool
    let duration: TimeInterval
    let fileCount: Int
    let folderCount: Int
}

struct ScanOptions {
    /// Files and folders smaller than this are folded into a "smaller items" block.
    var keepThreshold: Int64 = 1_000_000
    /// At most this many children are kept per folder; the rest are folded.
    var maxChildren = 400
    var threadCount = min(max(ProcessInfo.processInfo.activeProcessorCount, 4), 10)
}

/// Measures a folder tree quickly and read-only.
///
/// Several worker threads walk the tree in parallel using `getattrlistbulk`,
/// which returns names, types and allocated sizes for a whole directory in a
/// single system call. Each folder is finished (sorted and pruned) as soon as
/// all of its subfolders are done, which keeps memory small even for millions
/// of files.
final class DiskScanner {
    private final class Job {
        let node: FileNode
        let path: String
        let parent: Job?
        var pending = 1
        var smallCount = 0
        var smallBytes: Int64 = 0

        init(node: FileNode, path: String, parent: Job?) {
            self.node = node
            self.path = path
            self.parent = parent
        }
    }

    let rootPath: String
    let options: ScanOptions

    private let cond = NSCondition()
    private var stack: [Job] = []
    private var finished = false
    private var cancelled = false
    private var skipped: [SkippedFolder] = []
    private var fileTotal = 0
    private var folderTotal = 0
    private var byteTotal: Int64 = 0
    private var currentPath = ""
    private var started = Date()

    private let linkLock = NSLock()
    private var seenHardLinks = Set<UInt64>()

    init(rootPath: String, options: ScanOptions = ScanOptions()) {
        self.rootPath = DiskScanner.resolve(rootPath)
        self.options = options
    }

    static func resolve(_ path: String) -> String {
        guard let real = realpath(path, nil) else { return (path as NSString).standardizingPath }
        defer { free(real) }
        return String(cString: real)
    }

    func cancel() {
        cond.lock()
        cancelled = true
        cond.broadcast()
        cond.unlock()
    }

    func snapshot() -> ScanProgress {
        cond.lock()
        defer { cond.unlock() }
        return ScanProgress(files: fileTotal, folders: folderTotal, bytes: byteTotal,
                            currentPath: currentPath, elapsed: Date().timeIntervalSince(started))
    }

    /// Blocks until the scan finishes or is cancelled.
    func run() -> ScanResult {
        let root = FileNode(name: rootPath, kind: .directory)
        cond.lock()
        started = Date()
        stack = [Job(node: root, path: rootPath, parent: nil)]
        folderTotal = 1
        cond.unlock()

        let group = DispatchGroup()
        for index in 0..<max(1, options.threadCount) {
            group.enter()
            let thread = Thread { [self] in
                self.workerLoop()
                group.leave()
            }
            thread.name = "mac-a-room scanner \(index + 1)"
            thread.qualityOfService = .userInitiated
            thread.stackSize = 1 << 20
            thread.start()
        }
        group.wait()

        cond.lock()
        defer { cond.unlock() }
        return ScanResult(root: root,
                          rootPath: rootPath,
                          skipped: skipped.sorted { $0.path < $1.path },
                          cancelled: cancelled && !finished,
                          duration: Date().timeIntervalSince(started),
                          fileCount: fileTotal,
                          folderCount: folderTotal)
    }

    // MARK: - Workers

    private func workerLoop() {
        // Measure cloud files (iCloud Drive, Dropbox…) without downloading them.
        _ = setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD,
                           IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        let bufferSize = 128 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 16)
        defer { buffer.deallocate() }

        while true {
            cond.lock()
            while stack.isEmpty && !finished && !cancelled { cond.wait() }
            if finished || cancelled {
                cond.unlock()
                return
            }
            let job = stack.removeLast()
            currentPath = job.path
            cond.unlock()
            process(job, buffer: buffer, bufferSize: bufferSize)
        }
    }

    private func process(_ job: Job, buffer: UnsafeMutableRawPointer, bufferSize: Int) {
        let threshold = options.keepThreshold
        var subfolders: [(name: String, isPackage: Bool)] = []
        var bigFiles: [(name: String, size: Int64, isLink: Bool)] = []
        var hardLinked: [(id: UInt64, name: String, size: Int64)] = []
        var fileCount = 0
        var fileBytes: Int64 = 0
        var smallCount = 0
        var smallBytes: Int64 = 0

        let error = DirectoryReader.read(path: job.path, buffer: buffer, size: bufferSize) { entry in
            if entry.type == .directory {
                // Other disks mounted inside this folder are not part of it.
                if !entry.isMountPoint {
                    subfolders.append((entry.name, PackageDetector.isPackage(entry.name)))
                }
                return
            }
            fileCount += 1
            if entry.type == .regular && entry.linkCount > 1 {
                hardLinked.append((entry.fileID, entry.name, entry.allocSize))
                return
            }
            fileBytes += entry.allocSize
            if entry.allocSize >= threshold {
                bigFiles.append((entry.name, entry.allocSize, entry.type == .symlink))
            } else {
                smallCount += 1
                smallBytes += entry.allocSize
            }
        }

        // A file with several hard links takes space once, like `du` counts it.
        if !hardLinked.isEmpty {
            linkLock.lock()
            for link in hardLinked {
                if seenHardLinks.insert(link.id).inserted {
                    fileBytes += link.size
                    if link.size >= threshold {
                        bigFiles.append((link.name, link.size, false))
                    } else {
                        smallCount += 1
                        smallBytes += link.size
                    }
                } else {
                    smallCount += 1
                }
            }
            linkLock.unlock()
        }

        cond.lock()
        defer { cond.unlock() }

        let node = job.node
        if error != 0 {
            node.flags.insert(subfolders.isEmpty && fileCount == 0 ? .unreadable : .partial)
            if error != ENOENT && error != ENOTDIR {
                skipped.append(SkippedFolder(path: job.path, code: error))
            }
        }
        node.size += fileBytes
        node.fileCount += fileCount
        job.smallCount += smallCount
        job.smallBytes += smallBytes
        fileTotal += fileCount
        byteTotal += fileBytes

        for file in bigFiles {
            let child = FileNode(name: file.name, kind: file.isLink ? .symlink : .file, size: file.size, fileCount: 1)
            child.parent = node
            node.children.append(child)
        }

        if !cancelled && !subfolders.isEmpty {
            let prefix = job.path == "/" ? "/" : job.path + "/"
            for folder in subfolders {
                let child = FileNode(name: folder.name, kind: folder.isPackage ? .package : .directory)
                child.parent = node
                node.children.append(child)
                stack.append(Job(node: child, path: prefix + folder.name, parent: job))
                job.pending += 1
            }
            folderTotal += subfolders.count
            cond.broadcast()
        }
        complete(job)
    }

    /// Marks one unit of work on `job` as done and finishes every folder whose
    /// subfolders are all measured. Must be called with `cond` held.
    private func complete(_ job: Job) {
        var current: Job? = job
        while let item = current {
            item.pending -= 1
            guard item.pending == 0 else { return }
            finalize(item)
            guard let parent = item.parent else {
                finished = true
                cond.broadcast()
                return
            }
            parent.node.size += item.node.size
            parent.node.fileCount += item.node.fileCount
            current = parent
        }
    }

    /// Sorts a finished folder's children and folds the small ones into one block.
    private func finalize(_ job: Job) {
        let node = job.node
        var children = node.children
        children.sort { $0.size > $1.size }

        var kept: [FileNode] = []
        kept.reserveCapacity(min(children.count, options.maxChildren) + 1)
        var foldedCount = job.smallCount
        var foldedBytes = job.smallBytes
        var foldedFiles = job.smallCount

        for child in children {
            if child.size >= options.keepThreshold && kept.count < options.maxChildren {
                kept.append(child)
            } else {
                foldedCount += 1
                foldedBytes += child.size
                foldedFiles += child.isContainer ? child.fileCount : 1
                child.parent = nil
            }
        }

        if foldedBytes > 0 {
            let bucket = FileNode(name: "\(Fmt.count(foldedCount)) smaller items",
                                  kind: .aggregate, size: foldedBytes, fileCount: foldedFiles)
            bucket.parent = node
            kept.append(bucket)
            kept.sort { $0.size > $1.size }
        }
        node.children = kept
    }
}

// MARK: - Reading directories

enum EntryType {
    case regular
    case directory
    case symlink
    case other
}

struct DirEntry {
    var name: String
    var type: EntryType
    var allocSize: Int64
    var linkCount: UInt32
    var fileID: UInt64
    var isMountPoint: Bool
}

enum DirectoryReader {
    private static let cmnName: UInt32 = 0x0000_0001
    private static let cmnObjType: UInt32 = 0x0000_0008
    private static let cmnFileID: UInt32 = 0x0200_0000
    private static let cmnError: UInt32 = 0x2000_0000
    private static let cmnReturnedAttrs: UInt32 = 0x8000_0000
    private static let dirMountStatus: UInt32 = 0x0000_0004
    private static let fileLinkCount: UInt32 = 0x0000_0001
    private static let fileAllocSize: UInt32 = 0x0000_0004
    private static let mountPointOrTrigger: UInt32 = 0x0000_0003

    /// Calls `body` for every entry of the directory at `path`.
    /// Returns 0 on success or an `errno` value.
    static func read(path: String, buffer: UnsafeMutableRawPointer, size: Int, _ body: (DirEntry) -> Void) -> Int32 {
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return errno }
        defer { close(fd) }

        var request = attrlist()
        request.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        request.commonattr = cmnReturnedAttrs | cmnName | cmnError | cmnObjType | cmnFileID
        request.dirattr = dirMountStatus
        request.fileattr = fileLinkCount | fileAllocSize

        while true {
            let count = withUnsafeMutablePointer(to: &request) {
                getattrlistbulk(fd, $0, buffer, size, 0)
            }
            if count == 0 { return 0 }
            if count < 0 {
                let code = errno
                if code == EINTR { continue }
                if code == ENOTSUP || code == EINVAL { return readSlowly(path: path, body) }
                return code
            }
            var cursor = UnsafeRawPointer(buffer)
            for _ in 0..<Int(count) {
                let length = Int(cursor.loadUnaligned(as: UInt32.self))
                if length <= 0 { break }
                parseEntry(cursor, body)
                cursor += length
            }
        }
    }

    private static func parseEntry(_ start: UnsafeRawPointer, _ body: (DirEntry) -> Void) {
        var field = start + 4
        let common = field.loadUnaligned(as: UInt32.self)
        let dirAttrs = field.loadUnaligned(fromByteOffset: 8, as: UInt32.self)
        let fileAttrs = field.loadUnaligned(fromByteOffset: 12, as: UInt32.self)
        field += 20 // attribute_set_t

        if common & cmnError != 0 {
            let error = field.loadUnaligned(as: UInt32.self)
            field += 4
            if error != 0 { return }
        }
        guard common & cmnName != 0 else { return }
        let nameOffset = Int(field.loadUnaligned(as: Int32.self))
        let nameLength = Int(field.loadUnaligned(fromByteOffset: 4, as: UInt32.self))
        let namePointer = (field + nameOffset).assumingMemoryBound(to: UInt8.self)
        let name = String(decoding: UnsafeBufferPointer(start: namePointer, count: max(nameLength - 1, 0)), as: UTF8.self)
        field += 8

        var objectType: UInt32 = 0
        if common & cmnObjType != 0 {
            objectType = field.loadUnaligned(as: UInt32.self)
            field += 4
        }
        var fileID: UInt64 = 0
        if common & cmnFileID != 0 {
            fileID = field.loadUnaligned(as: UInt64.self)
            field += 8
        }
        var mountStatus: UInt32 = 0
        if dirAttrs & dirMountStatus != 0 {
            mountStatus = field.loadUnaligned(as: UInt32.self)
            field += 4
        }
        var linkCount: UInt32 = 1
        if fileAttrs & fileLinkCount != 0 {
            linkCount = field.loadUnaligned(as: UInt32.self)
            field += 4
        }
        var allocated: Int64 = 0
        if fileAttrs & fileAllocSize != 0 {
            allocated = field.loadUnaligned(as: Int64.self)
            field += 8
        }

        let type: EntryType
        switch objectType {
        case 1: type = .regular
        case 2: type = .directory
        case 5: type = .symlink
        default: type = .other
        }
        if name.isEmpty || name == "." || name == ".." { return }
        body(DirEntry(name: name, type: type, allocSize: max(allocated, 0), linkCount: linkCount,
                      fileID: fileID, isMountPoint: mountStatus & mountPointOrTrigger != 0))
    }

    /// Fallback for file systems that don't support `getattrlistbulk`.
    private static func readSlowly(path: String, _ body: (DirEntry) -> Void) -> Int32 {
        guard let dir = opendir(path) else { return errno }
        defer { closedir(dir) }
        var parentInfo = stat()
        _ = lstat(path, &parentInfo)
        let prefix = path == "/" ? "/" : path + "/"
        while let entry = readdir(dir) {
            let name = withUnsafePointer(to: entry.pointee.d_name) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) }
            }
            if name == "." || name == ".." { continue }
            var info = stat()
            guard lstat(prefix + name, &info) == 0 else { continue }
            let format = info.st_mode & S_IFMT
            let type: EntryType
            switch format {
            case S_IFREG: type = .regular
            case S_IFDIR: type = .directory
            case S_IFLNK: type = .symlink
            default: type = .other
            }
            body(DirEntry(name: name, type: type, allocSize: Int64(info.st_blocks) * 512,
                          linkCount: UInt32(info.st_nlink), fileID: UInt64(info.st_ino),
                          isMountPoint: type == .directory && info.st_dev != parentInfo.st_dev))
        }
        return 0
    }
}

/// Folders that Finder shows as a single item (apps, photo libraries…).
enum PackageDetector {
    private static let extensions: Set<String> = [
        "app", "appex", "bundle", "framework", "plugin", "kext", "xpc", "dsym",
        "photoslibrary", "photolibrary", "migratedphotolibrary", "aplibrary",
        "musiclibrary", "tvlibrary", "imovielibrary", "theater", "fcpbundle",
        "logicx", "band", "xcarchive", "xcodeproj", "xcworkspace", "playground",
        "rtfd", "pages", "numbers", "key", "sparsebundle", "sparseimage", "pvm", "utm", "vmwarevm"
    ]

    static func isPackage(_ name: String) -> Bool {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return false }
        return extensions.contains(name[name.index(after: dot)...].lowercased())
    }
}
