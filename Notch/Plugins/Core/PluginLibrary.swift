import Foundation

/// A plugin read from disk and already validated.
struct PluginPackage: Equatable {
    static let manifestLimit = 64 * 1024
    static let sourceLimit = 512 * 1024

    let manifest: PluginManifest
    let manifestData: Data
    let source: String

    static func read(at folder: URL) throws -> PluginPackage {
        let manifestData = try contents(of: folder.appendingPathComponent("manifest.json"), limit: manifestLimit)
        let sourceData = try contents(of: folder.appendingPathComponent("main.js"), limit: sourceLimit)
        guard let source = String(data: sourceData, encoding: .utf8) else {
            throw PluginError("O main.js precisa estar em UTF-8.")
        }
        return PluginPackage(manifest: try PluginManifest.decode(manifestData), manifestData: manifestData, source: source)
    }

    /// Only regular files are accepted, so a symbolic link cannot pull in a file from elsewhere.
    private static func contents(of url: URL, limit: Int) throws -> Data {
        let name = url.lastPathComponent
        guard let info = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            throw PluginError("Não encontrei o arquivo \(name) na pasta escolhida.")
        }
        guard info[.type] as? FileAttributeType == .typeRegular else { throw PluginError("\(name) precisa ser um arquivo comum.") }
        guard let size = info[.size] as? Int, size <= limit else {
            throw PluginError("\(name) é grande demais (máximo de \(limit / 1024) KB).")
        }
        guard let data = try? Data(contentsOf: url) else { throw PluginError("Não consegui ler o arquivo \(name).") }
        return data
    }
}

/// What the user decided about an installed plugin.
struct PluginRecord: Codable, Equatable, Identifiable {
    var id: String
    var enabled: Bool
    /// Domains accepted at install time. Editing the manifest on disk does not widen this list.
    var approvedHosts: [String]
}

/// Folder with the installed plugins.
struct PluginLibrary {
    let root: URL

    func folder(for id: String) -> URL { root.appendingPathComponent(id + ".orbeplugin", isDirectory: true) }

    func load(_ id: String) throws -> PluginPackage {
        guard PluginManifest.isValidID(id) else { throw PluginError("O identificador do plugin é inválido.") }
        let package = try PluginPackage.read(at: folder(for: id))
        guard package.manifest.id == id else { throw PluginError("O plugin instalado foi trocado por outro.") }
        return package
    }

    /// Copies only the two known files. The previous version stays in place if anything fails.
    func install(_ package: PluginPackage) throws {
        let files = FileManager.default
        let target = folder(for: package.manifest.id)
        let staging = root.appendingPathComponent(".installing-" + UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: staging) }
        do {
            try files.createDirectory(at: staging, withIntermediateDirectories: true)
            try package.manifestData.write(to: staging.appendingPathComponent("manifest.json"))
            try Data(package.source.utf8).write(to: staging.appendingPathComponent("main.js"))
            if files.fileExists(atPath: target.path) {
                _ = try files.replaceItemAt(target, withItemAt: staging)
            } else {
                try files.moveItem(at: staging, to: target)
            }
        } catch {
            throw PluginError("Não consegui copiar o plugin: \(error.localizedDescription)")
        }
    }

    func remove(_ id: String) {
        guard PluginManifest.isValidID(id) else { return }
        try? FileManager.default.removeItem(at: folder(for: id))
    }
}
