import SwiftUI

/// "Plugins" page of the Settings window.
struct PluginsSection: View {
    @ObservedObject private var plugins = AppEnvironment.shared.plugins
    @State private var removing: PluginService.Installed?

    var body: some View {
        Section {
            if plugins.installed.isEmpty {
                Text("Nenhum plugin instalado.").foregroundStyle(.secondary)
            }
            ForEach(plugins.installed) { plugin in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: plugin.symbol).frame(width: 22).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(plugin.name)
                        Text(detail(plugin)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Ativar \(plugin.name)", isOn: Binding(get: { plugin.record.enabled }, set: { plugins.setEnabled(plugin.id, $0) }))
                        .labelsHidden()
                    Button(role: .destructive) { removing = plugin } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                        .help("Remover \(plugin.name)")
                        .accessibilityLabel("Remover \(plugin.name)")
                }
            }
            Button("Instalar plugin…") { plugins.chooseAndInstall() }
        } header: {
            Text("Instalados")
        } footer: {
            Text("Depois de instalar, adicione o widget pelo ícone de grade do painel ou em Configurações > Widgets. Para atualizar um plugin, instale a versão nova por cima.")
        }
        .confirmationDialog("Remover \"\(removing?.name ?? "")\"?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remover", role: .destructive) {
                if let removing { plugins.remove(removing.id) }
                removing = nil
            }
        } message: {
            Text("Os dados guardados por ele também são apagados.")
        }
        Section("Segurança") {
            Text("Cada plugin roda em um processo separado, sem acesso aos seus arquivos nem a outros aplicativos. A internet só é liberada nos domínios que você aprova ao instalar. Instale apenas plugins de quem você confia.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func detail(_ plugin: PluginService.Installed) -> String {
        if let problem = plugin.problem { return problem }
        let hosts = plugin.record.approvedHosts
        return ["Versão \(plugin.manifest?.version ?? "?")", plugin.manifest?.author,
                hosts.isEmpty ? "Sem internet" : "Internet: " + hosts.joined(separator: ", ")]
            .compactMap { $0 }.joined(separator: " · ")
    }
}
