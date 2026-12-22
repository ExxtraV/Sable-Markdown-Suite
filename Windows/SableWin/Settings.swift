import CSableWin
import Foundation

/// How the app looked when it was last closed, and the files opened lately. Kept as readable JSON in the user's own
/// AppData folder; nothing about a story goes in it but the paths of recent files.
struct Settings: Codable, Equatable {
    var theme = "midnight"
    var font = "Georgia"
    var size = 14
    var zoom = 100
    var focus = false
    /// The text column at 100% zoom.
    var width = 700
    /// Extra space between lines, in hundredths of a line.
    var spacing = 30
    var scrolling = Scrolling.room
    /// Paragraph focus: whether text fades the farther it is from the paragraph being written, or dims evenly.
    var fadeGradually = true
    var dimMarkers = true
    /// Whether dark themes darken toward the edges of the page, and by how much, in percent.
    var edges = true
    var edgeStrength = 65
    /// The haze and drifting lights of the themes that have them.
    var lights = true
    var toolbar = true
    var toolbarHides = true
    var tools = Tool.minimal
    var recent: [String] = []
    /// Left, top, right, bottom, and 1 when maximized.
    var window: [Int32]?

    static let fonts = ["Georgia", "Cambria", "Palatino Linotype", "Calibri", "Segoe UI"]
    static let sizes = 10...30, widths = 480...880, spacings = 10...65, edgeStrengths = 30...160

    /// What the page does as you write.
    enum Scrolling: String, Codable, CaseIterable {
        case standard, room, center
        var title: String {
            switch self {
            case .standard: return "Standard"
            case .room: return "Room Past the End"
            case .center: return "Centered"
            }
        }
        var code: Int32 {
            switch self {
            case .standard: return SABLE_SCROLL_STANDARD
            case .room: return SABLE_SCROLL_ROOM
            case .center: return SABLE_SCROLL_CENTER
            }
        }
    }
    static let mostRecent = 8

    private enum CodingKeys: String, CodingKey { case theme, font, size, zoom, focus, width, spacing, scrolling, fadeGradually, dimMarkers, edges, edgeStrength, lights, toolbar, toolbarHides, tools, recent, window }

    /// Where to keep them. Nil while testing, so a test never touches the real ones.
    nonisolated(unsafe) static var path: String?
    static var usualPath: String? {
        ProcessInfo.processInfo.environment["APPDATA"].map { $0 + "\\Sable Lightweight\\settings.json" }
    }

    init() {}

    /// A missing, damaged, or older file falls back to the usual look, one setting at a time.
    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys) -> Value? { (try? values.decodeIfPresent(Value.self, forKey: key)) ?? nil }
        theme = read(.theme) ?? theme
        if let name: String = read(.font), !name.isEmpty, name.utf16.count < 32 { font = name }
        if let points: Int = read(.size), Self.sizes.contains(points) { size = points }
        if let percent: Int = read(.zoom), (65...200).contains(percent) { zoom = percent }
        focus = read(.focus) ?? focus
        if let points: Int = read(.width), Self.widths.contains(points) { width = points }
        if let hundredths: Int = read(.spacing), Self.spacings.contains(hundredths) { spacing = hundredths }
        scrolling = read(.scrolling) ?? scrolling
        fadeGradually = read(.fadeGradually) ?? fadeGradually
        dimMarkers = read(.dimMarkers) ?? dimMarkers
        edges = read(.edges) ?? edges
        if let percent: Int = read(.edgeStrength), Self.edgeStrengths.contains(percent) { edgeStrength = percent }
        lights = read(.lights) ?? lights
        toolbar = read(.toolbar) ?? toolbar
        toolbarHides = read(.toolbarHides) ?? toolbarHides
        if let ids: [String] = read(.tools) { tools = Tool.all.map(\.id).filter(ids.contains) }
        recent = Array((read(.recent) ?? recent).prefix(Self.mostRecent))
        if let place: [Int32] = read(.window), place.count == 5, place[2] > place[0], place[3] > place[1] { window = place }
    }

    static func load() -> Settings {
        guard let path, let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return Settings() }
        return (try? JSONDecoder().decode(Settings.self, from: data)) ?? Settings()
    }

    func save() {
        guard let path = Self.path else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(self) else { return }
        try? FileManager.default.createDirectory(at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
        _ = withUTF16(path) { path, _ in
            data.withUnsafeBytes { sable_write_file(path, $0.bindMemory(to: UInt8.self).baseAddress, UInt32($0.count)) }
        }
    }

    /// Back to the look it came with. What's on the toolbar and how the page scrolls aren't part of that.
    mutating func resetStyle() {
        let usual = Settings()
        (theme, font, size, zoom, width, spacing) = (usual.theme, usual.font, usual.size, usual.zoom, usual.width, usual.spacing)
        (edges, edgeStrength, lights) = (usual.edges, usual.edgeStrength, usual.lights)
    }

    mutating func remember(_ path: String) {
        forget(path)
        recent.insert(path, at: 0)
        recent = Array(recent.prefix(Self.mostRecent))
    }
    mutating func forget(_ path: String) { recent.removeAll { $0.lowercased() == path.lowercased() } }
}
