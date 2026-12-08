import SwiftUI

struct ExploreView: View {
    @EnvironmentObject private var model: AppModel
    @State private var hovered: TreemapBox?

    var body: some View {
        if model.isScanning {
            ScanningPlaceholder()
        } else if let focus = model.focus, model.root != nil {
            VStack(spacing: 0) {
                ExploreHeader(focus: focus)
                Divider()
                HStack(spacing: 0) {
                    TreemapView(hovered: $hovered)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Divider()
                    InspectorView()
                        .frame(width: 310)
                }
                Divider()
                ExploreStatusBar(hovered: hovered, focus: focus)
            }
        } else {
            NeedsScanView(title: "Nothing to explore yet",
                          message: "Scan your home folder to see a map of everything in it, coloured by how safe it is to remove.")
        }
    }
}

struct ExploreHeader: View {
    @EnvironmentObject private var model: AppModel
    let focus: FileNode

    var body: some View {
        let lineage = focus.lineage
        HStack(spacing: 10) {
            Button {
                model.zoomOut()
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(focus.parent == nil)
            .help("Up one level (⌘↑)")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(Array(lineage.enumerated()), id: \.offset) { index, node in
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        let isLast = index == lineage.count - 1
                        Button(Fmt.displayName(node)) {
                            model.focus = node
                            model.selection = nil
                        }
                        .buttonStyle(.plain)
                        .font(isLast ? .body.weight(.semibold) : .body)
                        .foregroundStyle(isLast ? .primary : .secondary)
                        .disabled(isLast)
                    }
                }
            }

            Text(Fmt.bytes(focus.size)).monospacedDigit().foregroundStyle(.secondary)
            Divider().frame(height: 16)
            HStack(spacing: 12) {
                if focus.safeBytes > 0 { LegendChip(category: .safe, bytes: focus.safeBytes) }
                if focus.reviewBytes > 0 { LegendChip(category: .review, bytes: focus.reviewBytes) }
                if focus.keepBytes > 0 { LegendChip(category: .keep, bytes: focus.keepBytes) }
            }
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

struct ExploreStatusBar: View {
    let hovered: TreemapBox?
    let focus: FileNode

    var body: some View {
        HStack(spacing: 8) {
            if let box = hovered {
                if let node = box.node, !node.isAggregate {
                    CategoryDot(category: node.category, size: 8)
                    Text(node.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Text(Fmt.bytes(node.size)).monospacedDigit()
                    Text("· \(Fmt.percent(node.size, of: focus.size)) of \(Fmt.displayName(focus))")
                        .foregroundStyle(.secondary)
                    if node.isContainer {
                        Text("· \(Fmt.items(node.fileCount, "file"))").foregroundStyle(.secondary)
                    }
                    Text("· \(node.category.title)").foregroundStyle(.secondary)
                } else {
                    let bytes = box.node?.size ?? box.foldedBytes
                    let label = box.node?.name ?? "\(Fmt.count(box.foldedCount)) more items"
                    CategoryDot(category: box.category, size: 8)
                    Text(label).fontWeight(.medium)
                    Text(Fmt.bytes(bytes)).monospacedDigit()
                    Text("· too small to draw one by one, in \(box.owner.isRoot ? Fmt.displayName(box.owner) : box.owner.name)")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            } else {
                Text("\(Fmt.displayName(focus)) · \(Fmt.bytes(focus.size)) · \(Fmt.items(focus.fileCount, "file"))")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer(minLength: 12)
                Text("Click to inspect · Double-click a folder to open it · Right-click for more")
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .frame(height: 28)
    }
}
