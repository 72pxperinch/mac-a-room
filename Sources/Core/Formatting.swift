import Foundation

/// Human-friendly formatting shared by the whole app.
enum Fmt {
    private static let bytesFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()

    private static let countFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter
    }()

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()

    static func bytes(_ value: Int64) -> String {
        bytesFormatter.string(fromByteCount: max(value, 0))
    }

    static func signedBytes(_ value: Int64) -> String {
        (value >= 0 ? "+" : "−") + bytes(abs(value))
    }

    static func count(_ value: Int) -> String {
        countFormatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    static func items(_ value: Int, _ singular: String, _ plural: String? = nil) -> String {
        "\(count(value)) \(value == 1 ? singular : (plural ?? singular + "s"))"
    }

    static func percent(_ part: Int64, of whole: Int64) -> String {
        guard whole > 0 else { return "0%" }
        let value = Double(part) / Double(whole) * 100
        if value > 0 && value < 1 { return "<1%" }
        return "\(Int(value.rounded()))%"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        if seconds < 1 { return "under a second" }
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total) s" }
        return "\(total / 60) min \(total % 60) s"
    }

    static var homePath: String { NSHomeDirectory() }

    /// "/Users/me/Library/Caches" → "~/Library/Caches"
    static func tilde(_ path: String) -> String {
        let home = homePath
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + String(path.dropFirst(home.count)) }
        return path
    }

    /// "your home folder" for the home folder, otherwise a short path.
    static func place(_ path: String) -> String {
        path == homePath ? "your home folder" : tilde(path)
    }

    static func displayName(_ node: FileNode) -> String {
        guard node.isRoot else { return node.name }
        if node.name == homePath { return "Home" }
        if node.name == "/" { return "Macintosh HD" }
        return (node.name as NSString).lastPathComponent
    }

    static func relative(_ date: Date) -> String {
        relativeFormatter.localizedString(for: date, relativeTo: Date())
    }

    static func dateTime(_ date: Date) -> String {
        DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .short)
    }
}
