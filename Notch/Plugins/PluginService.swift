import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Installed plugins: what is on disk, what the user approved and what is running.
final class PluginService: ObservableObject {
    struct Installed: Identifiable {
        let record: PluginRecord
        /// Missing when the files are gone or invalid; `problem` explains why.
        let manifest: PluginManifest?
        let problem: String?
        var id: String { record.id }
        var name: String { manifest?.name ?? record.id }
        var symbol: String { manifest?.symbol ?? PluginService.symbol }
    }

    static let symbol = "puzzlepiece.extension"
    private static let recordsName = "plugins"

    @Published private(set) var installed: [Installed] = []
    @Published private(set) var installingFromRepository = false
    private var records: [PluginRecord]
    private var runtimes: [String: PluginRuntime] = [:]
    private let library = PluginLibrary(root: AppPaths.folder("Plugins"))

    init() {
        records = (JSONStore.load([PluginRecord].self, Self.recordsName) ?? []).filter { PluginManifest.isValidID($0.id) }
        installed = records.map(open)
    }

    var available: [Installed] { installed.filter { $0.record.enabled && $0.manifest != nil } }

    func plugin(_ id: String?) -> Installed? { installed.first { $0.id == id } }

    /// Nil when the plugin was removed, turned off or could not be read.
    func runtime(for id: String?) -> PluginRuntime? { id.flatMap { runtimes[$0] } }

    // MARK: - Changes

    /// Asks for the plugin folder, shows what it wants to access and installs it. No restart is needed.
    func chooseAndInstall() {
        let panel = NSOpenPanel()
        panel.title = "Instalar plugin"
        panel.message = "Escolha a pasta do plugin (a que contém manifest.json e main.js)."
        panel.prompt = "Continuar"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let package = try PluginPackage.read(at: url)
            guard confirm(package.manifest) else { return }
            try install(package)
        } catch {
            show(error)
        }
    }

    /// Downloads a public repository and installs the plugin found in it. Nothing from the repository is executed.
    func installFromRepository(_ text: String) async {
        let started = await MainActor.run { () -> Bool in
            guard !installingFromRepository else { return false }
            installingFromRepository = true
            return true
        }
        guard started else { return }
        defer { Task { @MainActor in installingFromRepository = false } }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("orbe-repo-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            let repository = try PluginRepository.parse(text)
            let data = try await PluginRepositoryDownload(hosts: repository.host.downloadHosts).fetch(repository.archiveURL)
            try await Task.detached { try PluginArchive.extract(data, to: folder) }.value
            let found = try PluginArchive.plugins(in: folder, subdirectory: repository.subdirectory)
            // The download resumes off the main thread. Alerts and AppKit windows cannot be created there.
            let chosen: URL?
            if found.count == 1 {
                chosen = found[0]
            } else {
                chosen = await MainActor.run { choose(found, root: folder) }
            }
            guard let chosen else { return }
            let package = try PluginPackage.read(at: chosen)
            let accepted = await MainActor.run { confirm(package.manifest, source: repository.pageURL) }
            guard accepted else { return }
            try await MainActor.run { try install(package) }
        } catch {
            await MainActor.run { show(error) }
        }
    }

    /// The caller must have shown the requested domains to the user already.
    private func install(_ package: PluginPackage) throws {
        try library.install(package)
        let id = package.manifest.id
        let record = PluginRecord(id: id, enabled: true, approvedHosts: package.manifest.hosts)
        if let i = records.firstIndex(where: { $0.id == id }) { records[i] = record } else { records.append(record) }
        refresh(id)
    }

    func setEnabled(_ id: String, _ on: Bool) {
        guard let i = records.firstIndex(where: { $0.id == id }) else { return }
        records[i].enabled = on
        refresh(id)
    }

    /// Removes the plugin and what it stored. Widgets already placed show a notice until they are removed.
    func remove(_ id: String) {
        runtimes.removeValue(forKey: id)?.shutDown()
        records.removeAll { $0.id == id }
        installed.removeAll { $0.id == id }
        library.remove(id)
        JSONStore.remove(Self.dataName(id))
        JSONStore.save(records, Self.recordsName)
    }

    func removeAll() { records.map(\.id).forEach(remove) }

    // MARK: - Internals

    private func refresh(_ id: String) {
        guard let record = records.first(where: { $0.id == id }) else { return }
        let entry = open(record)
        if let i = installed.firstIndex(where: { $0.id == id }) { installed[i] = entry } else { installed.append(entry) }
        JSONStore.save(records, Self.recordsName)
    }

    private func open(_ record: PluginRecord) -> Installed {
        let id = record.id
        // The running version may have saved something the file does not have yet.
        let previous = runtimes.removeValue(forKey: id)
        previous?.shutDown()
        do {
            let package = try library.load(id)
            if record.enabled, let executable = Bundle.main.executableURL {
                let saved = previous?.stored ?? JSONStore.load([String: String].self, Self.dataName(id)) ?? [:]
                runtimes[id] = PluginRuntime(package: package, approvedHosts: record.approvedHosts, storage: saved,
                                             executable: executable) { JSONStore.save($0, Self.dataName(id)) }
            }
            return Installed(record: record, manifest: package.manifest, problem: nil)
        } catch {
            return Installed(record: record, manifest: nil, problem: error.localizedDescription)
        }
    }

    private static func dataName(_ id: String) -> String {
        _ = AppPaths.folder("PluginData")
        return "PluginData/" + id
    }

    private func confirm(_ manifest: PluginManifest, source: String? = nil) -> Bool {
        let current = plugin(manifest.id)
        let alert = NSAlert()
        alert.messageText = current == nil ? "Instalar \"\(manifest.name)\"?"
            : "Substituir \"\(current?.name ?? "")\" por \"\(manifest.name)\" \(manifest.version)?"
        let access = manifest.hosts.isEmpty
            ? "Não pede acesso à internet."
            : "Pede acesso à internet nestes domínios:\n" + manifest.hosts.map { "• " + $0 }.joined(separator: "\n")
                + "\n\nO que você digitar ou guardar no plugin pode ser enviado a eles."
        alert.informativeText = [
            source.map { "Origem: \($0)" },
            "Versão \(manifest.version)" + (manifest.author.map { " · Autor informado: \($0)" } ?? ""),
            manifest.description,
            access,
            "O plugin não acessa seus arquivos nem outros aplicativos.",
            source == nil ? nil : "O Mac Orbe só lê o código do repositório. Nada dele é executado na instalação.",
        ].compactMap { $0 }.joined(separator: "\n\n")
        alert.addButton(withTitle: current == nil ? "Instalar" : "Substituir")
        alert.addButton(withTitle: "Cancelar")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func choose(_ folders: [URL], root: URL) -> URL? {
        let alert = NSAlert()
        alert.messageText = "Este repositório tem mais de um plugin"
        alert.informativeText = "Escolha qual instalar."
        let menu = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 320, height: 26), pullsDown: false)
        let base = root.path.hasSuffix("/") ? root.path : root.path + "/"
        for folder in folders {
            let relative = folder.path.hasPrefix(base) ? String(folder.path.dropFirst(base.count)) : folder.lastPathComponent
            menu.addItem(withTitle: relative)
        }
        alert.accessoryView = menu
        alert.addButton(withTitle: "Continuar")
        alert.addButton(withTitle: "Cancelar")
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let index = menu.indexOfSelectedItem
        return folders.indices.contains(index) ? folders[index] : nil
    }

    private func show(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Não foi possível instalar o plugin"
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}

/// An entry of the "add widget" menus: a built-in widget or an enabled plugin.
struct WidgetChoice: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let kind: WidgetKind
    var pluginID: String?
    let size: WidgetSize

    var instance: WidgetInstance { WidgetInstance(kind: kind, size: size, pluginID: pluginID) }
}

extension PluginService {
    var widgetChoices: [WidgetChoice] {
        WidgetKind.builtIn.map { WidgetChoice(id: $0.rawValue, title: $0.title, symbol: $0.symbol, kind: $0, size: $0.defaultSize) }
            + available.map { plugin in
                let sizes = Self.sizes(plugin.manifest)
                return WidgetChoice(id: "plugin:" + plugin.id, title: plugin.name, symbol: plugin.symbol, kind: .plugin,
                                    pluginID: plugin.id, size: sizes.contains(.medium) ? .medium : sizes[0])
            }
    }

    static func sizes(_ manifest: PluginManifest?) -> [WidgetSize] {
        let sizes = (manifest?.sizes ?? []).compactMap(WidgetSize.init(rawValue:))
        return sizes.isEmpty ? WidgetKind.plugin.supportedSizes : sizes
    }
}

/// Name, icon and sizes of a widget already placed. Plugins bring their own.
extension WidgetInstance {
    private var plugin: PluginService.Installed? { kind == .plugin ? AppEnvironment.shared.plugins.plugin(pluginID) : nil }
    var title: String { plugin?.name ?? kind.title }
    var symbol: String { plugin?.symbol ?? kind.symbol }
    var supportedSizes: [WidgetSize] { kind == .plugin ? PluginService.sizes(plugin?.manifest) : kind.supportedSizes }
}
