import SwiftUI

/// Cor e resumo de cada página das configurações.
extension SettingsSection {
    var tint: Color {
        switch self {
        case .general: return Color(hex: 0x8E8E93)
        case .screens: return NotchColors.blue
        case .layout: return Color(hex: 0x30A46C)
        case .appearance: return NotchColors.pink
        case .orbe: return Orbe.yellow
        case .interactions: return NotchColors.orange
        case .animations: return NotchColors.purple
        case .widgets: return Color(hex: 0x0FA3B1)
        case .plugins: return Color(hex: 0x5E5CE6)
        case .hotkeys: return Color(hex: 0x636366)
        case .privacy: return Color(hex: 0x5E5CE6)
        case .performance: return NotchColors.red
        case .about: return Color(hex: 0x8E8E93)
        }
    }

    var summary: String {
        switch self {
        case .general: return "Abrir com o Mac, ícones e avisos."
        case .screens: return "Escolha em quais monitores o Orbe aparece."
        case .layout: return "Monte as páginas do painel: mova, redimensione e adicione widgets."
        case .appearance: return "Tema, cor de destaque e forma do notch."
        case .orbe: return "Visual do Orbe e como ele muda com o Mac."
        case .interactions: return "Como o notch abre, fecha e reage ao cursor."
        case .animations: return "Velocidade e força dos movimentos."
        case .widgets: return "Música, calendário, temporizador e avisos do Orbe."
        case .plugins: return "Instale widgets novos sem recompilar o aplicativo."
        case .hotkeys: return "Atalhos de teclado que funcionam em qualquer aplicativo."
        case .privacy: return "Permissões do macOS e o que fica guardado no Mac."
        case .performance: return "Bateria e frequência de atualização."
        case .about: return "Versão, quem faz o Mac Orbe e diagnóstico."
        }
    }
}

extension SettingsSection {
    /// Palavras que levam a esta página pela busca da barra lateral.
    var keywords: String {
        switch self {
        case .general: return "iniciar login dock barra de menus ícone discreto avisos idioma backup exportar importar restaurar padrão atualizações versão nova"
        case .screens: return "monitor monitores tela telas externo display tela cheia identificar avisos cursor"
        case .layout: return "painel páginas widgets catálogo mover arrastar tamanho adicionar remover editar largura colunas"
        case .orbe: return "orbe visual bichinho dj dev cor foco soneca não perturbe trabalho pessoal notch"
        case .appearance: return "tema cor destaque vidro liquid glass desfoque curvatura sombra escala largura medidores"
        case .interactions: return "mouse passar clique abrir fechar prévia trackpad gestos tátil brilho som volume fixar"
        case .animations: return "velocidade elasticidade intensidade movimento reduzido transições"
        case .widgets: return "música spotify apple music dança ritmo calendário reuniões temporizador pomodoro download água pausa humor fone bluetooth pull request github chatgpt codex bateria"
        case .plugins: return "plugin plugins instalar repositório github gitlab bitbucket widget extensão"
        case .widgets: return "música spotify apple music dança ritmo calendário reuniões temporizador pomodoro download água pausa humor fone bluetooth pull request github chatgpt codex bateria claude uso limite porcentagem antigravity grok"
        case .hotkeys: return "atalhos teclado teclas print captura tela screenshot"
        case .privacy: return "permissões câmera calendário automação área de transferência histórico agentes notificações dados apagar"
        case .performance: return "bateria econômico métricas frequência desempenho"
        case .about: return "versão licenças diagnóstico criador dono contribuições contribuidores quem fez"
        }
    }

    func matches(_ query: String) -> Bool {
        let fold: (String) -> String = { $0.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }
        let q = fold(query.trimmingCharacters(in: .whitespaces))
        return q.isEmpty || fold(title + " " + summary + " " + keywords).contains(q)
    }
}

/// Quadradinho colorido com o símbolo da página, como nos Ajustes do Sistema.
struct SettingsTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(tint)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.52, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}

/// Linha da barra lateral.
struct SettingsSidebarRow: View {
    let section: SettingsSection

    var body: some View {
        Label {
            Text(section.title)
        } icon: {
            SettingsTile(symbol: section.symbol, tint: section.tint)
        }
        .padding(.vertical, 2)
    }
}

/// Topo da barra lateral: o Orbe, o nome do aplicativo e a versão.
struct SettingsIdentity: View {
    @State private var hovering = false

    private var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String).map { "Versão \($0)" } ?? ""
    }

    var body: some View {
        HStack(spacing: 10) {
            OrbeFigure(width: 30, mood: hovering ? .happy : .idle)
                .frame(width: 34, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("Mac Orbe").font(.system(size: 14, weight: .semibold))
                Text(version).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
    }
}

/// Cabeçalho de cada página: diz onde a pessoa está e o que dá para ajustar ali.
struct SettingsPageHeader: View {
    let section: SettingsSection

    var body: some View {
        HStack(spacing: 12) {
            SettingsTile(symbol: section.symbol, tint: section.tint, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(section.title).font(.system(size: 20, weight: .semibold))
                Text(section.summary).font(.system(size: 12.5)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .padding(.top, 4)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
