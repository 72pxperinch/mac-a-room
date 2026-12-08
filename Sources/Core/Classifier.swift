import Foundation
import Darwin

/// Colours a scanned tree (safe / review / keep) and collects cleanup suggestions.
///
/// Rules are matched with a small trie of path components, so only folders
/// on a known path (like ~/Library/Caches/…) are compared against rules.
final class Classifier {
    private final class TrieNode {
        var exact: [String: TrieNode] = [:]
        var globs: [(pattern: String, node: TrieNode)] = []
        var rule = -1
        var specificity = -1

        func exactChild(_ key: String) -> TrieNode {
            if let node = exact[key] { return node }
            let node = TrieNode()
            exact[key] = node
            return node
        }

        func globChild(_ pattern: String) -> TrieNode {
            if let entry = globs.first(where: { $0.pattern == pattern }) { return entry.node }
            let node = TrieNode()
            globs.append((pattern, node))
            return node
        }
    }

    private struct Context {
        var active: [TrieNode] = []
        var insideHome = false
        /// When the scan started above the home folder: how many home path components matched so far (-1: off the path).
        var homeDepth = -1
        var namesAllowed = false
        var suggestAllowed = true
        var category: Category = .keep
        var rule: Int32 = -1
    }

    let home: String
    private let homeComponents: [String]
    private let rules: [Rule]
    private let inventory: AppInventory
    private let trieRoot = TrieNode()
    private var nameRules: [String: Int] = [:]
    private var leftoverRule = -1
    private var containerRule = -1

    private var relative: [String] = []
    private var groupItems: [String: [CleanupItem]] = [:]
    private var groupOrder: [String] = []
    private var groupRule: [String: Int] = [:]

    init(home: String = NSHomeDirectory(), inventory: AppInventory = .shared, rules: [Rule] = RuleBook.all) {
        self.home = home
        self.homeComponents = home.split(separator: "/").map(String.init)
        self.rules = rules
        self.inventory = inventory

        for (index, rule) in rules.enumerated() {
            switch rule.matcher {
            case .path(let pattern):
                var node = trieRoot
                var specificity = 0
                for component in pattern.split(separator: "/").map({ $0.lowercased() }) {
                    if component.contains("*") || component.contains("?") || component.contains("[") {
                        node = node.globChild(component)
                    } else {
                        node = node.exactChild(component)
                        specificity += 1
                    }
                }
                if node.rule < 0 || specificity > node.specificity {
                    node.rule = index
                    node.specificity = specificity
                }
                if rule.id == "container" { containerRule = index }
            case .name(let name):
                nameRules[name] = index
            case .leftoverContainer:
                leftoverRule = index
            }
        }
    }

    /// Classifies every node under `root` and returns the cleanup suggestions.
    func classify(root: FileNode) -> [CleanupGroup] {
        relative = []
        groupItems = [:]
        groupOrder = []
        groupRule = [:]

        let rootComponents = root.path.split(separator: "/").map(String.init)
        var context = Context()
        if rootComponents.count >= homeComponents.count && Array(rootComponents.prefix(homeComponents.count)) == homeComponents {
            // The scan started at or inside the home folder.
            context.insideHome = true
            relative = Array(rootComponents.dropFirst(homeComponents.count))
            var active = [trieRoot]
            for component in relative {
                active = step(active, component)
                let best = bestRule(in: active)
                if best >= 0 {
                    context.category = rules[best].category
                    context.rule = Int32(best)
                }
            }
            context.active = active
            if let first = relative.first { context.namesAllowed = Classifier.namesAllowed(under: first) }
        } else if homeComponents.count > rootComponents.count
                    && Array(homeComponents.prefix(rootComponents.count)) == rootComponents {
            // The scan started above the home folder (for example the whole disk).
            context.homeDepth = rootComponents.count
        }

        visit(root, context, isRoot: true)
        return makeGroups()
    }

    // MARK: - Walking the tree

    private func visit(_ node: FileNode, _ inherited: Context, isRoot: Bool) {
        var context = inherited
        var pushed = false

        if !isRoot && !node.isAggregate {
            if context.insideHome {
                relative.append(node.name)
                pushed = true
                context.active = context.active.isEmpty ? [] : step(context.active, node.name)
                if relative.count == 1 { context.namesAllowed = Classifier.namesAllowed(under: node.name) }
            } else if context.homeDepth >= 0 {
                let index = context.homeDepth
                if index < homeComponents.count && node.name == homeComponents[index] {
                    context.homeDepth = index + 1
                    if index + 1 == homeComponents.count {
                        context.insideHome = true
                        context.active = [trieRoot]
                    }
                } else {
                    context.homeDepth = -1
                }
            }
        }
        defer { if pushed { relative.removeLast() } }

        var matched = -1
        if context.insideHome && !node.isAggregate && !relative.isEmpty && (pushed || isRoot) {
            matched = bestRule(in: context.active)
            if matched < 0, context.namesAllowed, node.isContainer, let nameRule = nameRules[node.name] {
                matched = nameRule
            }
            if relative.count == 3, relative[0] == "Library", relative[1] == "Containers", leftoverRule >= 0,
               matched < 0 || matched == containerRule, node.isContainer, isLeftover(bundleID: node.name) {
                matched = leftoverRule
            }
        }

        if matched >= 0 {
            let rule = rules[matched]
            context.category = rule.category
            context.rule = Int32(matched)
            node.hasOwnRule = true
            if rule.suggest && context.suggestAllowed && node.size >= rule.minSize && !isRoot {
                addSuggestion(rule: matched, node: node)
                context.suggestAllowed = false
            }
        } else {
            node.hasOwnRule = false
        }
        node.category = context.category
        node.ruleIndex = context.rule

        var safe: Int64 = 0
        var review: Int64 = 0
        var covered: Int64 = 0
        for child in node.children {
            visit(child, context, isRoot: false)
            safe += child.safeBytes
            review += child.reviewBytes
            covered += child.size
        }
        // Bytes not represented by children belong to this node's own category.
        let own = max(node.size - covered, 0)
        switch node.category {
        case .safe: safe += own
        case .review: review += own
        case .keep: break
        }
        node.safeBytes = safe
        node.reviewBytes = review
    }

    private func step(_ active: [TrieNode], _ name: String) -> [TrieNode] {
        var next: [TrieNode] = []
        var lowered: String?
        for node in active where !(node.exact.isEmpty && node.globs.isEmpty) {
            let key = lowered ?? name.lowercased()
            lowered = key
            if let match = node.exact[key] { next.append(match) }
            for glob in node.globs where fnmatch(glob.pattern, key, 0) == 0 {
                next.append(glob.node)
            }
        }
        return next
    }

    private func bestRule(in active: [TrieNode]) -> Int {
        var best = -1
        var bestSpecificity = -1
        for node in active where node.rule >= 0 {
            if node.specificity > bestSpecificity || (node.specificity == bestSpecificity && node.rule < best) {
                best = node.rule
                bestSpecificity = node.specificity
            }
        }
        return best
    }

    /// Project folders like node_modules are only looked for in your own folders,
    /// not inside Library, apps or hidden tool folders.
    private static func namesAllowed(under first: String) -> Bool {
        !(first == "Library" || first == "Applications" || first.hasPrefix("."))
    }

    private func isLeftover(bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        guard id.contains("."), !id.hasPrefix("com.apple.") else { return false }
        return !inventory.isInstalled(bundleID: bundleID)
    }

    // MARK: - Suggestions

    private func addSuggestion(rule index: Int, node: FileNode) {
        let rule = rules[index]
        var bundleIDs = rule.apps
        let title: String

        switch rule.member {
        case .name:
            title = node.name
        case .fixed(let text):
            title = text
        case .component(let position):
            let component = position < relative.count ? relative[position] : node.name
            title = component
            if let id = inventory.bundleID(forAppNamed: component) { bundleIDs.append(id) }
        case .app(let position):
            let component = position < relative.count ? relative[position] : node.name
            if component.contains(".") {
                title = inventory.friendlyName(for: component)
                bundleIDs.append(component.lowercased())
            } else {
                title = component
                if let id = inventory.bundleID(forAppNamed: component) { bundleIDs.append(id) }
            }
        case .parent:
            title = relative.count >= 2 ? relative[relative.count - 2] : node.name
        case .iosBackup:
            title = Classifier.backupTitle(at: node.path)
        }

        let item = CleanupItem(path: node.path, title: title, size: node.size, category: rule.category,
                               bundleIDs: bundleIDs.map { $0.lowercased() }, ref: NodeRef(node))
        let group = rule.groupID
        if groupItems[group] == nil {
            groupItems[group] = []
            groupOrder.append(group)
            groupRule[group] = index
        }
        groupItems[group]?.append(item)
    }

    private func makeGroups() -> [CleanupGroup] {
        var result: [CleanupGroup] = []
        for id in groupOrder {
            guard var items = groupItems[id], !items.isEmpty, let ruleIndex = groupRule[id] else { continue }
            items.sort { $0.size > $1.size }
            let rule = rules[ruleIndex]
            let info = RuleBook.groups[id]
            result.append(CleanupGroup(id: id,
                                       title: info?.title ?? rule.title,
                                       icon: info?.icon ?? rule.icon,
                                       category: rule.category,
                                       reason: info?.reason ?? rule.reason,
                                       consequence: info?.consequence ?? rule.consequence,
                                       tip: info?.tip ?? rule.tip,
                                       isManual: false,
                                       items: items))
        }
        CleanupPlanner.sort(&result)
        return result
    }

    static func backupTitle(at path: String) -> String {
        guard let info = NSDictionary(contentsOfFile: path + "/Info.plist") else { return "Device backup" }
        let device = (info["Device Name"] as? String) ?? (info["Display Name"] as? String) ?? "Device"
        if let date = info["Last Backup Date"] as? Date {
            return "\(device) — backed up \(DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .none))"
        }
        return "\(device) backup"
    }
}
