import SwiftUI
import Combine

/// Valor guardado no UserDefaults que avisa a interface quando muda.
@propertyWrapper
struct Stored<Value> {
    let key: String
    let fallback: Value

    init(wrappedValue: Value, _ key: String) {
        self.key = key
        self.fallback = wrappedValue
    }

    @available(*, unavailable, message: "Use dentro de uma classe ObservableObject")
    var wrappedValue: Value {
        get { fatalError() }
        set { fatalError() }
    }

    static subscript<T: ObservableObject>(
        _enclosingInstance instance: T,
        wrapped wrappedKeyPath: ReferenceWritableKeyPath<T, Value>,
        storage storageKeyPath: ReferenceWritableKeyPath<T, Stored<Value>>
    ) -> Value where T.ObjectWillChangePublisher == ObservableObjectPublisher {
        get {
            let s = instance[keyPath: storageKeyPath]
            return (UserDefaults.standard.object(forKey: s.key) as? Value) ?? s.fallback
        }
        set {
            instance.objectWillChange.send()
            UserDefaults.standard.set(newValue, forKey: instance[keyPath: storageKeyPath].key)
        }
    }
}

enum NotchTheme: String, CaseIterable, Identifiable {
    case black, edge, glass, translucent
    var id: String { rawValue }
    var title: String {
        switch self {
        case .black: return "Preto"
        case .edge: return "Borda de vidro"
        case .glass: return "Liquid Glass"
        case .translucent: return "Translúcido"
        }
    }
}

enum FullscreenBehavior: String, CaseIterable, Identifiable {
    case hide, noHover, normal
    var id: String { rawValue }
    var title: String {
        switch self {
        case .hide: return "Esconder o notch"
        case .noHover: return "Manter, sem abrir ao passar o mouse"
        case .normal: return "Funcionar normalmente"
        }
    }
}

enum GaugeStyle: String, CaseIterable, Identifiable {
    case ring, bar, text
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ring: return "Circular"
        case .bar: return "Barra"
        case .text: return "Texto"
        }
    }
}

final class AppSettings: ObservableObject {
    // Geral
    @Stored("showMenuBarIcon") var showMenuBarIcon = true
    @Stored("showInDock") var showInDock = false
    /// "all": o notch aparece em todas as telas permitidas ao mesmo tempo. "follow": só na tela onde o cursor está.
    @Stored("screenMode") var screenMode = "all"
    /// Telas onde o notch não deve aparecer (identificador estável do monitor).
    @Stored("excludedScreens") var excludedScreens: [String] = []
    /// Os avisos (download, bateria, agente terminou) também aparecem nos monitores que repetem o notch.
    @Stored("mirrorAlerts") var mirrorAlerts = true
    @Stored("fullscreenBehavior") var fullscreenBehaviorRaw = FullscreenBehavior.noHover.rawValue
    @Stored("discreetMode") var discreetMode = false
    @Stored("pauseActivities") var pauseActivities = false
    @Stored("checkForUpdates") var checkForUpdates = false
    /// Baixar e instalar versões novas sem perguntar, quando o Mac estiver parado.
    @Stored("autoUpdate") var autoUpdate = false

    // Aparência
    @Stored("theme") var themeRaw = NotchTheme.black.rawValue
    @Stored("accent") var accentName = "blue"
    @Stored("blurIntensity") var blurIntensity = 0.6
    @Stored("closedExtraWidth") var closedExtraWidth = 0.0
    @Stored("expandedWidth") var expandedWidth = 660.0
    @Stored("cornerRadius") var cornerRadius = 22.0
    @Stored("spacing") var spacing = 8.0
    @Stored("shadow") var shadow = 0.35
    @Stored("contentScale") var contentScale = 1.0

    // Interações
    @Stored("openOnHover") var openOnHover = true
    @Stored("openOnClick") var openOnClick = true
    @Stored("openDelay") var openDelay = 0.07
    @Stored("closeDelay") var closeDelay = 0.35
    @Stored("activationPadding") var activationPadding = 4.0
    @Stored("gestures") var gesturesEnabled = true
    @Stored("pinOnClick") var pinOnClick = false
    @Stored("haptics") var haptics = true
    @Stored("hoverPreview") var hoverPreview = true
    @Stored("previewDwell") var previewDwell = 0.38
    @Stored("pointerGlow") var pointerGlow = true
    @Stored("soundsEnabled") var soundsEnabled = true
    @Stored("soundsVolume") var soundsVolume = 0.22

    // Animações
    @Stored("motionSpeed") var motionSpeed = 1.0
    @Stored("motionBounce") var motionBounce = 0.22
    @Stored("motionIntensity") var motionIntensity = 1.0
    @Stored("reduceMotion") var reduceMotion = false
    @Stored("sideAnimations") var sideAnimations = true
    @Stored("widgetTransitions") var widgetTransitions = true

    // Widgets e integrações
    @Stored("musicEnabled") var musicEnabled = true
    @Stored("musicAutomation") var musicAutomation = true
    @Stored("calendarEnabled") var calendarEnabled = false
    @Stored("calendarExcluded") var calendarExcluded: [String] = []
    @Stored("privacyMode") var privacyMode = false
    @Stored("meetingAlerts") var meetingAlerts = true
    @Stored("clipboardEnabled") var clipboardEnabled = false
    @Stored("clipboardPaused") var clipboardPaused = false
    @Stored("clipboardMax") var clipboardMax = 50
    @Stored("clipboardExpiryDays") var clipboardExpiryDays = 7
    @Stored("clipboardExcluded") var clipboardExcluded: [String] = [
        "com.1password.1password", "com.agilebits.onepassword7", "com.apple.keychainaccess",
        "com.apple.Passwords", "com.bitwarden.desktop", "com.lastpass.LastPass", "org.keepassxc.keepassxc",
    ]
    @Stored("agentsEnabled") var agentsEnabled = true
    @Stored("agentsPort") var agentsPort = 47821
    /// Contas do Claude Code cujo uso aparece no notch. Vazio = nenhum settings.json é tocado.
    @Stored("usageAccounts") var usageAccounts: [String] = []
    /// Outros agentes cujo uso aparece no notch. Vazio = nenhum comando deles é executado.
    @Stored("usageAgents") var usageAgents: [String] = []
    /// Escreve a porcentagem ao lado do anel, no notch fechado.
    @Stored("usagePercent") var usagePercent = true
    @Stored("pauseMusicOnCalls") var pauseMusicOnCalls = false
    @Stored("pauseMusicOnVideo") var pauseMusicOnVideo = false
    @Stored("resumeMusicAfter") var resumeMusicAfter = true
    @Stored("dockMagnification") var dockMagnification = true
    @Stored("appBadgesEnabled") var appBadgesEnabled = false
    @Stored("badgeAlertBundles") var badgeAlertBundles: [String] = [
        "com.hnc.Discord", "net.whatsapp.WhatsApp", "com.tinyspeck.slackmacgap", "com.apple.MobileSMS",
        "com.openai.chat", "com.openai.codex", "com.anthropic.claudefordesktop",
    ]
    @Stored("batteryAlerts") var batteryAlerts = true
    // Avisos do Orbe
    @Stored("downloadAlerts") var downloadAlerts = false
    @Stored("waterReminders") var waterReminders = false
    @Stored("waterInterval") var waterInterval = 60
    @Stored("breakReminders") var breakReminders = false
    @Stored("breakInterval") var breakInterval = 50
    /// "ask" pergunta na primeira vez; "inline" responde no notch pelo Codex; "app" copia e abre o ChatGPT.
    @Stored("chatMode") var chatMode = "ask"
    @Stored("orbeMoods") var orbeMoods = true
    @Stored("orbeLook") var orbeLookRaw = OrbeLook.original.rawValue
    /// Cor escolhida para o Orbe (0xRRGGBB). Zero = a cor do visual.
    @Stored("orbeColor") var orbeColor = 0
    /// Modo escolhido à mão. "auto" deixa o filtro de foco do macOS decidir.
    @Stored("orbeMode") var orbeModeRaw = "auto"
    @Stored("orbeInNotch") var orbeInNotch = true
    /// O Orbe ouve o som do player para dançar no ritmo. Pede a permissão de áudio do sistema.
    @Stored("danceToMusic") var danceToMusic = false
    @Stored("headphoneAlerts") var headphoneAlerts = true
    /// Repositórios do GitHub ("dono/nome") em que o Orbe avisa de pull request novo. Vazio = nenhuma consulta.
    @Stored("watchedRepos") var watchedRepos: [String] = []
    @Stored("timerSound") var timerSound = true
    @Stored("gaugeStyle") var gaugeStyleRaw = GaugeStyle.ring.rawValue
    @Stored("menuBarIndicators") var menuBarIndicators: [String] = []

    // Desempenho
    @Stored("ecoMode") var ecoMode = false
    @Stored("refreshInterval") var refreshInterval = 2.0
    @Stored("lowPowerOnBattery") var lowPowerOnBattery = true

    var theme: NotchTheme {
        get { NotchTheme(rawValue: themeRaw) ?? .black }
        set { themeRaw = newValue.rawValue }
    }

    var fullscreenBehavior: FullscreenBehavior {
        get { FullscreenBehavior(rawValue: fullscreenBehaviorRaw) ?? .noHover }
        set { fullscreenBehaviorRaw = newValue.rawValue }
    }

    var orbeLook: OrbeLook {
        get { OrbeLook(rawValue: orbeLookRaw) ?? .original }
        set { orbeLookRaw = newValue.rawValue }
    }

    var gaugeStyle: GaugeStyle {
        get { GaugeStyle(rawValue: gaugeStyleRaw) ?? .ring }
        set { gaugeStyleRaw = newValue.rawValue }
    }

    var accent: Color { NotchColors.accent(named: accentName) }
    /// Cor de destaque para fundos com texto branco por cima (o destaque branco vira cinza).
    var accentFill: Color { accentName == "white" ? Color(hex: 0x636366) : accent }

    /// Tema efetivo, respeitando "Reduzir transparência" do macOS.
    var effectiveTheme: NotchTheme {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? .black : theme
    }

    var shouldReduceMotion: Bool {
        reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Apaga todas as preferências deste aplicativo.
    func resetAll() {
        if let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
        objectWillChange.send()
    }
}
