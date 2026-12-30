import AppKit
import SwiftUI
import ServiceManagement
import Combine

/// Reúne os serviços do aplicativo. Tudo roda localmente, sem conta e sem servidor externo.
final class AppEnvironment {
    static let shared = AppEnvironment()

    let settings = AppSettings()
    let layout = LayoutStore()
    let activities = ActivityManager()
    let screens: ScreenManager
    let manager: NotchManager
    let music: MusicService
    let calendar: CalendarService
    let files = FileService()
    let clipboard: ClipboardService
    let shortcuts = ShortcutsService()
    let system: SystemService
    let timer: TimerService
    let notes = NotesService()
    let agents: AgentService
    let usage: UsageService
    let badges: DockBadgeService
    let audio: AudioActivityService
    let whatsapp = WhatsAppFavorites()
    let mirror = MirrorService()
    let updates: UpdateService
    let downloads: DownloadService
    let wellbeing: WellbeingService
    let chat: ChatService
    let headphones: HeadphoneService
    let pulls: PullRequestService
    let rhythm: RhythmService
    let mixer = AudioMixerService()
    let processes: ProcessUsageService
    let network = NetworkUsageService()
    let screenshots: ScreenshotService
    let hotkeys = HotKeyManager()
    private var statusItem: StatusItemController?
    private var panelOpening: AnyCancellable?
    private var settingsWindow: NSWindow?

    private init() {
        screens = ScreenManager(settings: settings)
        updates = UpdateService(settings: settings, activities: activities)
        manager = NotchManager(settings: settings, layout: layout, activities: activities, screens: screens)
        music = MusicService(settings: settings, activities: activities)
        calendar = CalendarService(settings: settings, activities: activities)
        clipboard = ClipboardService(settings: settings)
        system = SystemService(settings: settings, activities: activities)
        timer = TimerService(settings: settings, activities: activities)
        agents = AgentService(settings: settings, activities: activities)
        usage = UsageService(settings: settings)
        badges = DockBadgeService(settings: settings, activities: activities)
        audio = AudioActivityService(settings: settings, activities: activities, music: music)
        screenshots = ScreenshotService(activities: activities)
        downloads = DownloadService(settings: settings, activities: activities)
        wellbeing = WellbeingService(settings: settings, activities: activities)
        chat = ChatService(settings: settings, activities: activities)
        headphones = HeadphoneService(settings: settings, activities: activities)
        pulls = PullRequestService(settings: settings, activities: activities)
        rhythm = RhythmService(settings: settings)
        processes = ProcessUsageService(settings: settings)
    }

    func start() {
        WidgetMetrics.env = self
        manager.start()
        files.attach(manager)
        music.start()
        calendar.start()
        system.start()
        clipboard.start()
        agents.start()
        usage.onVisible = { [weak self] in self?.manager.refreshBaseState() }
        usage.start()
        OrbeState.shared.start()
        manager.refreshBaseState()
        panelOpening = manager.$state.removeDuplicates().filter { $0 == .expanding }
            .sink { [weak self] _ in
                self?.usage.refreshAgents(olderThan: 2 * 60)
                self?.usage.refreshClaude(olderThan: 60)
            }
        badges.start()
        audio.start()
        mixer.start()
        updates.isBusy = { [weak self] in
            guard let self else { return true }
            // ~0 é "qualquer tipo de entrada": o Mac precisa estar parado há um minuto.
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            return idle < 60 || ![.collapsed, .compact].contains(self.manager.state) || self.timer.isActive
                || self.screenshots.isActive || self.mirror.isActive || self.audio.discordMicInUse || self.chat.phase == .thinking
                || self.settingsWindow?.isVisible == true
        }
        updates.start()
        downloads.start()
        wellbeing.start()
        chat.onLayout = { [weak self] in self?.manager.objectWillChange.send() }
        chat.locate()
        headphones.start()
        pulls.start()
        statusItem = StatusItemController(env: self)
        hotkeys.onAction = { [weak self] action in self?.perform(action) }
        hotkeys.start()
        screenshots.onActiveChange = { [weak self] in self?.manager.suspended = $0 }
        applyDockPolicy()
    }

    func perform(_ action: HotKeyAction) {
        switch action {
        case .toggle: manager.toggle()
        case .music: manager.open(showing: .music, pin: true)
        case .calendar: manager.open(showing: .calendar, pin: true)
        case .tray: manager.open(showing: .fileTray, pin: true)
        case .pin: manager.togglePin()
        case .screenshot: screenshots.start()
        case .timer:
            if !timer.isActive { timer.startDefault() }
            manager.open(showing: .timer, pin: true)
        case .note:
            notes.create()
            manager.open(showing: .notes, pin: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                self.manager.panel?.makeKey()
                self.notes.focusPulse += 1
            }
        }
    }

    func applyDockPolicy() {
        let wanted: NSApplication.ActivationPolicy = settings.showInDock ? .regular : .accessory
        if NSApp.activationPolicy() != wanted { NSApp.setActivationPolicy(wanted) }
    }

    // MARK: - Iniciar com o Mac

    var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    @discardableResult
    func setLaunchAtLogin(_ on: Bool) -> Bool {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return true
        } catch {
            return false
        }
    }

    // MARK: - Janela de configurações

    private var welcomeWindow: NSWindow?

    func showSettings(section: SettingsSection? = nil) {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 880, height: 660),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "Configurações do Mac Orbe"
            // O nome da página já aparece no cabeçalho; o título fica só para o Mission Control e o VoiceOver.
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            // Pode ser redimensionada e ir para tela cheia pelo botão verde; o tamanho fica guardado.
            window.collectionBehavior.insert(.fullScreenPrimary)
            window.minSize = NSSize(width: 860, height: 620)
            window.center()
            window.setFrameAutosaveName("MacOrbeSettings")
            window.contentView = NSHostingView(rootView: SettingsView())
            settingsWindow = window
        }
        if let section { SettingsNavigation.shared.section = section }
        manager.close(force: true)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Boas-vindas

    private static let welcomeKey = "welcomeSeen"

    func showWelcomeIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Self.welcomeKey) else { return }
        showWelcome()
    }

    func showWelcome() {
        UserDefaults.standard.set(true, forKey: Self.welcomeKey)
        welcomeWindow?.close()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 440),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.title = "Mac Orbe"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: WelcomeView { [weak window] in window?.close() }.ignoresSafeArea())
        window.center()
        welcomeWindow = window
        manager.close(force: true)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Apaga os dados guardados pelo aplicativo (não toca em nenhum arquivo do usuário).
    func eraseAllData() {
        files.clear()
        clipboard.clear(includingPinned: true)
        notes.deleteAll()
        mixer.resetApps()
        for name in ["layout", "layout2", "layout3", "layout4", "tray", "clipboard", "notes", "shortcuts", "shortcuts2", "whatsapp"] { JSONStore.remove(name) }
        settings.resetAll()
        usage.sync()
        usage.eraseReadings()
        updates.start()
        layout.reset()
    }
}
