import SwiftUI

struct InspectorView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            if let node = model.selection ?? model.focus {
                InspectorContent(node: node)
                    .padding(16)
                    .id(ObjectIdentifier(node))
            }
        }
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.35))
    }
}

struct InspectorContent: View {
    @EnvironmentObject private var model: AppModel
    let node: FileNode

    var body: some View {
        let explanation = Explainer.explain(node)
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 10) {
                FileIcon(path: node.path, size: 38, isFolder: node.isContainer || node.isAggregate)
                VStack(alignment: .leading, spacing: 3) {
                    Text(Fmt.displayName(node))
                        .font(.headline)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    PathLabel(path: node.isRoot || node.isAggregate ? node.path : (node.parent?.path ?? node.path))
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(Fmt.bytes(node.size))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(detailLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if node.flags.contains(.unreadable) {
                    Label("mac-a-room wasn't allowed to look inside.", systemImage: "lock")
                        .font(.caption)
                        .foregroundStyle(Theme.color(.review))
                } else if node.flags.contains(.partial) {
                    Label("Some folders inside couldn't be read.", systemImage: "lock")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if node.isContainer && node.size > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    StackedBar(segments: [
                        .init(value: Double(node.safeBytes), color: Theme.color(.safe)),
                        .init(value: Double(node.reviewBytes), color: Theme.color(.review)),
                        .init(value: Double(node.keepBytes), color: Theme.color(.keep).opacity(0.6))
                    ], height: 8)
                    HStack(spacing: 10) {
                        if node.safeBytes > 0 { LegendChip(category: .safe, bytes: node.safeBytes) }
                        if node.reviewBytes > 0 { LegendChip(category: .review, bytes: node.reviewBytes) }
                        if node.keepBytes > 0 { LegendChip(category: .keep, bytes: node.keepBytes) }
                    }
                }
            }

            ExplanationBox(explanation: explanation)
            if explanation.category == .keep && node.isContainer && !node.isRoot
                && node.safeBytes + node.reviewBytes >= 50_000_000 {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "arrow.down.right.circle")
                    Text(insideNote).fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            actions

            if node.hasVisibleChildren {
                LargestInside(node: node)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var insideNote: String {
        var parts: [String] = []
        if node.safeBytes > 0 { parts.append("\(Fmt.bytes(node.safeBytes)) safe to remove") }
        if node.reviewBytes > 0 { parts.append("\(Fmt.bytes(node.reviewBytes)) to review") }
        return "Inside it: \(parts.joined(separator: " and ")). Open it to see what."
    }

    private var detailLine: String {
        var parts: [String] = []
        switch node.kind {
        case .file, .symlink: parts.append("File")
        case .package: parts.append("Package · \(Fmt.items(node.fileCount, "file"))")
        case .directory: parts.append(Fmt.items(node.fileCount, "file"))
        case .aggregate: parts.append(Fmt.items(node.fileCount, "file"))
        }
        if let root = model.root, node !== root {
            parts.append("\(Fmt.percent(node.size, of: root.size)) of \(Fmt.displayName(root))")
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var actions: some View {
        let status = model.cleanupStatus(for: node)
        VStack(alignment: .leading, spacing: 8) {
            if model.isSelected(node) {
                Label("In your Clean Up list", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.color(.safe))
                    .font(.callout.weight(.medium))
                Button {
                    model.removeFromCleanup(node)
                } label: {
                    Label("Remove from List", systemImage: "minus.circle")
                }
            } else {
                Button {
                    model.addToCleanup(node)
                } label: {
                    Label("Add to Clean Up List", systemImage: "plus.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!status.canAdd)
                if let reason = status.reason {
                    Text(reason).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                Button {
                    model.reveal(node.path)
                } label: {
                    Label("Reveal in Finder", systemImage: "folder")
                }
                if node.hasVisibleChildren && node !== model.focus {
                    Button {
                        model.zoom(into: node)
                    } label: {
                        Label("Open", systemImage: "plus.magnifyingglass")
                    }
                }
            }
        }
    }
}

struct ExplanationBox: View {
    let explanation: Explanation

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                CategoryBadge(category: explanation.category)
                Spacer()
            }
            Text(explanation.title).font(.subheadline.weight(.semibold))
            if explanation.inherited {
                Text("This is inside something mac-a-room recognises.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(explanation.reason)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "arrow.uturn.backward").font(.caption)
                Text(explanation.consequence).font(.caption).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.secondary)
            if let tip = explanation.tip {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "lightbulb").font(.caption)
                    Text(tip).font(.caption).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Theme.color(explanation.category).opacity(0.1)))
    }
}

struct LargestInside: View {
    @EnvironmentObject private var model: AppModel
    let node: FileNode

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Largest inside")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(Array(node.children.prefix(8))) { child in
                Button {
                    if child.isAggregate {
                        model.focus = node
                        model.selection = child
                    } else {
                        model.show(child)
                    }
                } label: {
                    HStack(spacing: 7) {
                        CategoryDot(category: child.category, size: 7)
                        Text(child.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 6)
                        Text(Fmt.bytes(child.size)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 2)
            }
        }
    }
}
