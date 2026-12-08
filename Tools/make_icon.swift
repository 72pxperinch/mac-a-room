// Draws the app icon (a small treemap in a rounded square) and writes an .iconset folder.
// Usage: make_icon <output.iconset>
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let canvas: CGFloat = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func roundedRect(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func fillGradient(_ context: CGContext, path: CGPath, top: CGColor, bottom: CGColor, rect: CGRect) {
    context.saveGState()
    context.addPath(path)
    context.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1])!
    // CoreGraphics' origin is bottom-left, so "top" is maxY.
    context.drawLinearGradient(gradient, start: CGPoint(x: rect.midX, y: rect.maxY),
                               end: CGPoint(x: rect.midX, y: rect.minY), options: [])
    context.restoreGState()
}

func drawIcon() -> CGImage {
    let context = CGContext(data: nil, width: Int(canvas), height: Int(canvas), bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setShouldAntialias(true)
    context.interpolationQuality = .high

    // Base shape with a soft shadow, like other macOS icons.
    let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
    let platePath = roundedRect(plate, 186)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: color(0x000000, 0.35))
    context.addPath(platePath)
    context.setFillColor(color(0x18223A))
    context.fillPath()
    context.restoreGState()
    fillGradient(context, path: platePath, top: color(0x2A3A5E), bottom: color(0x121A2E), rect: plate)

    // Thin inner highlight along the edge.
    context.saveGState()
    context.addPath(roundedRect(plate.insetBy(dx: 2, dy: 2), 184))
    context.setStrokeColor(color(0xFFFFFF, 0.10))
    context.setLineWidth(4)
    context.strokePath()
    context.restoreGState()

    // The treemap. Coordinates are written top-down and flipped here.
    func tile(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ top: UInt32, _ bottom: UInt32, radius: CGFloat = 30) {
        let rect = CGRect(x: x, y: canvas - y - h, width: w, height: h)
        let path = roundedRect(rect, radius)
        fillGradient(context, path: path, top: color(top), bottom: color(bottom), rect: rect)
        // Soft top sheen.
        context.saveGState()
        context.addPath(path)
        context.clip()
        let sheen = CGGradient(colorsSpace: space, colors: [color(0xFFFFFF, 0.22), color(0xFFFFFF, 0)] as CFArray,
                               locations: [0, 1])!
        context.drawLinearGradient(sheen, start: CGPoint(x: rect.midX, y: rect.maxY),
                                   end: CGPoint(x: rect.midX, y: rect.maxY - min(h * 0.55, 160)), options: [])
        context.restoreGState()
    }

    let gap: CGFloat = 20
    let left: CGFloat = 190, top: CGFloat = 190, right: CGFloat = 834, bottom: CGFloat = 834
    let splitX: CGFloat = 548
    tile(left, top, splitX - left, bottom - top, 0x4FD58A, 0x23A35C, radius: 40)
    let columnX = splitX + gap
    let columnW = right - columnX
    tile(columnX, top, columnW, 312, 0xFFC14D, 0xF08C12)
    tile(columnX, top + 312 + gap, columnW, 150, 0xA3B1CB, 0x7D8DAB)
    let lowerY = top + 312 + gap + 150 + gap
    let lowerH = bottom - lowerY
    let halfW = (columnW - gap) / 2
    tile(columnX, lowerY, halfW, lowerH, 0x7889A8, 0x5B6B89, radius: 24)
    tile(columnX + halfW + gap, lowerY, halfW, lowerH, 0xC9D2E2, 0x9DA9BF, radius: 24)

    return context.makeImage()!
}

func write(_ image: CGImage, size: Int, to url: URL) {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    let scaled = context.makeImage()!
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, scaled, nil)
    CGImageDestinationFinalize(destination)
}

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    FileHandle.standardError.write("usage: make_icon <output.iconset>\n".data(using: .utf8)!)
    exit(1)
}
let output = URL(fileURLWithPath: arguments[1], isDirectory: true)
try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let icon = drawIcon()
for base in [16, 32, 128, 256, 512] {
    write(icon, size: base, to: output.appendingPathComponent("icon_\(base)x\(base).png"))
    write(icon, size: base * 2, to: output.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
print("Wrote \(output.path)")
