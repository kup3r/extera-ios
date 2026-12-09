import Foundation

public enum PluginError: Error, LocalizedError {
    case invalid(String)
    case execution(String)
    case timeout
    case unavailable

    public var errorDescription: String? {
        switch self {
        case let .invalid(message): return message
        case let .execution(id): return "Plugin \(id) failed. Nothing was sent. Disable it or fix its source."
        case .timeout: return "Plugins took too long. Nothing was sent. Disable plugins and restart the app."
        case .unavailable: return "The plugin runtime is unavailable until the app restarts."
        }
    }
}

/// A single JSON file; no archives, filesystem paths or executable native modules.
public struct PluginPackage: Codable, Equatable {
    public let apiVersion: Int
    public let id: String
    public let name: String
    public let version: String
    public let author: String
    public let description: String
    public let permissions: [String]
    public let source: String

    public static let maximumBytes = 128 * 1024
    public static let textPermission = "messages.transformOutgoingText"

    public static func decode(_ data: Data) throws -> PluginPackage {
        guard data.count <= maximumBytes else { throw PluginError.invalid("Plugin exceeds 128 KiB.") }
        let package = try JSONDecoder().decode(PluginPackage.self, from: data)
        try package.validate()
        return package
    }

    public func validate() throws {
        guard apiVersion == 1 else { throw PluginError.invalid("Unsupported plugin API version.") }
        guard id.range(of: "^[a-z][a-z0-9.-]{2,63}$", options: .regularExpression) != nil else {
            throw PluginError.invalid("Plugin ID must use 3–64 lowercase letters, digits, dots or hyphens.")
        }
        for value in [name, version, author] {
            guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, value.utf8.count <= 128 else {
                throw PluginError.invalid("Invalid plugin name, version or author.")
            }
        }
        guard description.utf8.count <= 2048, !source.isEmpty,
              source.utf8.count <= Self.maximumBytes,
              permissions == [Self.textPermission] else {
            throw PluginError.invalid("Invalid source, description or permissions. API v1 supports outgoing text only.")
        }
    }
}

public struct InstalledPlugin: Codable, Equatable {
    public let package: PluginPackage
    public var isEnabled: Bool
}
