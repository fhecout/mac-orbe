import Foundation

/// One element of the interface described by a plugin. Parsed with limits, because the source is untrusted.
struct PluginNode: Equatable {
    enum Kind: String { case text, icon, button, progress, ring, row, column, list, spacer }

    static let maxDepth = 8
    static let maxNodes = 200
    static let maxText = 500

    var kind: Kind
    var text = ""
    var symbol: String?
    var style: String?
    var color: String?
    var align: String?
    var spacing: Double?
    var progress: Double = 0
    var action: String?
    /// Value sent back with the action, still encoded as JSON.
    var payload: String?
    var children: [PluginNode] = []

    static func parse(_ json: String) throws -> PluginNode {
        guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed) else {
            throw PluginError("O plugin não devolveu uma interface válida.")
        }
        var count = 0
        return try node(object, depth: 1, count: &count)
    }

    private static func node(_ object: Any, depth: Int, count: inout Int) throws -> PluginNode {
        count += 1
        guard depth <= maxDepth else { throw PluginError("A interface do plugin tem níveis demais (máximo de \(maxDepth)).") }
        guard count <= maxNodes else { throw PluginError("A interface do plugin tem elementos demais (máximo de \(maxNodes)).") }
        guard let map = object as? [String: Any], let type = map["type"] as? String else {
            throw PluginError("A função de orbe.render precisa devolver um elemento de orbe.ui.")
        }
        guard let kind = Kind(rawValue: type) else {
            throw PluginError("O elemento \"\(type.prefix(40))\" não existe.")
        }
        func string(_ key: String, _ limit: Int = 60) -> String? { (map[key] as? String).map { String($0.prefix(limit)) } }

        var node = PluginNode(kind: kind)
        node.text = string("text", maxText) ?? ""
        node.symbol = string("symbol")
        node.style = string("style")
        node.color = string("color")
        node.align = string("align")
        node.spacing = (map["spacing"] as? Double).map { min(40, max(0, $0)) }
        node.progress = min(1, max(0, map["progress"] as? Double ?? 0))
        node.action = string("action")
        if let value = map["value"], let data = try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed),
           data.count <= 4096 {
            node.payload = String(data: data, encoding: .utf8)
        }
        for child in map["children"] as? [Any] ?? [] {
            node.children.append(try self.node(child, depth: depth + 1, count: &count))
        }
        return node
    }
}
