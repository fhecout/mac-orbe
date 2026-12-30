import SwiftUI
import AppKit
import EventKit

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, screens, layout, appearance, orbe, interactions, animations, widgets, hotkeys, privacy, performance, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "Geral"
        case .screens: return "Telas"
        case .layout: return "Painel"
        case .appearance: return "Aparência"
        case .orbe: return "Orbe"
        case .interactions: return "Interações"
        case .animations: return "Animações"
        case .widgets: return "Widgets"
        case .hotkeys: return "Atalhos"
        case .privacy: return "Privacidade"
        case .performance: return "Desempenho"
        case .about: return "Sobre"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .screens: return "display.2"
        case .layout: return "rectangle.3.group"
        case .appearance: return "paintbrush"
        case .orbe: return "face.smiling"
        case .interactions: return "cursorarrow.motionlines"
        case .animations: return "wand.and.stars"
        case .widgets: return "square.grid.2x2"
        case .hotkeys: return "keyboard"
        case .privacy: return "hand.raised"
        case .performance: return "speedometer"
        case .about: return "info.circle"
        }
    }
}

final class SettingsNavigation: ObservableObject {
    static let shared = SettingsNavigation()
    @Published var section: SettingsSection = .general
}

struct SettingsView: View {
    @ObservedObject private var nav = SettingsNavigation.shared
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @State private var query = ""

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { nav.section }, set: { nav.section = $0 ?? .general })) {
                ForEach(SettingsSection.allCases.filter { $0.matches(query) }) { s in
                    SettingsSidebarRow(section: s).tag(s)
                }
            }
            .overlay {
                if !SettingsSection.allCases.contains(where: { $0.matches(query) }) {
                    Text("Nada encontrado para \"\(query)\".")
                        .font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).padding()
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { SettingsIdentity() }
            .searchable(text: $query, placement: .sidebar, prompt: "Buscar ajuste")
            .onChange(of: query) { _, _ in
                // Com um resultado só, já abre a página.
                let hits = SettingsSection.allCases.filter { $0.matches(query) }
                if !query.isEmpty, let first = hits.first, !hits.contains(nav.section) { nav.section = first }
            }
            .navigationSplitViewColumnWidth(214)
        } detail: {
            VStack(spacing: 0) {
                SettingsPageHeader(section: nav.section)
                if nav.section == .appearance || nav.section == .animations || nav.section == .interactions {
                    Divider().padding(.top, 10)
                    NotchLivePreview().frame(height: 150)
                    Divider()
                }
                if nav.section == .layout {
                    ScrollView { LayoutEditorPage() }
                } else {
                    Form {
                        switch nav.section {
                        case .general: GeneralSection()
                        case .screens: ScreensSection()
                        case .layout: EmptyView()
                        case .appearance: AppearanceSection()
                        case .orbe: OrbeSection()
                        case .interactions: InteractionsSection()
                        case .animations: AnimationsSection()
                        case .widgets: WidgetsSection()
                        case .hotkeys: HotkeysSection()
                        case .privacy: PrivacySection()
                        case .performance: PerformanceSection()
                        case .about: AboutSection()
                        }
                    }
                    .formStyle(.grouped)
                }
            }
            // Em tela cheia o conteúdo não estica até virar linhas compridas demais para ler.
            .frame(maxWidth: 940)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .navigationTitle("Configurações: \(nav.section.title)")
        }
        .frame(minWidth: 860, minHeight: 620)
        .tint(settings.accent)
    }
}

private func bind<T>(_ kp: ReferenceWritableKeyPath<AppSettings, T>) -> Binding<T> {
    let s = AppEnvironment.shared.settings
    return Binding(get: { s[keyPath: kp] }, set: { s[keyPath: kp] = $0 })
}

private struct SliderRow: View {
    let title: String
    let value: Binding<Double>
    let range: ClosedRange<Double>
    var step: Double = 0
    var format: (Double) -> String = { String(format: "%.2f", $0) }

    var body: some View {
        LabeledContent(title) {
            HStack {
                if step > 0 { Slider(value: value, in: range, step: step) } else { Slider(value: value, in: range) }
                Text(format(value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
            }
            .frame(width: 300)
        }
    }
}

// MARK: - Visualização ao vivo

/// Miniatura do notch que reflete as preferências na hora, com a mesma forma e as mesmas molas do notch real.
struct NotchLivePreview: View {
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @ObservedObject private var manager = AppEnvironment.shared.manager
    @State private var open = false

    var body: some View {
        let m = MotionSettings(settings)
        let closed = manager.closedSize
        let geometry = NotchGeometry(
            collapsedWidth: closed.width * 0.55, collapsedHeight: closed.height * 0.55,
            expandedWidth: CGFloat(settings.expandedWidth) * 0.55, expandedHeight: 118,
            topCornerRadius: open ? 7 : 4, bottomCornerRadius: open ? CGFloat(settings.cornerRadius) * 0.55 : 6,
            expansionProgress: open ? 1 : 0)
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(hex: 0x3A4A6B), Color(hex: 0x6B5B8A)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Rectangle().fill(.ultraThinMaterial).frame(height: closed.height * 0.55)
            ZStack(alignment: .top) {
                NotchBackground(theme: open ? settings.effectiveTheme : .black, blur: settings.blurIntensity, notchHeight: closed.height * 0.55, bodyHeight: 118, ambient: settings.accent.opacity(0.45))
                if open {
                    HStack(spacing: CGFloat(settings.spacing) * 0.55) {
                        ForEach(0..<2, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.12))
                        }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 8).padding(.top, closed.height * 0.55 + 4)
                    .frame(width: geometry.expandedWidth, height: geometry.expandedHeight)
                    .transition(.notchContent(m))
                }
            }
            .clipShape(DynamicNotchShape(geometry: geometry))
            .shadow(color: .black.opacity(open ? settings.shadow : 0), radius: 10, y: 5)
        }
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture { toggle() }
        .onHover { inside in
            guard settings.openOnHover else { return }
            withAnimation(inside ? SpringPresets.open(m) : SpringPresets.close(m)) { open = inside }
        }
        .overlay(alignment: .bottomTrailing) {
            Text("Passe o mouse ou clique para testar").font(.caption2).foregroundStyle(.white.opacity(0.7)).padding(6)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityLabel("Visualização do notch")
    }

    private func toggle() {
        let m = MotionSettings(settings)
        withAnimation(open ? SpringPresets.close(m) : SpringPresets.open(m)) { open.toggle() }
    }
}

// MARK: - Seções

private struct GeneralSection: View {
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @ObservedObject private var screens = AppEnvironment.shared.screens
    @ObservedObject private var updates = AppEnvironment.shared.updates
    @State private var launch = AppEnvironment.shared.launchAtLogin
    @State private var launchError = false

    var body: some View {
        Section {
            Toggle("Iniciar com o Mac", isOn: Binding(get: { launch }, set: { on in
                launchError = !AppEnvironment.shared.setLaunchAtLogin(on)
                launch = AppEnvironment.shared.launchAtLogin
            }))
            if launchError {
                Text("O macOS não aceitou o registro. Confira em Ajustes do Sistema > Geral > Itens de Início.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Abrir Itens de Início") { PermissionManager.openSettings(.loginItems) }
            }
            Toggle("Mostrar ícone na barra de menus", isOn: bind(\.showMenuBarIcon))
            Toggle("Mostrar no Dock", isOn: Binding(get: { settings.showInDock }, set: {
                settings.showInDock = $0
                AppEnvironment.shared.applyDockPolicy()
            }))
            if !settings.showMenuBarIcon && !settings.showInDock {
                Text("Sem ícone na barra de menus e no Dock, abra as configurações com o clique direito no notch.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        Section("Comportamento") {
            Toggle("Modo discreto (não mostrar atividades no notch fechado)", isOn: bind(\.discreetMode))
            Toggle("Pausar avisos temporários", isOn: bind(\.pauseActivities))
            LabeledContent("Idioma", value: "Português (Brasil)")
        }
        Section("Atualizações") {
            Toggle("Avisar quando houver versão nova", isOn: Binding(get: { settings.checkForUpdates }, set: {
                settings.checkForUpdates = $0
                updates.start()
            }))
            Toggle("Atualizar automaticamente", isOn: Binding(get: { settings.autoUpdate }, set: {
                settings.autoUpdate = $0
                updates.start()
            }))
            LabeledContent(updateStatus) {
                if case .downloading(let fraction) = updates.install {
                    ProgressView(value: fraction).frame(width: 140).accessibilityLabel("Baixando a atualização")
                } else if updates.install == .installing {
                    ProgressView().controlSize(.small)
                } else if updates.available != nil {
                    Button("Atualizar agora") { updates.update() }.buttonStyle(.borderedProminent)
                } else {
                    Button("Verificar agora") { updates.check() }.disabled(updates.status == .checking)
                }
            }
            if case .failed(let reason) = updates.install, let release = updates.available {
                Text(reason).font(.caption).foregroundStyle(.orange)
                Link("Baixar pela página da versão", destination: release.url)
            }
            Text("Com as duas opções desligadas, o Mac Orbe não consulta nada sozinho. Com uma delas ligada, ele pergunta ao GitHub qual é a última versão ao abrir e uma vez por dia. No automático, baixa a versão nova, confere o arquivo e reabre atualizado quando o Mac estiver parado. Depois de atualizar, o macOS pode pedir as permissões de novo.")
                .font(.caption).foregroundStyle(.secondary)
        }
        Section("Indicadores na barra de menus") {
            ForEach([("timer", "Temporizador"), ("battery", "Bateria"), ("music", "Música")], id: \.0) { key, title in
                Toggle(title, isOn: Binding(
                    get: { settings.menuBarIndicators.contains(key) },
                    set: { on in
                        var list = settings.menuBarIndicators.filter { $0 != key }
                        if on { list.append(key) }
                        settings.menuBarIndicators = list
                    }))
            }
            Text("O macOS não oferece uma forma pública de reorganizar ou esconder itens de outros aplicativos na barra de menus, então o Mac Orbe só controla os próprios indicadores.")
                .font(.caption).foregroundStyle(.secondary)
        }
        BackupSection()
    }
}

private extension GeneralSection {
    var updateStatus: String {
        if updates.install == .installing { return "Instalando…" }
        if case .downloading(let fraction) = updates.install { return "Baixando… \(Int(fraction * 100))%" }
        switch updates.status {
        case .idle: return "Versão \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")"
        case .checking: return "Verificando…"
        case .upToDate: return "Você está na versão mais recente"
        case .failed: return "Não foi possível verificar"
        case .available(let release): return "Versão \(release.version) disponível"
        }
    }
}

private struct AppearanceSection: View {
    @ObservedObject private var settings = AppEnvironment.shared.settings

    var body: some View {
        Section("Estilo") {
            Picker("Tema do painel", selection: bind(\.themeRaw)) {
                ForEach(NotchTheme.allCases) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            if settings.theme != .black {
                SliderRow(title: "Intensidade do desfoque", value: bind(\.blurIntensity), range: 0...1, format: { "\(Int($0 * 100))%" })
            }
            if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
                Text("\"Reduzir transparência\" está ligado no macOS, então o tema preto é usado.").font(.caption).foregroundStyle(.secondary)
            }
            LabeledContent("Cor de destaque") {
                HStack(spacing: 8) {
                    ForEach(NotchColors.accentNames, id: \.self) { name in
                        Circle().fill(NotchColors.accent(named: name)).frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(Color.primary, lineWidth: settings.accentName == name ? 2 : 0).padding(-3))
                            .onTapGesture { settings.accentName = name }
                            .accessibilityLabel(name)
                    }
                }
            }
        }
        Section("Forma") {
            SliderRow(title: "Largura extra do notch fechado", value: bind(\.closedExtraWidth), range: 0...60, step: 2, format: { "\(Int($0)) pt" })
            SliderRow(title: "Largura do painel aberto", value: bind(\.expandedWidth), range: 520...820, step: 10, format: { "\(Int($0)) pt" })
            SliderRow(title: "Curvatura", value: bind(\.cornerRadius), range: 10...36, step: 1, format: { "\(Int($0)) pt" })
            SliderRow(title: "Espaçamento", value: bind(\.spacing), range: 4...14, step: 1, format: { "\(Int($0)) pt" })
            SliderRow(title: "Sombra", value: bind(\.shadow), range: 0...0.7, format: { "\(Int($0 * 100))%" })
            SliderRow(title: "Escala dos componentes", value: bind(\.contentScale), range: 0.85...1.25, step: 0.05, format: { "\(Int($0 * 100))%" })
        }
        Section("Medidores do sistema") {
            Picker("Formato", selection: bind(\.gaugeStyleRaw)) {
                ForEach(GaugeStyle.allCases) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
        }
    }
}

private struct OrbeSection: View {
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @State private var preview = OrbeMode.none
    @ObservedObject private var state = OrbeState.shared

    var body: some View {
        Section("Visual") {
            Picker("Prévia", selection: $preview) {
                ForEach(OrbeMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(OrbeLook.allCases) { card($0) }
            }
            LabeledContent("Cor do visual escolhido") {
                HStack(spacing: 8) {
                    Button("Original") { settings.orbeColor = 0 }.disabled(settings.orbeColor == 0)
                    ForEach(OrbePalette.choices, id: \.hex) { choice in
                        Button {
                            settings.orbeColor = choice.hex
                        } label: {
                            Circle().fill(Color(hex: UInt32(choice.hex))).frame(width: 18, height: 18)
                                .overlay(Circle().strokeBorder(Color.primary, lineWidth: settings.orbeColor == choice.hex ? 2 : 0).padding(-3))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(choice.name)
                    }
                }
            }
            Toggle("Mostrar o Orbe no notch fechado", isOn: Binding(
                get: { settings.orbeInNotch },
                set: {
                    settings.orbeInNotch = $0
                    AppEnvironment.shared.manager.refreshBaseState()
                    AppEnvironment.shared.manager.objectWillChange.send()
                }))
        }
        Section("Modos") {
            Picker("Modo do Orbe", selection: bind(\.orbeModeRaw)) {
                Text("Automático").tag("auto")
                ForEach([OrbeMode.dnd, .work, .personal]) { Text($0.title).tag($0.rawValue) }
            }
            Text("Depois de 2 minutos sem mexer no Mac, o Orbe tira uma soneca.")
            if state.systemFocus == nil {
                Text("Para acompanhar o foco sem liberar nada: Ajustes do Sistema > Foco > escolha o foco > Filtros de foco > Adicionar > Mac Orbe, e escolha o modo.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Se preferir não configurar cada foco, ligue o Mac Orbe em Acesso Total ao Disco e reabra o app. Ele só lê o registro de qual foco está ligado.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Abrir Acesso Total ao Disco…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                        NSWorkspace.shared.open(url)
                    }
                }
            } else {
                Text("No automático, o Orbe acompanha o foco do macOS: Não perturbe, Trabalho e Pessoal.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func card(_ look: OrbeLook) -> some View {
        let chosen = settings.orbeLook == look
        return Button {
            settings.orbeLook = look
            settings.orbeColor = 0
        } label: {
            VStack(spacing: 8) {
                OrbeFigure(width: 54, style: OrbeStyle(look: look, colorHex: chosen ? settings.orbeColor : 0, mode: preview, mood: .idle))
                    .frame(height: 64, alignment: .bottom)
                Text(look.title).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(chosen ? settings.accent : Color.clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

private struct InteractionsSection: View {
    @ObservedObject private var settings = AppEnvironment.shared.settings
    var body: some View {
        Section("Abrir e fechar") {
            Toggle("Abrir ao passar o mouse", isOn: bind(\.openOnHover))
            Toggle("Mostrar uma prévia antes de abrir (música, agente ou reunião)", isOn: bind(\.hoverPreview))
            if settings.hoverPreview {
                SliderRow(title: "Tempo na prévia até abrir", value: bind(\.previewDwell), range: 0.2...2, format: { "\(Int($0 * 1000)) ms" })
            }
            Toggle("Abrir com clique", isOn: bind(\.openOnClick))
            Toggle("Fixar quando aberto com clique", isOn: bind(\.pinOnClick))
            SliderRow(title: "Tempo para abrir", value: bind(\.openDelay), range: 0.02...0.8, format: { "\(Int($0 * 1000)) ms" })
            SliderRow(title: "Tempo para fechar", value: bind(\.closeDelay), range: 0.1...1.5, format: { "\(Int($0 * 1000)) ms" })
            SliderRow(title: "Área de ativação", value: bind(\.activationPadding), range: 0...24, step: 1, format: { "\(Int($0)) pt" })
            Text("Um tempo para abrir maior faz o notch ignorar passagens rápidas do cursor.").font(.caption).foregroundStyle(.secondary)
        }
        Section("Trackpad") {
            Toggle("Gestos (deslizar entre páginas, para baixo abre, para cima recolhe)", isOn: bind(\.gesturesEnabled))
            Toggle("Resposta tátil ao abrir", isOn: bind(\.haptics))
        }
        Section("Brilho e som") {
            Toggle("Brilho na borda que segue o cursor", isOn: bind(\.pointerGlow))
            Toggle("Sons discretos (abrir, fechar e agente terminou)", isOn: bind(\.soundsEnabled))
            if settings.soundsEnabled {
                SliderRow(title: "Volume dos sons", value: bind(\.soundsVolume), range: 0.05...1, format: { "\(Int($0 * 100))%" })
            }
            Text("Arraste a barra de cima do painel para baixo para fixar ou soltar o painel.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct AnimationsSection: View {
    // Sem observar as preferências, a página não se redesenha e o controle parece travado.
    @ObservedObject private var settings = AppEnvironment.shared.settings

    var body: some View {
        Section("Movimento") {
            SliderRow(title: "Velocidade", value: bind(\.motionSpeed), range: 0.5...2, format: { String(format: "%.1f×", $0) })
            SliderRow(title: "Elasticidade", value: bind(\.motionBounce), range: 0...0.45, format: { "\(Int($0 * 100))%" })
            SliderRow(title: "Intensidade", value: bind(\.motionIntensity), range: 0...1.5, format: { "\(Int($0 * 100))%" })
            Toggle("Movimento reduzido", isOn: bind(\.reduceMotion))
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                Text("\"Reduzir movimento\" está ligado no macOS e é respeitado.").font(.caption).foregroundStyle(.secondary)
            }
        }
        Section("Detalhes") {
            Toggle("Animações laterais (estado compacto)", isOn: bind(\.sideAnimations))
            Toggle("Transições entre páginas e widgets", isOn: bind(\.widgetTransitions))
        }
    }
}

private struct WidgetsSection: View {
    @ObservedObject private var layout = AppEnvironment.shared.layout
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @ObservedObject private var calendar = AppEnvironment.shared.calendar
    @ObservedObject private var timer = AppEnvironment.shared.timer
    @ObservedObject private var downloads = AppEnvironment.shared.downloads
    @ObservedObject private var wellbeing = AppEnvironment.shared.wellbeing
    @ObservedObject private var chat = AppEnvironment.shared.chat
    @ObservedObject private var pulls = AppEnvironment.shared.pulls
    @ObservedObject private var rhythm = AppEnvironment.shared.rhythm
    @ObservedObject private var usage = AppEnvironment.shared.usage
    @State private var newRepo = ""

    var body: some View {
        Section {
            LabeledContent {
                Button("Abrir o editor") { SettingsNavigation.shared.section = .layout }
            } label: {
                Text("Páginas e widgets do painel")
                Text("\(layout.pages.count) páginas · mover, redimensionar e adicionar pelo catálogo")
            }
        }
        Section("Música") {
            Toggle("Ativar música", isOn: bind(\.musicEnabled))
            Toggle("Pausar a música durante chamadas do Discord", isOn: Binding(get: { settings.pauseMusicOnCalls }, set: {
                settings.pauseMusicOnCalls = $0; AppEnvironment.shared.audio.reschedule() }))
            Toggle("Pausar a música quando um vídeo começa no navegador", isOn: Binding(get: { settings.pauseMusicOnVideo }, set: {
                settings.pauseMusicOnVideo = $0; AppEnvironment.shared.audio.reschedule() }))
            Toggle("Retomar a música depois", isOn: bind(\.resumeMusicAfter))
            Text("O Mac Orbe só retoma a música que ele mesmo pausou, e só se você não tiver mexido no player nesse meio tempo. Ele sabe que há uma chamada ou um vídeo porque o macOS informa quais apps estão usando o microfone ou tocando som; nada é gravado.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("O Orbe dança no ritmo da música", isOn: bind(\.danceToMusic))
            if settings.danceToMusic, rhythm.silent {
                Text("Só está chegando silêncio. Libere o Mac Orbe em Ajustes do Sistema, Privacidade e Segurança, Gravação de Tela e Áudio do Sistema.")
                    .font(.caption).foregroundStyle(.orange)
            }
            Text("Com isto ligado, o Orbe ouve só o som do Spotify ou do Apple Music, e só com o painel aberto, para pular nas batidas: música agitada, ele agita; música calma, ele acalma. Nada é gravado. O macOS pede a permissão de áudio do sistema na primeira vez. Desligado, ele dança num ritmo fixo.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Controle por Automação (Apple Music e Spotify)", isOn: bind(\.musicAutomation))
            Text("YouTube, Safari e Chrome não oferecem interface pública de controle, então não aparecem aqui.").font(.caption).foregroundStyle(.secondary)
        }
        Section("Calendário") {
            Toggle("Ativar calendário", isOn: Binding(get: { settings.calendarEnabled && calendar.authorized },
                                                       set: { $0 ? calendar.enable() : calendar.disable() }))
            Toggle("Avisar 5 minutos antes das reuniões", isOn: bind(\.meetingAlerts))
            Toggle("Modo de privacidade (esconder títulos)", isOn: bind(\.privacyMode))
            ForEach(calendar.calendars, id: \.calendarIdentifier) { cal in
                Toggle(isOn: Binding(get: { !settings.calendarExcluded.contains(cal.calendarIdentifier) },
                                     set: { calendar.setCalendar(cal.calendarIdentifier, visible: $0) })) {
                    HStack { Circle().fill(Color(nsColor: cal.color)).frame(width: 8, height: 8); Text(cal.title) }
                }
            }
        }
        Section("Temporizador") {
            Stepper("Foco do Pomodoro: \(timer.focusMinutes) min", value: $timer.focusMinutes, in: 5...90, step: 5)
            Stepper("Pausa do Pomodoro: \(timer.breakMinutes) min", value: $timer.breakMinutes, in: 1...30)
            Stepper("Meta diária de concentração: \(timer.goalMinutes) min", value: $timer.goalMinutes, in: 15...600, step: 15)
            Toggle("Som ao terminar", isOn: bind(\.timerSound))
        }
        Section("Avisos do Orbe") {
            Toggle("Avisar quando um download terminar", isOn: Binding(get: { settings.downloadAlerts }, set: {
                settings.downloadAlerts = $0; AppEnvironment.shared.downloads.start() }))
            if settings.downloadAlerts, downloads.denied {
                Text("O macOS não liberou a pasta Downloads. Libere em Ajustes do Sistema, Privacidade e Segurança, Arquivos e Pastas.")
                    .font(.caption).foregroundStyle(.orange)
            }
            Text("O Mac Orbe olha só o nome e o tamanho do que chega na pasta Downloads. O macOS pede a permissão da pasta quando você liga esta opção.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Lembrar de beber água", isOn: Binding(get: { settings.waterReminders }, set: {
                settings.waterReminders = $0; AppEnvironment.shared.wellbeing.start() }))
            if settings.waterReminders {
                Stepper("A cada \(settings.waterInterval) min", value: Binding(get: { settings.waterInterval }, set: {
                    settings.waterInterval = $0; AppEnvironment.shared.wellbeing.start() }), in: 15...180, step: 15)
                LabeledContent("Copos hoje", value: "\(wellbeing.glasses)")
            }
            Toggle("Lembrar de fazer uma pausa", isOn: Binding(get: { settings.breakReminders }, set: {
                settings.breakReminders = $0; AppEnvironment.shared.wellbeing.start() }))
            if settings.breakReminders {
                Stepper("Depois de \(settings.breakInterval) min direto no Mac", value: Binding(get: { settings.breakInterval }, set: {
                    settings.breakInterval = $0; AppEnvironment.shared.wellbeing.start() }), in: 20...120, step: 10)
            }
            Text("Os lembretes não aparecem se você já estiver longe do Mac.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Humor do Orbe (sono com bateria fraca, suor com o Mac pesado)", isOn: bind(\.orbeMoods))
            Toggle("Avisar quando um fone Bluetooth conectar", isOn: bind(\.headphoneAlerts))
        }
        Section("Uso dos agentes") {
            ForEach(usage.accounts) { account in
                Toggle(isOn: Binding(get: { settings.usageAccounts.contains(account.id) }, set: { usage.setEnabled(account, $0) })) {
                    Text("Claude Code (\(account.label))")
                    Text(usage.errors[account.id] ?? "~/\(account.folder.lastPathComponent)")
                }
            }
            Toggle("Mostrar a porcentagem ao lado do anel", isOn: bind(\.usagePercent))
            if usage.accounts.isEmpty { Text("Não encontrei o Claude Code neste Mac.").foregroundStyle(.secondary) }
            ForEach(UsageAgent.allCases) { agent in
                let isMissing = usage.missingAgents.contains(agent)
                Toggle(isOn: Binding(get: { usage.isEnabled(agent) && !isMissing }, set: { usage.setEnabled(agent, $0) })) {
                    Text(agent.name)
                    Text(isMissing ? "Não encontrado neste Mac" : usage.errors[agent.id] ?? "Consulta \(agent.company) com o login do \(agent.name)")
                }
                .disabled(isMissing)
            }
            Text("O anel no notch enche conforme a janela mais curta do plano: 5 horas, quando existe, ou a semana. Para ver as porcentagens, adicione o widget Uso dos agentes em Painel.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Claude Code: ligar uma conta acrescenta o Mac Orbe à status line no settings.json dela; a que você já usa continua funcionando, e uma cópia do arquivo fica ao lado. A cada 5 minutos o Mac Orbe também pede ao Claude Code o total da conta, que já inclui o site e o app. Nenhuma mensagem é enviada e o Mac Orbe não lê o seu login. Vale em planos pagos.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Codex, Antigravity e Grok: o Mac Orbe executa o comando de cada um a cada 15 minutos e ao abrir o painel. A própria ferramenta faz a consulta pela internet. O Mac Orbe não lê o seu login nem muda as configurações delas.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { usage.locateAgents() }
        Section("Código") {
            ForEach(settings.watchedRepos, id: \.self) { repo in
                HStack {
                    Text(repo).font(.system(.body, design: .monospaced))
                    Spacer()
                    Text(pulls.status[repo] ?? "").foregroundStyle(.secondary)
                    Button { settings.watchedRepos.removeAll { $0 == repo }; pulls.start() } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                }
            }
            HStack {
                TextField("Repositório público (ex.: fhecout/mac-orbe)", text: $newRepo)
                Button("Acompanhar") {
                    let repo = newRepo.trimmingCharacters(in: .whitespaces)
                    if PullRequestService.isValid(repo), !settings.watchedRepos.contains(repo) {
                        settings.watchedRepos.append(repo)
                        pulls.start()
                    }
                    newRepo = ""
                }
                .disabled(!PullRequestService.isValid(newRepo.trimmingCharacters(in: .whitespaces)))
            }
            Text("O Orbe avisa quando chega um pull request novo. A consulta é feita ao GitHub a cada 5 minutos, sem conta, e vale só para repositórios públicos. Para avisar quando um build ou um comando termina, use Scripts/orbe (veja Documentation/AGENTES.md).")
                .font(.caption).foregroundStyle(.secondary)
        }
        Section("ChatGPT") {
            Picker("Quando eu perguntar pelo cartão", selection: bind(\.chatMode)) {
                Text("Perguntar na primeira vez").tag("ask")
                Text("Responder dentro do Mac Orbe").tag("inline")
                Text("Copiar e abrir o ChatGPT").tag("app")
            }
            LabeledContent("Codex", value: chat.codexPath ?? "Não encontrado neste Mac")
            Text("A resposta dentro do Mac Orbe vem pelo Codex, a ferramenta oficial da OpenAI, com a conta do ChatGPT que você conectou nele. A pergunta vai para a OpenAI, como iria pelo app. Ela não aparece no histórico do ChatGPT e cada pergunta é independente da anterior.")
                .font(.caption).foregroundStyle(.secondary)
        }
        Section("Sistema") {
            Toggle("Avisos de bateria (conectou, desconectou, fraca)", isOn: bind(\.batteryAlerts))
            Text("Temperatura não é exibida: o macOS não oferece uma interface pública para lê-la.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct HotkeysSection: View {
    @ObservedObject private var hotkeys = AppEnvironment.shared.hotkeys
    @State private var recording: HotKeyAction?
    @State private var monitor: Any?

    var body: some View {
        Section {
            ForEach(HotKeyAction.allCases) { action in
                LabeledContent(action.title) {
                    HStack {
                        Button(recording == action ? "Pressione as teclas…" : (hotkeys.combos[action]?.display ?? "Definir")) {
                            startRecording(action)
                        }
                        .frame(minWidth: 130)
                        Button { hotkeys.set(nil, for: action) } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless).disabled(hotkeys.combos[action] == nil)
                            .help("Remover atalho")
                    }
                }
            }
            Button("Restaurar atalhos padrão") { hotkeys.resetDefaults() }
        } footer: {
            Text("Use pelo menos uma tecla modificadora (⌃, ⌥, ⇧ ou ⌘). Esc cancela a gravação. O atalho vale em todos os programas: enquanto o print usa ⇧⌘S, o \"Salvar como\" dos outros aplicativos não recebe essas teclas.")
        }
        .onDisappear { stopRecording() }
    }

    private func startRecording(_ action: HotKeyAction) {
        stopRecording()
        recording = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stopRecording(); return nil }
            let mods = KeyCombo.carbonModifiers(event.modifierFlags)
            guard mods != 0 else { return nil }
            let label = (event.charactersIgnoringModifiers ?? "?").uppercased()
            hotkeys.set(KeyCombo(keyCode: UInt32(event.keyCode), modifiers: mods, label: label), for: action)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
    }
}

private struct PrivacySection: View {
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @ObservedObject private var clipboard = AppEnvironment.shared.clipboard
    @ObservedObject private var agents = AppEnvironment.shared.agents
    @ObservedObject private var badges = AppEnvironment.shared.badges
    @ObservedObject private var calendar = AppEnvironment.shared.calendar
    @State private var newExcluded = ""
    @State private var confirmErase = false

    var body: some View {
        Section("Permissões do macOS") {
            permission("Câmera (espelho)", PermissionManager.describe(PermissionManager.cameraStatus == .authorized,
                       undetermined: PermissionManager.cameraStatus == .notDetermined), .camera)
            permission("Calendário", PermissionManager.describe(PermissionManager.calendarStatus == .fullAccess,
                       undetermined: PermissionManager.calendarStatus == .notDetermined), .calendars)
            permission("Automação (música)", settings.musicAutomation ? "Em uso" : "Desligada", .automation)
            permission("Gravação de Tela (print)", ScreenshotService.allowed ? "Permitida" : "Ainda não permitida", .screen)
            Text("Cada permissão só é pedida quando você liga o recurso. O notch básico funciona sem nenhuma.").font(.caption).foregroundStyle(.secondary)
        }
        Section("Área de transferência") {
            Toggle("Guardar histórico local", isOn: Binding(get: { settings.clipboardEnabled }, set: { clipboard.setEnabled($0) }))
            Toggle("Pausar monitoramento", isOn: bind(\.clipboardPaused)).disabled(!settings.clipboardEnabled)
            Stepper("Tamanho máximo: \(settings.clipboardMax) itens", value: bind(\.clipboardMax), in: 10...300, step: 10)
            Stepper(settings.clipboardExpiryDays == 0 ? "Expiração: nunca" : "Expiração: \(settings.clipboardExpiryDays) dias",
                    value: bind(\.clipboardExpiryDays), in: 0...90)
            DisclosureGroup("Aplicativos ignorados (\(settings.clipboardExcluded.count))") {
                ForEach(settings.clipboardExcluded, id: \.self) { id in
                    HStack {
                        Text(id).font(.system(.body, design: .monospaced))
                        Spacer()
                        Button { settings.clipboardExcluded.removeAll { $0 == id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                HStack {
                    TextField("Identificador (ex.: com.empresa.app)", text: $newExcluded)
                    Button("Adicionar") {
                        let id = newExcluded.trimmingCharacters(in: .whitespaces)
                        if !id.isEmpty, !settings.clipboardExcluded.contains(id) { settings.clipboardExcluded.append(id) }
                        newExcluded = ""
                    }
                }
            }
            Button("Limpar histórico") { clipboard.clear(includingPinned: true) }
            Text("Conteúdo marcado como confidencial e o que vem de gerenciadores de senhas nunca é guardado.").font(.caption).foregroundStyle(.secondary)
        }
        Section("Agentes de IA") {
            Toggle("Receber atividades de agentes (somente neste Mac)", isOn: Binding(get: { settings.agentsEnabled }, set: {
                settings.agentsEnabled = $0
                agents.start()
            }))
            LabeledContent("Endereço", value: "http://127.0.0.1:\(agents.port)/event")
            LabeledContent("Estado", value: agents.listening ? "Escutando" : (agents.lastError ?? "Desligado"))
            Text("O Mac Orbe só mostra o que o agente envia. Não lê conversas nem credenciais. O Claude Code avisa pelos ganchos em ~/.claude/settings.json; veja Documentation/AGENTES.md.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Enviar evento de teste") {
                agents.ingest(["source": "Claude Code", "status": "done", "title": "Tudo funcionando.", "project": "Mac Orbe"])
            }
        }
        Section("Notificações dos aplicativos") {
            Toggle("Mostrar os contadores do Dock (Discord, WhatsApp, ChatGPT…)", isOn: Binding(get: { settings.appBadgesEnabled }, set: { badges.setEnabled($0) }))
            if settings.appBadgesEnabled {
                permission("Acessibilidade", badges.trusted ? "Permitida" : "Falta permitir", .accessibility)
            }
            Text("O Mac Orbe lê só o número vermelho que o Dock já mostra, nunca o conteúdo das mensagens. Precisa da permissão de Acessibilidade, pedida apenas quando você liga esta opção.")
                .font(.caption).foregroundStyle(.secondary)
        }
        Section("Dados") {
            LabeledContent("Onde ficam", value: AppPaths.support.path)
            Button("Mostrar pasta no Finder") { NSWorkspace.shared.activateFileViewerSelecting([AppPaths.support]) }
            Button("Apagar todos os dados do Mac Orbe…", role: .destructive) { confirmErase = true }
                .confirmationDialog("Apagar notas, histórico, bandeja, atalhos e preferências do Mac Orbe?", isPresented: $confirmErase) {
                    Button("Apagar tudo", role: .destructive) { AppEnvironment.shared.eraseAllData() }
                } message: {
                    Text("Seus arquivos originais não são tocados. Esta ação não pode ser desfeita.")
                }
            Text("Sem telemetria, sem conta, sem servidor. As conexões de rede são só estas: a capa do álbum do Spotify, quando a música está ativa; a pergunta ao ChatGPT, quando você escolhe responder aqui; a lista de pull requests no GitHub, se você cadastrar um repositório; o uso do plano no Codex, Antigravity e Grok, consultado por eles, se você ligar; a consulta e o download de versão nova no GitHub, se você ligar ou pedir; e o ping e o teste de velocidade, quando você clica em Testar.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func permission(_ title: String, _ status: String, _ pane: PermissionManager.Pane) -> some View {
        LabeledContent(title) {
            HStack {
                Text(status).foregroundStyle(.secondary)
                Button("Ajustes") { PermissionManager.openSettings(pane) }
            }
        }
    }
}

private struct PerformanceSection: View {
    // Sem observar as preferências, a página não se redesenha e o controle parece travado.
    @ObservedObject private var settings = AppEnvironment.shared.settings

    var body: some View {
        Section {
            Toggle("Modo econômico", isOn: bind(\.ecoMode))
            Toggle("Reduzir atualizações quando estiver na bateria", isOn: bind(\.lowPowerOnBattery))
            SliderRow(title: "Frequência das métricas do sistema", value: bind(\.refreshInterval), range: 1...10, step: 1, format: { "a cada \(Int($0)) s" })
        } footer: {
            Text("Widgets invisíveis ficam suspensos: as métricas do sistema, a câmera e as animações só rodam enquanto estão na tela. Com o painel fechado e sem atividade, o Mac Orbe não tem temporizadores de interface ativos.")
        }
    }
}

private struct AboutSection: View {
    @ObservedObject private var screens = AppEnvironment.shared.screens
    @State private var copied = false

    private var diagnostics: String {
        let m = screens.metrics
        let info = Bundle.main.infoDictionary
        return """
        Mac Orbe \(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))
        macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
        Tela: \(m.screenName) \(Int(m.screenFrame.width))×\(Int(m.screenFrame.height)) @\(Int(m.scale))x, \(m.maxFPS) Hz
        Notch: \(m.hasPhysicalNotch ? "físico" : "simulado") \(Int(m.notchWidth))×\(String(format: "%.1f", m.notchHeight)) pt
        Telas conectadas: \(NSScreen.screens.count)
        Estado: \(AppEnvironment.shared.manager.state.rawValue)
        """
    }

    var body: some View {
        Section {
            LabeledContent("Nome", value: "Mac Orbe")
            LabeledContent("Versão", value: "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
            LabeledContent("Aplicativo", value: "Implementação própria em Swift, SwiftUI e AppKit. Código aberto, licença MIT.")
        }
        ContributorsSection()
        Section("Licenças") {
            Text("O Mac Orbe não usa bibliotecas de terceiros. Só frameworks da Apple incluídos no macOS.")
        }
        Section("Diagnóstico") {
            Text(diagnostics).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            Button(copied ? "Copiado" : "Copiar diagnóstico") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(diagnostics, forType: .string)
                copied = true
            }
            Text("O diagnóstico não inclui nomes de arquivos, músicas, eventos nem textos copiados.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
