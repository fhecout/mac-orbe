import Foundation

/// Error with a message that can be shown to the user as is.
struct PluginError: LocalizedError, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Contents of `manifest.json`. Always call `validate()` before trusting any field.
struct PluginManifest: Codable, Equatable {
    static let supportedAPI = 1
    static let sizeNames = ["compact", "small", "medium", "large", "wide", "full"]
    static let minimumRefresh = 5

    var id: String
    var name: String
    var version: String
    var apiVersion: Int
    var author: String?
    var description: String?
    /// SF Symbols name used in the gallery and in Settings.
    var symbol: String?
    var sizes: [String]
    /// Interval between "refresh" events while the widget is on screen.
    var refreshSeconds: Int?
    var permissions: Permissions?

    struct Permissions: Codable, Equatable {
        var network: [String]?
    }

    var hosts: [String] { permissions?.network ?? [] }

    static func decode(_ data: Data) throws -> PluginManifest {
        let manifest: PluginManifest
        do {
            manifest = try JSONDecoder().decode(PluginManifest.self, from: data)
        } catch DecodingError.keyNotFound(let key, _) {
            throw PluginError("Falta o campo \"\(key.stringValue)\" no manifest.json.")
        } catch {
            throw PluginError("O manifest.json não está em um formato válido.")
        }
        try manifest.validate()
        return manifest
    }

    func validate() throws {
        guard apiVersion == Self.supportedAPI else {
            throw PluginError("Este plugin usa a versão \(apiVersion) da API. Este Mac Orbe aceita a versão \(Self.supportedAPI).")
        }
        guard Self.isValidID(id) else {
            throw PluginError("O identificador do plugin é inválido. Use algo como \"com.exemplo.meu-plugin\".")
        }
        guard Self.isShortLine(name, max: 40) else { throw PluginError("O nome do plugin é inválido (1 a 40 caracteres).") }
        guard Self.isShortLine(version, max: 20) else { throw PluginError("A versão do plugin é inválida.") }
        guard author.map({ Self.isShortLine($0, max: 60) }) ?? true else { throw PluginError("O autor do plugin é inválido.") }
        guard description.map({ Self.isShortLine($0, max: 200) }) ?? true else {
            throw PluginError("A descrição do plugin é inválida (até 200 caracteres, em uma linha).")
        }
        guard !sizes.isEmpty, Set(sizes).count == sizes.count, sizes.allSatisfy(Self.sizeNames.contains) else {
            throw PluginError("Os tamanhos do plugin são inválidos. Use: \(Self.sizeNames.joined(separator: ", ")).")
        }
        guard refreshSeconds.map({ (Self.minimumRefresh...86_400).contains($0) }) ?? true else {
            throw PluginError("O campo refreshSeconds precisa ficar entre \(Self.minimumRefresh) e 86400.")
        }
        guard hosts.count <= 10 else { throw PluginError("O plugin pede acesso a domínios demais (máximo de 10).") }
        if let bad = hosts.first(where: { !Self.isValidHost($0) }) {
            throw PluginError("O domínio \"\(bad.prefix(80))\" não é aceito. Use nomes completos, sem https:// nem curingas.")
        }
    }

    /// The id becomes a file name, so the pattern must never allow slashes or "..".
    static func isValidID(_ id: String) -> Bool {
        id.count <= 100 && id.wholeMatch(of: #/[a-z0-9]+(?:[.\-][a-z0-9]+)+/#) != nil
    }

    /// Accepts public host names only: no IP addresses, wildcards, ports or local names.
    static func isValidHost(_ host: String) -> Bool {
        guard host.count <= 253,
              host.wholeMatch(of: #/(?:[a-z0-9](?:[a-z0-9\-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9\-]{0,61}[a-z0-9]/#) != nil else { return false }
        return ![".local", ".localhost", ".internal", ".home.arpa"].contains { host.hasSuffix($0) }
    }

    /// Rejects control and bidirectional characters, which could disguise the install prompt.
    private static func isShortLine(_ text: String, max: Int) -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !clean.isEmpty && text.count <= max && !text.unicodeScalars.contains {
            $0.properties.generalCategory == .control || $0.properties.isBidiControl
                || $0.properties.generalCategory == .lineSeparator || $0.properties.generalCategory == .paragraphSeparator
        }
    }
}
