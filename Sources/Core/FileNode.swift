import Foundation

/// How safe mac-a-room thinks it is to remove something.
enum Category: Int, CaseIterable, Codable, Comparable {
    case safe = 0
    case review = 1
    case keep = 2

    static func < (lhs: Category, rhs: Category) -> Bool { lhs.rawValue < rhs.rawValue }

    var title: String {
        switch self {
        case .safe: return "Safe to remove"
        case .review: return "Review first"
        case .keep: return "Keep"
        }
    }

    var shortTitle: String {
        switch self {
        case .safe: return "Safe"
        case .review: return "Review"
        case .keep: return "Keep"
        }
    }
}

/// One file, folder or "smaller items" bucket in a scanned tree.
///
/// A tree is built by the scanner on background threads and is only touched
/// by the main thread once the scan has finished.
final class FileNode: Identifiable, Hashable {
    enum Kind: UInt8 {
        case directory
        case package
        case file
        case symlink
        /// Many small files and folders folded into one block.
        case aggregate
    }

    struct Flags: OptionSet {
        let rawValue: UInt8
        static let unreadable = Flags(rawValue: 1 << 0)
        static let partial = Flags(rawValue: 1 << 1)
    }

    let name: String
    let kind: Kind
    /// Bytes actually used on disk (allocated size), including everything inside.
    var size: Int64
    /// Number of files inside, counted recursively.
    var fileCount: Int
    var children: [FileNode] = []
    weak var parent: FileNode?
    var flags: Flags = []

    // Filled in by the classifier.
    var category: Category = .keep
    var ruleIndex: Int32 = -1
    var hasOwnRule = false
    var safeBytes: Int64 = 0
    var reviewBytes: Int64 = 0

    init(name: String, kind: Kind, size: Int64 = 0, fileCount: Int = 0) {
        self.name = name
        self.kind = kind
        self.size = size
        self.fileCount = fileCount
    }

    static func == (lhs: FileNode, rhs: FileNode) -> Bool { lhs === rhs }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    var isContainer: Bool { kind == .directory || kind == .package }
    var isAggregate: Bool { kind == .aggregate }
    var isRoot: Bool { parent == nil }
    var keepBytes: Int64 { max(size - safeBytes - reviewBytes, 0) }
    var hasVisibleChildren: Bool { isContainer && !children.isEmpty }

    /// Absolute path. The root node stores its full path as its name,
    /// and a "smaller items" bucket reports the path of its folder.
    var path: String {
        guard let parent else { return name }
        if kind == .aggregate { return parent.path }
        let base = parent.path
        return base == "/" ? "/" + name : base + "/" + name
    }

    var url: URL { URL(fileURLWithPath: path) }

    /// The chain from the root down to (and including) this node.
    var lineage: [FileNode] {
        var chain: [FileNode] = [self]
        var current = parent
        while let node = current {
            chain.append(node)
            current = node.parent
        }
        return chain.reversed()
    }

    var topmostAncestor: FileNode {
        var node = self
        while let next = node.parent { node = next }
        return node
    }

    func isInside(_ other: FileNode) -> Bool {
        var current = parent
        while let node = current {
            if node === other { return true }
            current = node.parent
        }
        return false
    }

    func child(named name: String) -> FileNode? {
        children.first { $0.kind != .aggregate && $0.name == name }
    }

    /// Finds a descendant by absolute path, or nil if it was folded into a "smaller items" block.
    func descendant(atPath target: String) -> FileNode? {
        let base = path
        if target == base { return self }
        let prefix = base == "/" ? "/" : base + "/"
        guard target.hasPrefix(prefix) else { return nil }
        var node: FileNode = self
        for component in target.dropFirst(prefix.count).split(separator: "/") {
            guard let next = node.child(named: String(component)) else { return nil }
            node = next
        }
        return node
    }

    /// Detaches `child` and subtracts its totals from this node and every ancestor.
    func removeChild(_ child: FileNode) {
        guard let index = children.firstIndex(where: { $0 === child }) else { return }
        children.remove(at: index)
        child.parent = nil
        var current: FileNode? = self
        while let node = current {
            node.size = max(node.size - child.size, 0)
            node.fileCount = max(node.fileCount - child.fileCount, 0)
            node.safeBytes = max(node.safeBytes - child.safeBytes, 0)
            node.reviewBytes = max(node.reviewBytes - child.reviewBytes, 0)
            current = node.parent
        }
    }

    func removeAllChildren() {
        for child in children { removeChild(child) }
    }

    /// Sorts children biggest-first, recursively. Used when a tree is built by hand.
    func sortRecursively() {
        children.sort { $0.size > $1.size }
        for child in children where child.isContainer { child.sortRecursively() }
    }
}
