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
    var recent: [String] = []
    /// Left, top, right, bottom, and 1 when maximized.
    var window: [Int32]?

    static let fonts = ["Georgia", "Cambria", "Palatino Linotype", "Calibri", "Segoe UI"]
    static let sizes = [12, 13, 14, 16, 18, 20]
    static let mostRecent = 8

    private enum CodingKeys: String, CodingKey { case theme, font, size, zoom, focus, recent, window }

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
        if let name: String = read(.font), Self.fonts.contains(name) { font = name }
        if let points: Int = read(.size), Self.sizes.contains(points) { size = points }
        if let percent: Int = read(.zoom), (65...200).contains(percent) { zoom = percent }
        focus = read(.focus) ?? focus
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

    mutating func remember(_ path: String) {
        forget(path)
        recent.insert(path, at: 0)
        recent = Array(recent.prefix(Self.mostRecent))
    }
    mutating func forget(_ path: String) { recent.removeAll { $0.lowercased() == path.lowercased() } }
}
