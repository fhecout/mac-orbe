import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Permite listar as preferências sem repetir os nomes das chaves em outro lugar.
protocol AnyStored { var key: String { get } }
extension Stored: AnyStored {}

/// Exporta e importa as preferências e as páginas de widgets em um arquivo.
/// O arquivo fica onde a pessoa escolher. Nada é enviado para fora do Mac.
enum SettingsBackup {
    static let version = 1

    enum Failure: LocalizedError {
        case unreadable, notBackup
        var errorDescription: String? {
            switch self {
            case .unreadable: return "Não consegui ler o arquivo."
            case .notBackup: return "Esse arquivo não é um backup do Mac Orbe."
            }
        }
    }

    /// Chaves de todas as preferências declaradas em `AppSettings`.
    static func keys(of settings: AppSettings) -> [String] {
        Mirror(reflecting: settings).children.compactMap { ($0.value as? AnyStored)?.key }
    }

    /// Ligar uma conta muda o settings.json dela, e ligar um agente usa a internet; atualizar sozinho instala programas: a escolha não viaja para outro Mac.
    private static let localKeys: Set<String> = ["usageAccounts", "usageAgents", "autoUpdate"]

    private static func portableKeys(of settings: AppSettings) -> [String] {
        keys(of: settings).filter { !localKeys.contains($0) }
    }

    static func data(settings: AppSettings, layout: LayoutStore) throws -> Data {
        var values: [String: Any] = [:]
        for key in portableKeys(of: settings) {
            if let v = UserDefaults.standard.object(forKey: key) { values[key] = v }
        }
        let pages = try JSONSerialization.jsonObject(with: JSONEncoder().encode(layout.pages))
        let root: [String: Any] = ["app": "Mac Orbe", "version": version, "settings": values, "pages": pages]
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
    }

    /// Aplica um backup. Só aceita chaves que o aplicativo conhece.
    /// - Returns: quantas preferências foram aplicadas.
    @discardableResult
    static func apply(_ data: Data, settings: AppSettings, layout: LayoutStore) throws -> Int {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.unreadable }
        guard root["app"] as? String == "Mac Orbe", let values = root["settings"] as? [String: Any] else { throw Failure.notBackup }
        let known = Set(portableKeys(of: settings))
        var applied = 0
        settings.objectWillChange.send()
        for (key, value) in values where known.contains(key) {
            UserDefaults.standard.set(value, forKey: key)
            applied += 1
        }
        if let raw = root["pages"], let pagesData = try? JSONSerialization.data(withJSONObject: raw),
           let pages = try? JSONDecoder().decode([WidgetPage].self, from: pagesData), !pages.isEmpty {
            layout.pages = pages
            layout.currentIndex = 0
        }
        AppEnvironment.shared.applyDockPolicy()
        AppEnvironment.shared.updates.start()
        return applied
    }

    /// Volta todas as preferências e as páginas ao padrão. Não apaga notas, bandeja nem histórico.
    static func restoreDefaults(settings: AppSettings, layout: LayoutStore) {
        settings.objectWillChange.send()
        for key in keys(of: settings) { UserDefaults.standard.removeObject(forKey: key) }
        layout.reset()
        AppEnvironment.shared.applyDockPolicy()
        AppEnvironment.shared.updates.start()
        AppEnvironment.shared.usage.sync()
    }
}

/// Seção "Backup" da página Geral.
struct BackupSection: View {
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @State private var message: String?
    @State private var failed = false
    @State private var confirmRestore = false

    var body: some View {
        Section {
            HStack {
                Button("Exportar…") { export() }
                Button("Importar…") { importFile() }
                Spacer()
                Button("Restaurar padrão…", role: .destructive) { confirmRestore = true }
            }
            if let message {
                Label(message, systemImage: failed ? "exclamationmark.triangle" : "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(failed ? Color.orange : Color.secondary)
            }
        } header: {
            Text("Backup das configurações")
        } footer: {
            Text("O arquivo guarda as preferências e as páginas de widgets, para levar a outro Mac ou voltar atrás depois de mexer. Não inclui notas, arquivos da bandeja, histórico copiado, atalhos de teclado nem os agentes ligados em Uso dos agentes.")
        }
        .confirmationDialog("Restaurar todas as configurações ao padrão?", isPresented: $confirmRestore) {
            Button("Restaurar padrão", role: .destructive) {
                SettingsBackup.restoreDefaults(settings: settings, layout: AppEnvironment.shared.layout)
                show("Configurações de volta ao padrão.")
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("As preferências e as páginas de widgets voltam ao que eram na instalação. Suas notas, a bandeja e o histórico continuam como estão.")
        }
    }

    private func show(_ text: String, failed: Bool = false) {
        message = text
        self.failed = failed
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Mac Orbe - configurações.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SettingsBackup.data(settings: settings, layout: AppEnvironment.shared.layout).write(to: url, options: .atomic)
            show("Backup salvo em \(url.lastPathComponent).")
        } catch {
            show("Não consegui salvar o arquivo. Tente outra pasta.", failed: true)
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let count = try SettingsBackup.apply(data, settings: settings, layout: AppEnvironment.shared.layout)
            show("\(count) preferências importadas de \(url.lastPathComponent).")
        } catch {
            show((error as? LocalizedError)?.errorDescription ?? "Não consegui ler o arquivo.", failed: true)
        }
    }
}
