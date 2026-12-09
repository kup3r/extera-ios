import Foundation

/// Persisted on the main thread. Importing or replacing a package always revokes its grant.
public final class PluginStore {
    public private(set) var plugins: [InstalledPlugin] = []
    public private(set) var loadError: String?
    private let fileURL: URL
    public static let maximumPlugins = 16

    public init(directory: URL) {
        self.fileURL = directory.appendingPathComponent("plugins.json")
        do {
            if FileManager.default.fileExists(atPath: fileURL.path) {
                let size = try fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max
                guard size <= 4 * 1024 * 1024 else { throw PluginError.invalid("Plugin store is too large.") }
                let data = try Data(contentsOf: fileURL)
                let decoded = try JSONDecoder().decode([InstalledPlugin].self, from: data)
                guard decoded.count <= Self.maximumPlugins,
                      Set(decoded.map { $0.package.id }).count == decoded.count else {
                    throw PluginError.invalid("Invalid plugin store.")
                }
                for plugin in decoded { try plugin.package.validate() }
                plugins = decoded
            }
        } catch {
            // Never overwrite a damaged store silently or execute a partially decoded package.
            loadError = "Cannot read plugin store. Restore or remove plugins.json before importing plugins."
        }
    }

    public var enabledPackages: [PluginPackage] {
        plugins.filter(\.isEnabled).map(\.package).sorted { $0.id < $1.id }
    }

    public func install(_ package: PluginPackage) throws {
        try package.validate()
        var next = plugins.filter { $0.package.id != package.id }
        guard next.count < Self.maximumPlugins else { throw PluginError.invalid("At most 16 plugins can be installed.") }
        next.append(InstalledPlugin(package: package, isEnabled: false))
        try save(next.sorted { $0.package.id < $1.package.id })
    }

    public func setEnabled(_ enabled: Bool, id: String) throws {
        var next = plugins
        guard let index = next.firstIndex(where: { $0.package.id == id }) else {
            throw PluginError.invalid("Plugin not found.")
        }
        next[index].isEnabled = enabled
        try save(next)
    }

    public func remove(id: String) throws {
        try save(plugins.filter { $0.package.id != id })
    }

    private func save(_ next: [InstalledPlugin]) throws {
        if let loadError { throw PluginError.invalid(loadError) }
        let data = try JSONEncoder().encode(next)
        guard data.count <= 4 * 1024 * 1024 else { throw PluginError.invalid("Plugin store is too large.") }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        plugins = next
    }
}
