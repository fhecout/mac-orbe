import AppKit
import Combine

/// Item do Notch na barra de menus, com os comandos principais e indicadores opcionais.
final class StatusItemController: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?
    private let env: AppEnvironment
    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()

    init(env: AppEnvironment) {
        self.env = env
        super.init()
        apply()
        env.settings.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.async { self?.apply() }
        }.store(in: &cancellables)
        env.timer.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.async { self?.scheduleTitle() }
        }.store(in: &cancellables)
    }

    private func apply() {
        if env.settings.showMenuBarIcon {
            if item == nil {
                let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                i.button?.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "Mac Orbe")
                i.button?.imagePosition = .imageLeading
                let menu = NSMenu()
                menu.delegate = self
                i.menu = menu
                item = i
            }
        } else if let i = item {
            NSStatusBar.system.removeStatusItem(i)
            item = nil
        }
        scheduleTitle()
    }

    // MARK: - Indicadores na barra de menus

    private func scheduleTitle() {
        timer?.invalidate(); timer = nil
        updateTitle()
        let indicators = Set(env.settings.menuBarIndicators)
        guard item != nil, !indicators.isEmpty else { return }
        let fast = indicators.contains("timer") && env.timer.isRunning
        let needsMetrics = indicators.contains("cpu") || indicators.contains("memory")
        guard fast || needsMetrics || indicators.contains("battery") || indicators.contains("music") else { return }
        let t = Timer(timeInterval: fast ? 1 : 10, repeats: true) { [weak self] _ in self?.updateTitle() }
        t.tolerance = fast ? 0.1 : 2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func updateTitle() {
        guard let button = item?.button else { return }
        let indicators = Set(env.settings.menuBarIndicators)
        var parts: [String] = []
        if indicators.contains("timer"), env.timer.isActive { parts.append(env.timer.display()) }
        if indicators.contains("battery"), env.system.battery.hasBattery { parts.append("\(Int(env.system.battery.level * 100))%") }
        if indicators.contains("music"), let np = env.music.now, np.isPlaying { parts.append(String(np.title.prefix(24))) }
        let title = parts.joined(separator: "  ")
        button.title = title.isEmpty ? "" : " " + title
        button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let m = env.manager
        let s = env.settings

        add(menu, m.state.isOpenFamily ? "Recolher notch" : "Abrir notch", #selector(toggle), key: "")
        add(menu, m.isPinned ? "Desafixar painel" : "Fixar painel", #selector(pin))
        add(menu, "Tirar print da tela", #selector(screenshot))
        menu.addItem(.separator())

        let widgets = NSMenuItem(title: "Widgets", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for choice in env.plugins.widgetChoices {
            let i = NSMenuItem(title: choice.title, action: #selector(openWidget(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = choice
            i.image = NSImage(systemSymbolName: choice.symbol, accessibilityDescription: nil)
            sub.addItem(i)
        }
        widgets.submenu = sub
        menu.addItem(widgets)
        for tab in CentralTab.allCases {
            let i = add(menu, tab.title, #selector(openCentral(_:)))
            i.representedObject = tab.rawValue
            i.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: nil)
        }
        add(menu, "Personalizar widgets…", #selector(edit))
        menu.addItem(.separator())

        add(menu, "Modo discreto", #selector(discreet)).state = s.discreetMode ? .on : .off
        add(menu, "Pausar atividades", #selector(pause)).state = s.pauseActivities ? .on : .off
        menu.addItem(.separator())

        add(menu, "Configurações…", #selector(settings), key: ",")
        add(menu, "Conhecer o Orbe", #selector(welcome))
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let v = NSMenuItem(title: "Mac Orbe \(version) (\(build))", action: nil, keyEquivalent: "")
        v.isEnabled = false
        menu.addItem(v)
        if let release = env.updates.available {
            add(menu, "Baixar a versão \(release.version)…", #selector(download))
        }
        menu.addItem(.separator())
        add(menu, "Encerrar Mac Orbe", #selector(quit), key: "q")
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        menu.addItem(i)
        return i
    }

    @objc private func toggle() { env.manager.toggle() }
    @objc private func screenshot() { env.perform(.screenshot) }
    @objc private func pin() { env.manager.togglePin() }
    @objc private func edit() { env.manager.setEditing(true) }
    @objc private func discreet() { env.settings.discreetMode.toggle() }
    @objc private func pause() { env.settings.pauseActivities.toggle() }
    @objc private func settings() { env.showSettings() }
    @objc private func welcome() { env.showWelcome() }
    @objc private func download() {
        if let url = env.updates.available?.url { NSWorkspace.shared.open(url) }
    }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func openCentral(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let tab = CentralTab(rawValue: raw), env.manager.central != tab else { return }
        env.manager.showCentral(tab)
    }
    @objc private func openWidget(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? WidgetChoice else { return }
        env.manager.open(showing: choice.kind, pluginID: choice.pluginID, pin: true)
    }
}
