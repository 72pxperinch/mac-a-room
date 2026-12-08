import Foundation

/// Lets a cleanup item find its node in the tree without keeping it alive.
final class NodeRef {
    weak var node: FileNode?
    init(_ node: FileNode?) { self.node = node }
}

enum TriState {
    case off
    case mixed
    case on
}

struct CleanupItem: Identifiable {
    let path: String
    let title: String
    let size: Int64
    let category: Category
    /// Apps that should be quit before this item is removed.
    let bundleIDs: [String]
    let ref: NodeRef
    var selected = false
    var id: String { path }
}

struct CleanupGroup: Identifiable {
    let id: String
    let title: String
    let icon: String
    let category: Category
    let reason: String
    let consequence: String
    let tip: String?
    let isManual: Bool
    var items: [CleanupItem]

    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
    var selectedSize: Int64 { items.reduce(0) { $0 + ($1.selected ? $1.size : 0) } }

    var selectionState: TriState {
        let selected = items.reduce(0) { $0 + ($1.selected ? 1 : 0) }
        if selected == 0 { return .off }
        return selected == items.count ? .on : .mixed
    }

    static let manualID = "added-by-you"

    static func manual(items: [CleanupItem]) -> CleanupGroup {
        CleanupGroup(id: manualID, title: "Added by you", icon: "hand.point.up.left",
                     category: .review,
                     reason: "Things you picked yourself on the map. Double-check them before you continue.",
                     consequence: "They go to the Trash, so you can put them back until you empty it.",
                     tip: nil, isManual: true, items: items)
    }
}

enum CleanupPlanner {
    /// The selected items, without any item whose folder is also selected
    /// (so nothing is counted or trashed twice).
    static func effectiveSelection(_ groups: [CleanupGroup]) -> [CleanupItem] {
        var byPath: [String: CleanupItem] = [:]
        for group in groups {
            for item in group.items where item.selected { byPath[item.path] = item }
        }
        var kept: [CleanupItem] = []
        var keptPaths = Set<String>()
        for path in byPath.keys.sorted() {
            if hasAncestor(of: path, in: keptPaths) { continue }
            keptPaths.insert(path)
            if let item = byPath[path] { kept.append(item) }
        }
        return kept.sorted { $0.size > $1.size }
    }

    static func hasAncestor(of path: String, in paths: Set<String>) -> Bool {
        var current = Substring(path)
        while let slash = current.lastIndex(of: "/") {
            current = current[..<slash]
            if current.isEmpty { return paths.contains("/") }
            if paths.contains(String(current)) { return true }
        }
        return false
    }

    static func sort(_ groups: inout [CleanupGroup]) {
        groups.sort { lhs, rhs in
            if lhs.isManual != rhs.isManual { return !lhs.isManual }
            if lhs.category != rhs.category { return lhs.category < rhs.category }
            return lhs.totalSize > rhs.totalSize
        }
    }
}

// MARK: - Explanations

struct Explanation {
    let title: String
    let reason: String
    let consequence: String
    let tip: String?
    let category: Category
    /// True when the node is inside a recognised folder rather than being one.
    let inherited: Bool
}

enum Explainer {
    static func explain(_ node: FileNode) -> Explanation {
        if node.isAggregate {
            return Explanation(title: "Smaller items",
                               reason: "Many files and folders under 1 MB each, grouped together to keep the map readable.",
                               consequence: "Reveal the folder in Finder to see them one by one.",
                               tip: nil, category: node.category, inherited: true)
        }
        let index = Int(node.ruleIndex)
        if index >= 0 && index < RuleBook.all.count {
            let rule = RuleBook.all[index]
            return Explanation(title: rule.title, reason: rule.reason, consequence: rule.consequence,
                               tip: rule.tip, category: node.category, inherited: !node.hasOwnRule)
        }
        if node.isRoot {
            return Explanation(title: "Scanned folder",
                               reason: "Everything mac-a-room measured in this scan.",
                               consequence: "Pick something inside it to see what it is and whether it's safe to remove.",
                               tip: nil, category: .keep, inherited: false)
        }
        return Explanation(title: "Not recognised",
                           reason: "mac-a-room doesn't know what this is, so it suggests keeping it.",
                           consequence: "Look inside before removing anything. Items you remove go to the Trash, so you can put them back.",
                           tip: nil, category: .keep, inherited: false)
    }
}

// MARK: - Rankings

enum Insights {
    /// Biggest folders up to `maxDepth` levels below the root (like `du -d 3`).
    static func largestFolders(in root: FileNode, maxDepth: Int = 3, limit: Int = 25) -> [FileNode] {
        var found: [FileNode] = []
        func walk(_ node: FileNode, depth: Int) {
            for child in node.children where child.isContainer {
                found.append(child)
                if depth < maxDepth && child.kind == .directory { walk(child, depth: depth + 1) }
            }
        }
        walk(root, depth: 1)
        return Array(found.sorted { $0.size > $1.size }.prefix(limit))
    }

    /// Biggest single files anywhere (not looking inside apps or photo libraries).
    static func largestFiles(in root: FileNode, limit: Int = 15) -> [FileNode] {
        var files: [FileNode] = []
        var stack = [root]
        while let node = stack.popLast() {
            for child in node.children {
                if child.kind == .file {
                    files.append(child)
                } else if child.kind == .directory {
                    stack.append(child)
                }
            }
        }
        return Array(files.sorted { $0.size > $1.size }.prefix(limit))
    }
}
