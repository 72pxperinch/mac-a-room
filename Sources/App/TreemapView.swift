import SwiftUI

/// Keeps the last layout so the map isn't recomputed on every redraw.
final class TreemapCache {
    private var focusID: ObjectIdentifier?
    private var size: CGSize = .zero
    private var version = -1
    private var boxes: [TreemapBox] = []

    func boxes(for focus: FileNode, size: CGSize, version: Int) -> [TreemapBox] {
        let id = ObjectIdentifier(focus)
        if id == focusID && size == self.size && version == self.version { return boxes }
        boxes = TreemapBuilder.build(focus: focus, in: CGRect(origin: .zero, size: size))
        focusID = id
        self.size = size
        self.version = version
        return boxes
    }
}

struct TreemapView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @Binding var hovered: TreemapBox?
    @State private var cache = TreemapCache()
    @State private var hoverIndex: Int?
    /// The box under the pointer when the context menu was opened.
    @State private var menuIndex: Int?

    var body: some View {
        GeometryReader { proxy in
            if let focus = model.focus {
                let boxes = cache.boxes(for: focus, size: proxy.size, version: model.treeVersion)
                ZStack(alignment: .topLeading) {
                    TreemapCanvas(boxes: boxes, version: model.treeVersion, focusID: ObjectIdentifier(focus),
                                  size: proxy.size, dark: colorScheme == .dark, selection: model.selection)
                        .equatable()
                    if let index = hoverIndex, index < boxes.count {
                        let rect = boxes[index].rect.insetBy(dx: 0.5, dy: 0.5)
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(colorScheme == .dark ? Color.white : Color.black.opacity(0.75), lineWidth: 1.5)
                            .frame(width: max(rect.width, 1), height: max(rect.height, 1))
                            .offset(x: rect.minX, y: rect.minY)
                            .allowsHitTesting(false)
                    }
                    if boxes.isEmpty {
                        Text(focus.size == 0 ? "This folder is empty." : "Nothing here is big enough to draw.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        let index = hitIndex(point, in: boxes)
                        if index != hoverIndex {
                            hoverIndex = index
                            hovered = index.map { boxes[$0] }
                        }
                        if index != nil { menuIndex = index }
                    case .ended:
                        hoverIndex = nil
                        hovered = nil
                    }
                }
                .gesture(SpatialTapGesture(count: 2).onEnded { value in
                    guard let index = hitIndex(value.location, in: boxes) else { return }
                    open(boxes[index])
                })
                .simultaneousGesture(SpatialTapGesture(count: 1).onEnded { value in
                    if let index = hitIndex(value.location, in: boxes) {
                        model.selection = boxes[index].target
                    } else {
                        model.selection = nil
                    }
                })
                .contextMenu { menu(boxes) }
                .onChange(of: ObjectIdentifier(focus)) { _ in
                    hoverIndex = nil
                    menuIndex = nil
                    hovered = nil
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .clipped()
    }

    private func hitIndex(_ point: CGPoint, in boxes: [TreemapBox]) -> Int? {
        for index in boxes.indices.reversed() where boxes[index].rect.contains(point) {
            return index
        }
        return nil
    }

    private func open(_ box: TreemapBox) {
        let target = box.target
        if target.hasVisibleChildren && target !== model.focus {
            model.zoom(into: target)
        } else if box.owner !== model.focus {
            model.zoom(into: box.owner)
            model.selection = target
        } else {
            model.selection = target
        }
    }

    @ViewBuilder
    private func menu(_ boxes: [TreemapBox]) -> some View {
        if let index = menuIndex, index < boxes.count {
            let box = boxes[index]
            if let node = box.node, !node.isAggregate {
                if node.hasVisibleChildren {
                    Button("Open “\(node.name)”") { model.zoom(into: node) }
                    Divider()
                }
                NodeMenu(node: node, model: model, includeShowOnMap: false)
            } else {
                Button("Reveal “\(Fmt.displayName(box.owner))” in Finder") { model.reveal(box.owner.path) }
            }
        }
        if model.focus?.parent != nil {
            Divider()
            Button("Up One Level") { model.zoomOut() }
        }
    }
}

/// Draws the boxes. Only redraws when the layout, selection or appearance changes,
/// not when the pointer moves.
struct TreemapCanvas: View, Equatable {
    let boxes: [TreemapBox]
    let version: Int
    let focusID: ObjectIdentifier
    let size: CGSize
    let dark: Bool
    let selection: FileNode?

    static func == (lhs: TreemapCanvas, rhs: TreemapCanvas) -> Bool {
        lhs.version == rhs.version && lhs.focusID == rhs.focusID && lhs.size == rhs.size
            && lhs.dark == rhs.dark && lhs.selection === rhs.selection
    }

    var body: some View {
        Canvas { context, _ in
            draw(in: &context)
        }
    }

    private func draw(in context: inout GraphicsContext) {
        let primary: Color = dark ? Color.white.opacity(0.95) : Color.black.opacity(0.82)
        let secondary: Color = dark ? Color.white.opacity(0.7) : Color.black.opacity(0.55)

        for box in boxes {
            let rect = box.rect.insetBy(dx: 0.5, dy: 0.5)
            guard rect.width >= 1, rect.height >= 1 else { continue }
            let fill = Theme.tile(box.category, dark: dark, variant: box.variant, framed: box.framed, soft: box.isSoft)
            let radius = min(3, rect.width / 4, rect.height / 4)
            context.fill(Path(roundedRect: rect, cornerRadius: radius, style: .continuous), with: .color(fill))
            drawLabel(box, in: rect, context: &context, primary: primary, secondary: secondary)
        }

        guard let selection else { return }
        if let box = boxes.first(where: { $0.node === selection }) {
            let rect = box.rect.insetBy(dx: 1, dy: 1)
            context.stroke(Path(roundedRect: rect, cornerRadius: 3, style: .continuous),
                           with: .color(.accentColor), lineWidth: 3)
            if rect.width > 8 && rect.height > 8 {
                context.stroke(Path(roundedRect: rect.insetBy(dx: 2.5, dy: 2.5), cornerRadius: 2, style: .continuous),
                               with: .color(.white.opacity(0.85)), lineWidth: 1)
            }
        } else {
            // The selection is too deep or too small to draw: outline the box that contains it.
            var ancestor = selection.parent
            while let node = ancestor {
                if let box = boxes.first(where: { $0.node === node }) {
                    context.stroke(Path(roundedRect: box.rect.insetBy(dx: 1.5, dy: 1.5), cornerRadius: 3, style: .continuous),
                                   with: .color(.accentColor), style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
                    break
                }
                ancestor = node.parent
            }
        }
    }

    private func drawLabel(_ box: TreemapBox, in rect: CGRect, context: inout GraphicsContext,
                           primary: Color, secondary: Color) {
        let name = box.node?.name ?? "\(Fmt.count(box.foldedCount)) more items"
        let bytes = Fmt.bytes(box.node?.size ?? box.foldedBytes)

        if box.framed {
            // Folder whose contents are drawn inside it: label goes in its header strip.
            guard rect.height >= 56, rect.width >= 70 else { return }
            let header = CGRect(x: rect.minX + 6, y: rect.minY + 1.5, width: rect.width - 12,
                                height: TreemapBuilder.headerHeight - 2)
            let sizeText = context.resolve(Text(bytes).font(.system(size: 10.5)).foregroundColor(secondary))
            let sizeWidth = sizeText.measure(in: header.size).width
            let nameWidth = header.width - sizeWidth - 6
            if nameWidth > 24 {
                context.draw(Text(name).font(.system(size: 11, weight: .semibold)).foregroundColor(primary),
                             in: CGRect(x: header.minX, y: header.minY, width: nameWidth, height: header.height))
                context.draw(sizeText, at: CGPoint(x: header.maxX, y: header.minY + 0.5), anchor: .topTrailing)
            } else {
                context.draw(Text(name).font(.system(size: 11, weight: .semibold)).foregroundColor(primary), in: header)
            }
            return
        }

        guard rect.width >= 44, rect.height >= 19 else { return }
        let inner = rect.insetBy(dx: 6, dy: 4)
        let large = rect.width >= 150 && rect.height >= 60
        let nameFont = Font.system(size: large ? 13 : 11, weight: .semibold)
        let lineHeight: CGFloat = large ? 17 : 14
        context.draw(Text(name).font(nameFont).foregroundColor(primary),
                     in: CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: min(lineHeight, inner.height)))
        if inner.height >= lineHeight + 12 {
            context.draw(Text(bytes).font(.system(size: large ? 12 : 10.5)).foregroundColor(secondary),
                         in: CGRect(x: inner.minX, y: inner.minY + lineHeight, width: inner.width, height: 14))
        }
    }
}
