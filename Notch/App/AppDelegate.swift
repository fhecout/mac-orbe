import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// macorbe://modo/trabalho, naoperturbe, pessoal ou auto. É o que o app Atalhos abre quando um foco muda.
    func application(_ application: NSApplication, open urls: [URL]) {
        let modes = ["naoperturbe": OrbeMode.dnd.rawValue, "trabalho": OrbeMode.work.rawValue,
                     "pessoal": OrbeMode.personal.rawValue, "auto": "auto"]
        for url in urls where url.scheme == "macorbe" && url.host == "modo" {
            guard let mode = modes[url.lastPathComponent] else { continue }
            AppEnvironment.shared.settings.orbeModeRaw = mode
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Evita duas cópias brigando pela mesma região da tela.
        if let id = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !others.isEmpty {
                NSApp.terminate(nil)
                return
            }
        }
        AppEnvironment.shared.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { AppEnvironment.shared.showWelcomeIfNeeded() }
        // Só para testes: `-debugOpen YES` abre o painel fixado ao iniciar.
        if UserDefaults.standard.bool(forKey: "debugOpen") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                AppEnvironment.shared.layout.select(index: UserDefaults.standard.integer(forKey: "debugPage"))
                AppEnvironment.shared.manager.open(pin: true)
            }
        }
        if let path = UserDefaults.standard.string(forKey: "debugSnapshot") {
            let delay = UserDefaults.standard.double(forKey: "debugSnapshotDelay")
            DispatchQueue.main.asyncAfter(deadline: .now() + (delay > 0 ? delay : 2.5)) { AppDelegate.snapshot(to: path) }
        }
    }

    /// Só para testes: `-debugSnapshot /caminho.png` salva uma imagem do próprio painel.
    static func snapshot(to path: String) {
        guard let view = AppEnvironment.shared.manager.panel?.contentView,
              // 4 pixels por ponto: sobra resolução para closes em vídeo.
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * 4, pixelsHigh: Int(view.bounds.height) * 4,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    #if DEBUG
    /// Comandos de teste, só na compilação Debug: /debug/open, /debug/close, /debug/page=1, /debug/snapshot=/caminho.png …
    static func debug(_ command: String) -> String {
        let env = AppEnvironment.shared
        let parts = command.split(separator: "=", maxSplits: 1).map(String.init)
        let arg = parts.count > 1 ? parts[1] : ""
        switch parts.first ?? "" {
        case "open": env.manager.open(pin: true)
        case "close": env.manager.close(force: true)
        case "toggle": env.manager.toggle()
        case "central": if let t = CentralTab(rawValue: arg) { env.manager.showCentral(t) }
        case "mixer":
            // mixer, mixer=vol:<app>:0.5, mixer=mute:<app>, mixer=out:0.4, mixer=in:0.6, mixer=reset
            let v = arg.split(separator: ":").map(String.init)
            let id = v.count > 1 ? env.mixer.apps.first { $0.owner.name == v[1] }?.id : nil
            switch v.first {
            case "vol": if let id, let x = Double(v.last ?? "") { env.mixer.setVolume(x, app: id) }
            case "mute": if let id { env.mixer.toggleMute(app: id) }
            case "out": env.mixer.setVolume(Double(v.last ?? "") ?? 0.5, input: false)
            case "in": env.mixer.setVolume(Double(v.last ?? "") ?? 0.5, input: true)
            case "reset": env.mixer.resetApps()
            default: break
            }
            return env.mixer.report
        case "memoria": PerformancePanel.start = (.memory, env.processes.groups.first { $0.owner.name == arg }?.id)
        case "processos":
            return env.processes.groups.sorted { $0.cpu > $1.cpu }.prefix(8).map { String(format: "%@ %.1f%% %.0fMB", $0.owner.name, $0.cpu * 100, $0.memory / 1e6) }.joined(separator: " | ")
        case "rede":
            if arg == "ping" { env.network.runPing() }
            if arg == "velocidade" { env.network.runSpeed() }
            return "\(env.network.ping) \(env.network.speed) " + env.network.groups.map { String(format: "%@ %.0f/%.0f", $0.owner.name, $0.down, $0.up) }.joined(separator: " | ")
        case "page": env.manager.selectPage(Int(arg) ?? 0)
        case "edit": env.manager.setEditing(arg != "0")
        case "snapshot": snapshot(to: arg)
        case "timer": env.timer.start(minutes: Int(arg) ?? 5)
        case "timerstop": env.timer.stop()
        case "welcome": env.showWelcome()
        case "settings": env.showSettings(section: SettingsSection(rawValue: arg))
        case "theme": env.settings.themeRaw = arg
        case "speed": env.settings.motionSpeed = Double(arg) ?? 1
        case "hotkey": if let a = HotKeyAction(rawValue: arg) { env.perform(a) }
        case "note": env.notes.create(); if let id = env.notes.selectedID { env.notes.update(id, text: arg) }
        case "drop": env.files.receive([NSItemProvider(object: URL(fileURLWithPath: arg) as NSURL)])
        case "music": env.music.connect()
        case "download": env.downloads.announce(URL(fileURLWithPath: arg))
        case "watch": env.downloads.start(force: true); return "watching=\(env.downloads.watching)"
        case "water": env.wellbeing.remindWater()
        case "break": env.wellbeing.remindBreak()
        case "ask": env.chat.ask(arg)
        case "chat": return "\(env.chat.phase) codex=\(env.chat.codexPath ?? "-")".replacingOccurrences(of: "\"", with: "'").replacingOccurrences(of: "\n", with: " ")
        case "fone": env.headphones.announce(arg)
        case "pr": env.pulls.announce(repo: "fhecout/mac-orbe", number: 2, title: arg, author: "contribuidor", link: URL(string: "https://github.com/fhecout/mac-orbe/pulls"))
        case "prs": env.pulls.checkAll(); return env.pulls.status.description.replacingOccurrences(of: "\"", with: "'")
        case "shrink": if let i = env.files.items.first(where: { $0.path == arg }) { env.files.shrink(i) }
        case "zip": if let i = env.files.items.first(where: { $0.path == arg }) { env.files.zip(i) }
        case "mood": OrbeState.shared.forced = ["sleepy": OrbeMood.sleepy, "hot": .hot, "dancing": .dancing][arg]
        case "dance":
            let v = arg.split(separator: ",").compactMap { Double($0) }
            env.rhythm.simulate(energy: v.first ?? 0, bpm: v.count > 1 ? v[1] : 0)
        case "rhythm": return "listening=\(env.rhythm.listening) silent=\(env.rhythm.silent) e=\(env.rhythm.energy) bpm=\(env.rhythm.bpm) beats=\(env.rhythm.beat)"
        case "uso":
            let isOn = env.usage.visible.contains { $0.id == arg }
            if let account = env.usage.accounts.first(where: { $0.id == arg }) { env.usage.setEnabled(account, !isOn) }
            if let agent = UsageAgent(rawValue: arg) { env.usage.setEnabled(agent, !isOn) }
            return env.usage.visible.map { source in
                let windows = env.usage.kinds(of: source).map { "\($0.title) \(env.usage.window(source, $0)?.text ?? "-")" }.joined(separator: "/")
                return source.id + "=" + windows + (env.usage.errors[source.id].map { " (\($0))" } ?? "")
            }.joined(separator: " | ")
        case "atualizar":
            // atualizar=ver consulta; atualizar=ja instala; sem nada, só mostra a situação.
            if arg == "ver" { env.updates.check() }
            if arg == "ja" { env.updates.update() }
            return "\(UpdateService.currentVersion) \(env.updates.status) \(env.updates.install)".replacingOccurrences(of: "\"", with: "'")
        case "visual": env.settings.orbeLookRaw = arg
        case "foco": OrbeState.shared.focus = OrbeMode(rawValue: arg) ?? .none
        case "cheer": OrbeState.shared.cheer()
        case "mouse":
            // Simula o cursor: dx,dy em pontos a partir do centro do topo do notch (dy para baixo).
            let v = arg.split(separator: ",").compactMap { Double($0) }
            if v.count == 2 { env.manager.debugMouse(dx: v[0], dy: v[1]) }
        case "pull": env.manager.dragPull(CGFloat(Double(arg) ?? 0))
        case "endpull": env.manager.endPull()
        case "sound":
            switch arg { case "close": SoundService.play(.close); case "done": SoundService.play(.done); default: SoundService.play(.open) }
        case "screens":
            // Confere a escolha de tela com três monitores de exemplo: externo, notebook, externo.
            let a = ScreenInfo(id: "A", name: "Notebook", frame: CGRect(x: 0, y: 0, width: 1710, height: 1107), hasNotch: true)
            let b = ScreenInfo(id: "B", name: "Direita", frame: CGRect(x: 1710, y: 0, width: 2560, height: 1440), hasNotch: false)
            let c = ScreenInfo(id: "C", name: "Esquerda", frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080), hasNotch: false)
            let inA = CGPoint(x: 800, y: 500), inB = CGPoint(x: 2500, y: 700), inC = CGPoint(x: -500, y: 300)
            let all = [a, b, c]
            func p(_ ex: [String], _ cur: CGPoint, _ now: String?, _ list: [ScreenInfo], _ mode: String = "all") -> String {
                let active = ScreenManager.pick(screens: list, excluded: ex, cursor: cur, current: now)?.id ?? "-"
                let mirrors = ScreenManager.mirrors(screens: list, mode: mode, excluded: ex, active: active).map(\.id).joined()
                return active + "+" + (mirrors.isEmpty ? "0" : mirrors)
            }
            let cases = [
                "todas/cursorA=" + p([], inA, nil, all),
                "todas/cursorB=" + p([], inB, "A", all),
                "todas/cursorC=" + p([], inC, "B", all),
                "C-desligada/cursorC=" + p(["C"], inC, "B", all),
                "C-desligada/cursorA=" + p(["C"], inA, "B", all),
                "so-B/cursorA=" + p(["A", "C"], inA, "A", all),
                "tudo-desligado=" + p(["A", "B", "C"], inB, nil, all),
                "segue/cursorB=" + p([], inB, "A", all, "follow"),
                "segue/B-desligada=" + p(["B"], inB, "A", all, "follow"),
                "B-desconectada=" + p([], inA, "B", [a, c]),
                "um-monitor=" + p(["A"], inA, nil, [a]),
            ]
            let real = env.screens.connected.map { "\($0.name)[\($0.id.prefix(8))] notch=\($0.hasNotch)" }.joined(separator: ", ")
            return cases.joined(separator: " ") + " | reais: " + real + " | ativa: " + env.screens.metrics.screenName
                + " repetidas=\(env.screens.mirrors.count)"
        case "fakemirror": env.manager.debugMirror(arg != "0")
        case "identify": ScreenIdentifier.shared.flash(accent: env.settings.accent)
        case "settingsheight":
            // Estica a janela de configurações para a página inteira caber em uma foto.
            if let w = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.miniaturizable) }) {
                var f = w.frame
                f.size.height = CGFloat(Double(arg) ?? 660)
                w.setFrame(f, display: true)
            }
        case "export":
            try? SettingsBackup.data(settings: env.settings, layout: env.layout).write(to: URL(fileURLWithPath: arg))
        case "import":
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: arg)) else { return "sem arquivo" }
            do { return "\(try SettingsBackup.apply(data, settings: env.settings, layout: env.layout)) aplicadas" }
            catch { return (error as? LocalizedError)?.errorDescription ?? "erro" }
        case "fullscreen":
            NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.miniaturizable) }?.toggleFullScreen(nil)
        case "search": return SettingsSection.allCases.filter { $0.matches(arg) }.map(\.rawValue).joined(separator: ",")
        case "layout":
            // Mexe nas páginas como o editor faz: add=<tipo>, dup, right, left, del, cols=<n>, reset.
            let parts = arg.split(separator: ":").map(String.init)
            switch parts.first {
            case "add": if let k = WidgetKind(rawValue: parts.last ?? "") { env.layout.add(k) }
            case "dup": env.layout.duplicateCurrentPage()
            case "right": env.layout.movePage(by: 1)
            case "left": env.layout.movePage(by: -1)
            case "del": env.layout.removeCurrentPage()
            case "cols": env.layout.setColumns(Int(parts.last ?? "") ?? 12)
            case "reset": env.layout.reset()
            case "select": LayoutEditorPage.initialSelection = env.layout.currentPage.widgets.first?.id
            default: break
            }
            return env.layout.pages.enumerated().map { "\($0.offset == env.layout.safeIndex ? "*" : "")\($0.element.name)[\($0.element.columnCount)]:" + $0.element.widgets.map(\.kind.rawValue).joined(separator: "+") }.joined(separator: " | ")
        case "settingswin":
            // Número da janela de configurações, para fotografar só ela.
            return NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.miniaturizable) }.map { "\($0.windowNumber)" } ?? "0"
        case "fakescreens":
            // Mostra três monitores de exemplo na página Telas (ou volta aos reais com 0).
            ScreensSection.sample = arg == "0" ? nil : [
                ScreenInfo(id: "sample-A", name: "Tela Retina Integrada", frame: CGRect(x: 0, y: 0, width: 1710, height: 1107), hasNotch: true),
                ScreenInfo(id: "sample-B", name: "LG UltraFine", frame: CGRect(x: 1710, y: 0, width: 2560, height: 1440), hasNotch: false),
                ScreenInfo(id: "sample-C", name: "DELL U2422H", frame: CGRect(x: -1080, y: -400, width: 1080, height: 1920), hasNotch: false),
            ]
            env.settings.objectWillChange.send()
        case "fps": FrameMeter.shared.start(in: env.manager.panel?.contentView)
        case "fpsread": return FrameMeter.shared.report()
        case "palco": return env.screenshots.stage()
        case "gesto": return env.screenshots.act(arg)
        case "printreal": Task { @MainActor in NSLog("print: %@", await env.screenshots.measure()) }
        case "uitest": return Self.exerciseControls(toggles: arg == "all")
        case "stats": return "\(env.manager.state.rawValue) mouse=\(env.manager.mouseEventCount) full=\(env.manager.isFullscreen) ignore=\(env.manager.panel?.ignoresMouseEvents ?? true)"
        default: break
        }
        return env.manager.state.rawValue
    }
    #endif

    func applicationWillTerminate(_ notification: Notification) {
        AppEnvironment.shared.mixer.shutdown()
        AppEnvironment.shared.network.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

#if DEBUG
extension AppDelegate {
    /// Aciona cada controle real da página aberta em Configurações, confere qual preferência mudou e devolve ao valor anterior.
    static func exerciseControls(toggles: Bool) -> String {
        guard let win = NSApp.windows.first(where: { $0.frameAutosaveName == "MacOrbeSettings" }), let root = win.contentView else { return "sem janela" }
        var controls: [NSControl] = []
        func walk(_ v: NSView) { if let c = v as? NSControl, c is NSSlider || c is NSSwitch || c is NSPopUpButton || c is NSSegmentedControl || (c as? NSButton)?.allowsMixedState == false && c is NSButton && toggles && (c as! NSButton).title.isEmpty == false && c.className.contains("Check") { controls.append(c) }; v.subviews.forEach(walk) }
        walk(root)
        let domain = Bundle.main.bundleIdentifier ?? ""
        func snap() -> [String: String] { (UserDefaults.standard.persistentDomain(forName: domain) ?? [:]).mapValues { "\($0)" } }
        func diff(_ a: [String: String], _ b: [String: String]) -> String { Set(a.keys).union(b.keys).filter { a[$0] != b[$0] && !$0.hasPrefix("NS") }.sorted().map { "\($0): \(a[$0] ?? "padrão") > \(b[$0] ?? "padrão")" }.joined(separator: ", ") }
        var out: [String] = []
        for c in controls where c.isEnabled {
            let before = snap(); var what = ""
            if let s = c as? NSSlider { let old = s.doubleValue; s.doubleValue = old < (s.minValue + s.maxValue) / 2 ? s.maxValue : s.minValue; s.sendAction(s.action, to: s.target); what = "deslizante \(old) > \(s.doubleValue)"
                let d = diff(before, snap()); s.doubleValue = old; s.sendAction(s.action, to: s.target); out.append("\(what) | \(d.isEmpty ? "NADA MUDOU" : d) | volta: \(diff(before, snap()).isEmpty ? "ok" : "FICOU DIFERENTE")")
            } else if let s = c as? NSSwitch { guard toggles else { continue }; s.performClick(nil); let d = diff(before, snap()); s.performClick(nil); out.append("chave | \(d.isEmpty ? "NADA MUDOU" : d) | volta: \(diff(before, snap()).isEmpty ? "ok" : "FICOU DIFERENTE")")
            } else if let p = c as? NSPopUpButton { let old = p.indexOfSelectedItem, n = p.numberOfItems; guard n > 1 else { continue }; let alvo = (old + 1) % n; p.selectItem(at: alvo); if let i = p.selectedItem { _ = p.menu?.performActionForItem(at: p.indexOfSelectedItem); _ = i }; let d = diff(before, snap()); p.selectItem(at: old); _ = p.menu?.performActionForItem(at: old); out.append("menu \(p.itemTitles) | \(d.isEmpty ? "NADA MUDOU" : d) | volta: \(diff(before, snap()).isEmpty ? "ok" : "FICOU DIFERENTE")")
            } else if let g = c as? NSSegmentedControl { let old = g.selectedSegment, n = g.segmentCount; guard n > 1 else { continue }; g.selectedSegment = (old + 1) % n; g.sendAction(g.action, to: g.target); let d = diff(before, snap()); g.selectedSegment = old; g.sendAction(g.action, to: g.target); out.append("segmentos \(n) | \(d.isEmpty ? "NADA MUDOU" : d) | volta: \(diff(before, snap()).isEmpty ? "ok" : "FICOU DIFERENTE")") }
        }
        return out.isEmpty ? "nenhum controle" : out.joined(separator: "\n")
    }
}

/// Mede a regularidade dos quadros na thread principal durante uma animação.
final class FrameMeter: NSObject {
    static let shared = FrameMeter()
    private var link: CADisplayLink?
    private var times: [CFTimeInterval] = []

    func start(in view: NSView?) {
        link?.invalidate(); times = []
        link = view?.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func tick() { times.append(CACurrentMediaTime()) }

    func report() -> String {
        link?.invalidate(); link = nil
        let gaps = zip(times.dropFirst(), times).map { Int((($0 - $1) * 1000).rounded()) }
        return gaps.map(String.init).joined(separator: " ")
    }
}
#endif
