import CoreGraphics
import Foundation

/// Squarified treemap layout (Bruls, Huizing & van Wijk).
/// `values` must be positive and sorted from largest to smallest.
enum Squarify {
    static func layout(_ values: [Double], in rect: CGRect) -> [CGRect] {
        var result = [CGRect](repeating: .zero, count: values.count)
        let total = values.reduce(0, +)
        guard total > 0, rect.width > 0, rect.height > 0 else { return result }

        let scale = Double(rect.width * rect.height) / total
        let areas = values.map { $0 * scale }
        var remaining = rect
        var start = 0

        while start < areas.count {
            let side = Double(min(remaining.width, remaining.height))
            guard side > 0 else { break }
            var end = start + 1
            var rowSum = areas[start]
            var best = worstRatio(sum: rowSum, largest: areas[start], smallest: areas[start], side: side)
            while end < areas.count {
                let candidateSum = rowSum + areas[end]
                let ratio = worstRatio(sum: candidateSum, largest: areas[start], smallest: areas[end], side: side)
                if ratio > best { break }
                best = ratio
                rowSum = candidateSum
                end += 1
            }

            let thickness = rowSum / side
            if remaining.width >= remaining.height {
                // A column on the left.
                var y = Double(remaining.minY)
                for index in start..<end {
                    let height = areas[index] / thickness
                    result[index] = CGRect(x: Double(remaining.minX), y: y, width: thickness, height: height)
                    y += height
                }
                remaining = CGRect(x: remaining.minX + CGFloat(thickness), y: remaining.minY,
                                   width: max(remaining.width - CGFloat(thickness), 0), height: remaining.height)
            } else {
                // A row along the top.
                var x = Double(remaining.minX)
                for index in start..<end {
                    let width = areas[index] / thickness
                    result[index] = CGRect(x: x, y: Double(remaining.minY), width: width, height: thickness)
                    x += width
                }
                remaining = CGRect(x: remaining.minX, y: remaining.minY + CGFloat(thickness),
                                   width: remaining.width, height: max(remaining.height - CGFloat(thickness), 0))
            }
            start = end
        }
        return result
    }

    private static func worstRatio(sum: Double, largest: Double, smallest: Double, side: Double) -> Double {
        let sideSquared = side * side
        let sumSquared = sum * sum
        return max(sideSquared * largest / sumSquared, sumSquared / (sideSquared * smallest))
    }
}

/// One rectangle in the drawn map.
struct TreemapBox {
    /// nil for the "many tiny items" remainder of a folder.
    let node: FileNode?
    /// The folder this box sits in.
    let owner: FileNode
    let rect: CGRect
    let depth: Int
    /// True when the box's own children are drawn inside it.
    var framed: Bool
    /// The colour to draw. A folder drawn as a single box takes the colour of what mostly fills it.
    var category: Category
    let variant: Double
    let foldedCount: Int
    /// Total size of the items folded into the remainder box.
    let foldedBytes: Int64

    var isSoft: Bool { node == nil || node?.isAggregate == true }
    var target: FileNode { node ?? owner }
}

/// Lays out a folder and a few levels of its contents as nested boxes.
enum TreemapBuilder {
    static let maxDepth = 3
    static let headerHeight: CGFloat = 17
    private static let minimumArea: Double = 30

    static func build(focus: FileNode, in rect: CGRect) -> [TreemapBox] {
        var boxes: [TreemapBox] = []
        boxes.reserveCapacity(1024)
        layout(focus, in: rect, depth: 0, into: &boxes)
        return boxes
    }

    private static func layout(_ folder: FileNode, in rect: CGRect, depth: Int, into boxes: inout [TreemapBox]) {
        guard rect.width > 2, rect.height > 2 else { return }
        let children = folder.children.filter { $0.size > 0 }
        let total = children.reduce(Int64(0)) { $0 + $1.size }
        guard total > 0 else { return }

        let bytesToArea = Double(rect.width * rect.height) / Double(total)
        var shown: [FileNode] = []
        var foldedBytes: Int64 = 0
        var foldedCount = 0
        for child in children {
            if Double(child.size) * bytesToArea >= minimumArea && shown.count < 800 {
                shown.append(child)
            } else {
                foldedBytes += child.size
                foldedCount += 1
            }
        }

        var values = shown.map { Double($0.size) }
        if foldedBytes > 0 { values.append(Double(foldedBytes)) }
        let rects = Squarify.layout(values, in: rect)

        for (index, child) in shown.enumerated() {
            let frame = rects[index]
            boxes.append(TreemapBox(node: child, owner: folder, rect: frame, depth: depth, framed: false,
                                    category: child.category, variant: variant(for: child.name), foldedCount: 0, foldedBytes: 0))
            let boxIndex = boxes.count - 1
            if depth + 1 < maxDepth, child.hasVisibleChildren, frame.width >= 40, frame.height >= 34 {
                let header: CGFloat = (frame.height >= 56 && frame.width >= 70) ? headerHeight : 3
                let inner = CGRect(x: frame.minX + 3, y: frame.minY + header,
                                   width: frame.width - 6, height: frame.height - header - 3)
                if inner.width >= 10 && inner.height >= 10 {
                    boxes[boxIndex].framed = true
                    layout(child, in: inner, depth: depth + 1, into: &boxes)
                }
            }
            if !boxes[boxIndex].framed && child.isContainer {
                boxes[boxIndex].category = dominantCategory(of: child)
            }
        }

        if foldedBytes > 0, let frame = rects.last {
            boxes.append(TreemapBox(node: nil, owner: folder, rect: frame, depth: depth, framed: false,
                                    category: folder.category, variant: 0, foldedCount: foldedCount,
                                    foldedBytes: foldedBytes))
        }
    }

    /// The category that makes up most of a folder, so a folder full of caches looks
    /// green on the map even when the folder itself is something mac-a-room keeps.
    static func dominantCategory(of node: FileNode) -> Category {
        guard node.isContainer, node.size > 0 else { return node.category }
        let total = Double(node.size)
        let safe = Double(node.safeBytes)
        let review = Double(node.reviewBytes)
        if safe >= total * 0.5 { return .safe }
        if review >= total * 0.5 { return .review }
        if safe + review >= total * 0.5 { return safe >= review ? .safe : .review }
        return .keep
    }

    /// A stable value in -1...1 so neighbouring boxes get slightly different shades.
    static func variant(for name: String) -> Double {
        var hash: UInt32 = 2_166_136_261
        for byte in name.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return Double(hash % 1000) / 500.0 - 1.0
    }
}
