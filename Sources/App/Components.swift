import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum Theme {
    static func color(_ category: Category) -> Color {
        switch category {
        case .safe: return Color(red: 0.20, green: 0.70, blue: 0.42)
        case .review: return Color(red: 0.95, green: 0.60, blue: 0.10)
        case .keep: return Color(red: 0.52, green: 0.56, blue: 0.63)
        }
    }

    static let scanned = Color(red: 0.29, green: 0.53, blue: 0.96)
    static let otherUsed = Color(nsColor: .tertiaryLabelColor)
    static let track = Color.primary.opacity(0.07)

    /// Fill colour for a box on the map.
    static func tile(_ category: Category, dark: Bool, variant: Double, framed: Bool, soft: Bool) -> Color {
        var hue: Double
        var saturation: Double
        var brightness: Double
        switch category {
        case .safe:
            hue = 0.385; saturation = dark ? 0.58 : 0.46; brightness = dark ? 0.60 : 0.82
        case .review:
            hue = 0.105; saturation = dark ? 0.72 : 0.60; brightness = dark ? 0.80 : 0.98
        case .keep:
            hue = 0.60; saturation = dark ? 0.12 : 0.08; brightness = dark ? 0.42 : 0.83
        }
        brightness += variant * 0.045
        if soft {
            saturation *= 0.5
            brightness += dark ? -0.08 : 0.06
        }
        if framed {
            brightness -= dark ? 0.12 : 0.17
            saturation = min(1, saturation * 1.15)
        }
        return Color(hue: hue, saturation: min(max(saturation, 0), 1), brightness: min(max(brightness, 0), 1))
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 18
    var tint: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(tint.map { $0.opacity(0.08) } ?? Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(tint.map { $0.opacity(0.35) } ?? Color(nsColor: .separatorColor), lineWidth: 1)
            )
    }
}

struct CategoryDot: View {
    let category: Category
    var size: CGFloat = 9

    var body: some View {
        Circle().fill(Theme.color(category)).frame(width: size, height: size)
    }
}

struct CategoryBadge: View {
    let category: Category

    var body: some View {
        Text(category.title)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(Theme.color(category))
            .background(Capsule().fill(Theme.color(category).opacity(0.15)))
    }
}

struct TriStateCheckbox: View {
    let state: TriState
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundStyle(state == .off ? Color.secondary : Color.accentColor)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(state == .on ? "Selected" : state == .mixed ? "Partly selected" : "Not selected")
    }

    private var symbol: String {
        switch state {
        case .on: return "checkmark.square.fill"
        case .mixed: return "minus.square.fill"
        case .off: return "square"
        }
    }
}

struct SizeBar: View {
    let fraction: Double
    let color: Color
    var width: CGFloat = 80

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Theme.track)
            Capsule().fill(color).frame(width: max(3, width * CGFloat(min(max(fraction, 0), 1))))
        }
        .frame(width: width, height: 6)
    }
}

struct StackedBar: View {
    struct Segment {
        let value: Double
        let color: Color
    }

    let segments: [Segment]
    var height: CGFloat = 16

    var body: some View {
        GeometryReader { proxy in
            let visible = segments.filter { $0.value > 0 }
            let total = max(visible.reduce(0) { $0 + $1.value }, 1)
            let gaps = CGFloat(max(visible.count - 1, 0)) * 2
            HStack(spacing: 2) {
                ForEach(Array(visible.enumerated()), id: \.offset) { _, segment in
                    Rectangle()
                        .fill(segment.color)
                        .frame(width: max(2, (proxy.size.width - gaps) * CGFloat(segment.value / total)))
                }
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: height / 3, style: .continuous))
    }
}

struct LegendItem: View {
    let color: Color
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(title).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
    }
}

struct LegendChip: View {
    let category: Category
    let bytes: Int64

    var body: some View {
        HStack(spacing: 5) {
            CategoryDot(category: category, size: 8)
            Text(category.shortTitle).foregroundStyle(.secondary)
            Text(Fmt.bytes(bytes)).monospacedDigit()
        }
        .font(.caption)
    }
}

struct PathLabel: View {
    let path: String

    var body: some View {
        Text(path == Fmt.homePath ? "Home" : Fmt.tilde(path))
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(path)
    }
}

struct Metric: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        }
    }
}

struct TipRow: View {
    let icon: String
    let text: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 18)
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action).controlSize(.small)
            }
        }
    }
}

/// File and folder icons from Finder, cached.
@MainActor
final class IconCache {
    static let shared = IconCache()
    /// When true, icons come from file types only and the disk is never touched.
    var offline = false
    private var cache: [String: NSImage] = [:]

    func icon(for path: String, folder: Bool) -> NSImage {
        if let image = cache[path] { return image }
        let image: NSImage
        if !offline && FileManager.default.fileExists(atPath: path) {
            image = NSWorkspace.shared.icon(forFile: path)
        } else {
            let ext = (path as NSString).pathExtension
            if !ext.isEmpty, let type = UTType(filenameExtension: ext) {
                image = NSWorkspace.shared.icon(for: type)
            } else {
                image = NSWorkspace.shared.icon(for: folder ? .folder : .data)
            }
        }
        if cache.count > 1500 { cache.removeAll() }
        cache[path] = image
        return image
    }
}

struct FileIcon: View {
    let path: String
    var size: CGFloat = 18
    var isFolder = true

    var body: some View {
        Image(nsImage: IconCache.shared.icon(for: path, folder: isFolder))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// The context menu shared by lists and the map.
struct NodeMenu: View {
    let node: FileNode
    let model: AppModel
    var includeShowOnMap = true

    var body: some View {
        if includeShowOnMap {
            Button("Show on Map") { model.show(node) }
        }
        Button("Reveal in Finder") { model.reveal(node.path) }
        Divider()
        if model.isSelected(node) {
            Button("Remove from Clean Up List") { model.removeFromCleanup(node) }
        } else {
            Button("Add to Clean Up List") { model.addToCleanup(node) }
                .disabled(!model.cleanupStatus(for: node).canAdd)
        }
        Divider()
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(node.path, forType: .string)
        }
    }
}

struct NeedsScanView: View {
    @EnvironmentObject private var model: AppModel
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "magnifyingglass.circle")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(.secondary)
            Text(title).font(.title2.weight(.semibold))
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)
            if model.isScanning {
                ProgressView("Scanning…").controlSize(.small)
            } else {
                Button {
                    model.startScan()
                } label: {
                    Label("Scan Home Folder", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
