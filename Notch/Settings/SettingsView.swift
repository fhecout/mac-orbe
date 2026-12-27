import SwiftUI
import AppKit
import EventKit

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, screens, appearance, interactions, animations, widgets, plugins, hotkeys, privacy, performance, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "Geral"
        case .screens: return "Telas"
        case .appearance: return "Aparência"
        case .interactions: return "Interações"
        case .animations: return "Animações"
        case .widgets: return "Widgets"
        case .plugins: return "Plugins"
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
        case .appearance: return "paintbrush"
        case .interactions: return "cursorarrow.motionlines"
        case .animations: return "wand.and.stars"
        case .widgets: return "square.grid.2x2"
        case .plugins: return "puzzlepiece.extension"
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

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: Binding(get: { nav.section }, set: { nav.section = $0 ?? .general })) { s in
                Label(s.title, systemImage: s.symbol).tag(s)
            }
            .navigationSplitViewColumnWidth(190)
        } detail: {
            VStack(spacing: 0) {
                if nav.section == .appearance || nav.section == .animations || nav.section == .interactions {
                    NotchLivePreview().frame(height: 150)
                    Divider()
                }
                Form {
                    switch nav.section {
                    case .general: GeneralSection()
                    case .screens: ScreensSection()
                    case .appearance: AppearanceSection()
                    case .interactions: InteractionsSection()
                    case .animations: AnimationsSection()
                    case .widgets: WidgetsSection()
                    case .plugins: PluginsSection()
                    case .hotkeys: HotkeysSection()
                    case .privacy: PrivacySection()
                    case .performance: PerformanceSection()
                    case .about: AboutSection()
                    }
                }
                .formStyle(.grouped)
            }
            .navigationTitle(nav.section.title)
        }
        .frame(minWidth: 780, minHeight: 560)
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

// MARK: - Telas

private struct ScreensSection: View {
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @ObservedObject private var screens = AppEnvironment.shared.screens

    private func detail(_ s: ScreenInfo) -> String {
        let size = "\(Int(s.frame.width)) × \(Int(s.frame.height))"
        return (s.hasNotch ? "Com notch" : "Sem notch, o Orbe aparece como uma ilha no topo") + " · " + size
    }

    /// Com todas desligadas o Orbe volta para a tela padrão, então a última ligada não pode ser desligada.
    private func isLastAllowed(_ s: ScreenInfo) -> Bool {
        let on = screens.connected.filter { !settings.excludedScreens.contains($0.id) }
        return on.count == 1 && on.first?.id == s.id
    }

    var body: some View {
        Section {
            Picker("Onde o Orbe aparece", selection: bind(\.screenMode)) {
                Text("Na tela onde o cursor está").tag("follow")
                Text("Em uma tela só").tag("one")
            }
            .pickerStyle(.inline)
            if screens.connected.count < 2 {
                Text("Só há uma tela conectada agora. O que você escolher aqui passa a valer quando ligar outro monitor.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } footer: {
            Text(settings.screenMode == "follow"
                 ? "O Orbe muda de tela junto com o cursor. Com o painel aberto ou fixado ele fica onde está, até você fechar."
                 : "O Orbe fica sempre na mesma tela, mesmo que você trabalhe em outra.")
        }

        if settings.screenMode == "follow" {
            Section {
                ForEach(screens.connected) { s in
                    Toggle(isOn: Binding(
                        get: { !settings.excludedScreens.contains(s.id) },
                        set: { on in
                            var list = settings.excludedScreens.filter { $0 != s.id }
                            if !on { list.append(s.id) }
                            settings.excludedScreens = list
                        })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.name + (s.id == screens.currentID ? " (em uso agora)" : ""))
                            Text(detail(s)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .disabled(isLastAllowed(s))
                }
            } header: {
                Text("Telas em que o Orbe pode aparecer")
            } footer: {
                Text("Desligue as telas em que você não quer o Orbe, como a de uma apresentação. Pelo menos uma fica ligada. Um monitor desligado aqui continua desligado quando você o conecta de novo.")
            }
        } else {
            Section("Tela do Orbe") {
                Picker("Tela", selection: Binding(
                    get: {
                        // Preferências antigas guardavam o número da tela.
                        let saved = settings.preferredScreen
                        return NSScreen.screens.first { ScreenManager.displayID($0) == saved }
                            .map(ScreenManager.stableID) ?? saved
                    },
                    set: { settings.preferredScreen = $0 })) {
                    Text("Automática (tela com notch)").tag("auto")
                    Text("Tela principal (a da janela em uso)").tag("main")
                    ForEach(screens.connected) { s in
                        Text(s.name).tag(s.id)
                    }
                    if !["auto", "main", "builtin"].contains(settings.preferredScreen),
                       !screens.connected.contains(where: { $0.id == settings.preferredScreen }),
                       !NSScreen.screens.contains(where: { ScreenManager.displayID($0) == settings.preferredScreen }) {
                        Text("Monitor desconectado").tag(settings.preferredScreen)
                    }
                }
            }
        }

        Section("Agora") {
            LabeledContent("Em uso", value: "\(screens.metrics.screenName) · notch \(Int(screens.metrics.notchWidth)) × \(String(format: "%.1f", screens.metrics.notchHeight)) pt" + (screens.metrics.hasPhysicalNotch ? "" : " (simulado)"))
            LabeledContent("Telas conectadas", value: "\(screens.connected.count)")
        }
        Section("Tela cheia") {
            Picker("Em tela cheia", selection: bind(\.fullscreenBehaviorRaw)) {
                ForEach(FullscreenBehavior.allCases) { Text($0.title).tag($0.rawValue) }
            }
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
    @ObservedObject private var plugins = AppEnvironment.shared.plugins

    var body: some View {
        Section("Páginas") {
            ForEach(Array(layout.pages.enumerated()), id: \.element.id) { index, page in
                DisclosureGroup {
                    TextField("Nome", text: Binding(get: { layout.pages[index].name }, set: { layout.pages[index].name = $0 }))
                    ForEach(page.widgets) { w in
                        HStack {
                            Label(w.title, systemImage: w.symbol)
                            Spacer()
                            Picker("", selection: Binding(get: { w.size }, set: { newSize in
                                if let i = layout.pages[index].widgets.firstIndex(where: { $0.id == w.id }) {
                                    layout.pages[index].widgets[i].size = newSize
                                }
                            })) {
                                ForEach(w.supportedSizes) { Text($0.title).tag($0) }
                            }
                            .labelsHidden().frame(width: 170)
                            Button(role: .destructive) {
                                layout.pages[index].widgets.removeAll { $0.id == w.id }
                            } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                        }
                    }
                    .onMove { from, to in layout.pages[index].widgets.move(fromOffsets: from, toOffset: to) }
                    Menu("Adicionar widget") {
                        ForEach(plugins.widgetChoices) { choice in
                            Button(choice.title) { layout.pages[index].widgets.append(choice.instance) }
                        }
                    }
                } label: {
                    Label("\(page.name) · \(page.widgets.count) widgets", systemImage: page.symbol)
                }
            }
            HStack {
                Button("Nova página") { layout.addPage() }
                Button("Editar no próprio notch") { AppEnvironment.shared.manager.setEditing(true) }
                Spacer()
                Button("Restaurar padrão") { layout.reset() }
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
            Text("Use pelo menos uma tecla modificadora (⌃, ⌥, ⇧ ou ⌘). Esc cancela a gravação.")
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
                .confirmationDialog("Apagar notas, histórico, bandeja, atalhos, plugins e preferências do Mac Orbe?", isPresented: $confirmErase) {
                    Button("Apagar tudo", role: .destructive) { AppEnvironment.shared.eraseAllData() }
                } message: {
                    Text("Seus arquivos originais não são tocados. Esta ação não pode ser desfeita.")
                }
            Text("Sem telemetria, sem conta, sem servidor. O Mac Orbe só usa a rede para a capa do álbum do Spotify, quando a música está ativa. Plugins que você instala só acessam os domínios que você aprovou.")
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
