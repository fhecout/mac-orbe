import Foundation

/// Mac Orbe → plugin process. One JSON object per line.
struct PluginCommand: Codable, Equatable {
    enum Kind: String, Codable { case load, render, event, response }

    var kind: Kind
    /// Filled in by `PluginProcess`. The plugin process answers with `done` and the same number.
    var seq = 0
    var source: String?
    var storage: [String: String]?
    var size: String?
    var name: String?
    /// Event value, encoded as JSON.
    var value: String?
    var id: Int?
    var status: Int?
    var body: String?
    var error: String?

    static func load(source: String, storage: [String: String]) -> Self { .init(kind: .load, source: source, storage: storage) }
    static func render(size: String) -> Self { .init(kind: .render, size: size) }
    static func event(_ name: String, value: String? = nil) -> Self { .init(kind: .event, name: name, value: value) }
    static func response(id: Int, status: Int, body: String) -> Self { .init(kind: .response, id: id, status: status, body: body) }
    static func response(id: Int, error: String) -> Self { .init(kind: .response, id: id, error: error) }
}

/// Plugin process → Mac Orbe. One JSON object per line. Every field is untrusted.
struct PluginMessage: Codable, Equatable {
    enum Kind: String, Codable { case done, tree, store, fetch, log, failure }

    var kind: Kind
    var seq: Int?
    var size: String?
    /// Interface description, encoded as JSON.
    var tree: String?
    var key: String?
    /// Stored value, encoded as JSON. Missing means "remove this key".
    var value: String?
    var id: Int?
    var url: String?
    var method: String?
    var headers: [String: String]?
    var body: String?
    var text: String?
}

/// Key and value storage of one plugin, with a size limit.
struct PluginStorage: Equatable {
    static let limit = 256 * 1024
    private(set) var values: [String: String]

    init(_ values: [String: String] = [:]) { self.values = values }

    /// Returns false when the change does not fit.
    mutating func apply(key: String, value: String?) -> Bool {
        guard let value else { values[key] = nil; return true }
        let others = values.reduce(0) { $1.key == key ? $0 : $0 + $1.key.utf8.count + $1.value.utf8.count }
        guard others + key.utf8.count + value.utf8.count <= Self.limit else { return false }
        values[key] = value
        return true
    }
}
