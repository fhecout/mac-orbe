import AppKit
import SwiftUI
import Combine

/// Controla a janela, o estado e as interações do notch.
final class NotchManager: ObservableObject {
    @Published private(set) var state: NotchState = .collapsed
    @Published private(set) var isPinned = false
    @Published private(set) var metrics: NotchMetrics
    @Published private(set) var temporary: TemporaryActivity?
    @Published var toast: TemporaryActivity?
    @Published private(set) var isFullscreen = false
    @Published private(set) var isLocked = false
    /// Cresce a cada soltura de arquivo, para a bandeja reagir.
    @Published var dropPulse = 0
    /// Quanto o painel foi puxado para baixo (gesto de fixar), já com resistência de elástico.
    @Published var pull: CGFloat = 0
    /// Verdadeiro enquanto o notch mostra a prévia em vez de só reagir ao cursor.
    @Published private(set) var peeking = false
    /// Tela de acesso rápido (som, desempenho ou rede) aberta no lugar da página de widgets.
    @Published private(set) var central: CentralTab?
    /// Direção da última troca, para a tela nova entrar pelo lado certo.
    private(set) var centralForward = true
    /// O conteúdo do painel já está montado (invisível). Montar custa vários quadros, então isso
    /// acontece antes de a forma começar a crescer, nunca durante a animação.
    @Published private(set) var contentMounted = false
    /// Só ao iniciar: monta todas as páginas uma vez, para ícones e fontes já estarem na memória.
    @Published private(set) var prewarming = false
    private var mountWork: DispatchWorkItem?
    let glow = PointerGlow()
    static let pullThreshold: CGFloat = 30

    let settings: AppSettings
    let layout: LayoutStore
    let activities: ActivityManager
    let screens: ScreenManager

    private(set) var panel: NotchPanel?
    /// Janelas que repetem o notch nos outros monitores, pela identificação da tela.
    private var mirrorPanels: [String: NotchPanel] = [:]
    private var mirrorScreens: [MirrorScreen] = []
    private let tracker = MouseTracker()
    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var phaseWork: DispatchWorkItem?
    private var temporaryWork: DispatchWorkItem?
    private var toastWork: DispatchWorkItem?
    private var menuHold = 0
    private var dragBaseline = 0
    private var scrollAccum = CGPoint.zero
    private var scrollHandled = false
    private var cancellables = Set<AnyCancellable>()
    private var observers: [NSObjectProtocol] = []
    /// Chamado quando arquivos ou textos são soltos sobre o notch.
    var onDrop: (([NSItemProvider]) -> Void)?

    /// Tamanho fixo da janela transparente; o notch é desenhado dentro dela.
    static let canvas = CGSize(width: 1400, height: 600)

    init(settings: AppSettings, layout: LayoutStore, activities: ActivityManager, screens: ScreenManager) {
        self.settings = settings
        self.layout = layout
        self.activities = activities
        self.screens = screens
        self.metrics = screens.metrics
    }

    // MARK: - Ciclo de vida

    func start() {
        buildPanel()
        tracker.onMouse = { [weak self] loc, type in self?.handleMouse(loc, type) }
        tracker.onScroll = { [weak self] e in self?.handleScroll(e) ?? false }
        tracker.onEscape = { [weak self] in
            guard let self, !self.suspended, self.state.isOpenFamily else { return false }
            self.close(force: true)
            return true
        }
        tracker.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.prewarm() }

        screens.$metrics.receive(on: DispatchQueue.main).sink { [weak self] m in
            guard let self else { return }
            let moved = m.screenFrame != self.metrics.screenFrame
            self.metrics = m
            self.positionPanel()
            if moved { self.checkFullscreen() }
        }.store(in: &cancellables)

        screens.$mirrors.receive(on: DispatchQueue.main).sink { [weak self] list in
            self?.syncMirrors(list)
        }.store(in: &cancellables)

        activities.$live.receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.async { self?.refreshBaseState() }
        }.store(in: &cancellables)

        activities.onTemporary = { [weak self] a in self?.present(a) }

        settings.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.screens.refresh()
                self?.refreshBaseState()
                self?.applyFullscreenVisibility()
            }
        }.store(in: &cancellables)

        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            self?.menuHold += 1
        })
        observers.append(nc.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.menuHold = max(0, self.menuHold - 1)
            self.handleMouse(NSEvent.mouseLocation, .mouseMoved)
        })

        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.checkFullscreen()
        })
        observers.append(ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.checkFullscreen() }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screens.refresh()
            self?.positionPanel()
            self?.refreshBaseState()
        })
        observers.append(ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.close(force: true)
        })

        let dnc = DistributedNotificationCenter.default()
        observers.append(dnc.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.isLocked = true
            self?.close(force: true)
        })
        observers.append(dnc.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.isLocked = false
        })
        checkFullscreen()
    }

    private func buildPanel() {
        let panel = NotchPanel(contentRect: panelFrame)
        let host = NotchHostingView(rootView: NotchRootView(manager: self))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: NotchManager.canvas)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        panel.orderFrontRegardless()
        self.panel = panel
    }

    private var panelFrame: NSRect {
        let c = NotchManager.canvas
        return NSRect(x: (metrics.centerX - c.width / 2).rounded(),
                      y: metrics.screenFrame.maxY - c.height,
                      width: c.width, height: c.height)
    }

    /// Cria, move e fecha as janelas dos outros monitores conforme a lista atual.
    private func syncMirrors(_ list: [MirrorScreen]) {
        mirrorScreens = list
        for (id, panel) in mirrorPanels where !list.contains(where: { $0.id == id }) {
            panel.orderOut(nil)
            mirrorPanels[id] = nil
        }
        let c = MirrorNotchView.canvas
        for screen in list {
            let m = screen.metrics
            let frame = NSRect(x: (m.centerX - c.width / 2).rounded(), y: m.screenFrame.maxY - c.height,
                               width: c.width, height: c.height)
            let panel = mirrorPanels[screen.id] ?? NotchPanel(contentRect: frame)
            // As medidas mudam com a resolução, então o conteúdo é refeito junto.
            let host = NotchHostingView(rootView: MirrorNotchView(manager: self, metrics: m))
            host.sizingOptions = []
            host.frame = NSRect(origin: .zero, size: c)
            host.autoresizingMask = [.width, .height]
            panel.contentView = host
            panel.ignoresMouseEvents = true
            panel.setFrame(frame, display: true)
            panel.orderFrontRegardless()
            mirrorPanels[screen.id] = panel
        }
        checkFullscreen()
        applyFullscreenVisibility()
    }

    private func positionPanel() {
        panel?.setFrame(panelFrame, display: true)
        panel?.orderFrontRegardless()
    }

    // MARK: - Geometria

    var motion: MotionSettings { MotionSettings(settings) }
    var scale: CGFloat { CGFloat(max(0.85, min(1.25, settings.contentScale))) }
    var rowHeight: CGFloat { NotchSpacing.rowHeight * scale }
    var gridSpacing: CGFloat { CGFloat(settings.spacing) }
    /// Largura do painel aberto. A preferência vale para 12 colunas; páginas com mais colunas esticam para os lados.
    var expandedWidth: CGFloat {
        guard central != nil else { return width(for: layout.currentPage) }
        let screen = metrics.screenFrame.width > 400 ? metrics.screenFrame.width - 32 : .greatestFiniteMagnitude
        return min(screen, max(metrics.notchWidth + 320, CentralTab.width))
    }

    func width(for page: WidgetPage) -> CGFloat {
        let base = max(metrics.notchWidth + 320, CGFloat(settings.expandedWidth))
        let inset = NotchSpacing.panelInset * 2
        let unit = (base - inset - gridSpacing * 11) / 12
        let cols = CGFloat(page.columnCount)
        let wanted = cols * unit + (cols - 1) * gridSpacing + inset
        let screen = metrics.screenFrame.width > 400 ? metrics.screenFrame.width - 32 : .greatestFiniteMagnitude
        return min(NotchManager.canvas.width - 40, screen, max(metrics.notchWidth + 320, wanted))
    }

    var closedSize: CGSize {
        CGSize(width: metrics.notchWidth + CGFloat(settings.closedExtraWidth), height: metrics.notchHeight)
    }

    /// Estado de repouso: compacto quando existe atividade, fechado caso contrário.
    var baseState: NotchState {
        (sideWidth > 0 && !settings.discreetMode) ? .compact : .collapsed
    }

    var sideWidth: CGFloat {
        (WidgetMetrics.env?.usage.sideWidth ?? 0) + orbeSlot + (activities.primary != nil ? NotchSpacing.compactSide : 0)
    }

    /// Largura a mais em cada lado para o Orbe do notch fechado. Com um número ímpar de anéis, ele usa a vaga que sobra.
    var orbeSlot: CGFloat {
        guard settings.orbeInNotch else { return 0 }
        return (WidgetMetrics.env?.usage.visible.count ?? 0) % 2 == 1 ? 0 : NotchSpacing.usageRing
    }

    var expandedSize: CGSize {
        if central != nil {
            return CGSize(width: expandedWidth, height: metrics.notchHeight + 6 + CentralTab.height + NotchSpacing.panelInset + pull)
        }
        let rows = layout.rows(for: layout.currentPage)
        let heights = rows.isEmpty ? [rowHeight] : rows.map { WidgetMetrics.height(row: $0) * scale }
        var h = metrics.notchHeight + 6 + heights.reduce(0, +) + CGFloat(heights.count - 1) * gridSpacing + NotchSpacing.panelInset
        if state == .editing { h += 50 }
        // A resposta do ChatGPT precisa de espaço para um texto de verdade.
        if WidgetMetrics.env?.chat.expanded == true { h = max(h, metrics.notchHeight + 6 + 190 + NotchSpacing.panelInset) }
        h += pull
        return CGSize(width: expandedWidth, height: min(h, maxPanelHeight))
    }

    private var maxPanelHeight: CGFloat { NotchManager.canvas.height - 40 }

    /// Header and widgets of the current page, without the gallery.
    private var pageHeight: CGFloat {
        let rows = layout.rows(for: layout.currentPage)
        let heights = rows.isEmpty ? [rowHeight] : rows.map { WidgetMetrics.height(row: $0) * scale }
        return metrics.notchHeight + 6 + heights.reduce(0, +) + CGFloat(heights.count - 1) * gridSpacing + NotchSpacing.panelInset
    }

    /// "Add widget" buttons of the edit mode, already split into lines that fit the panel.
    var galleryLines: [[WidgetChoice]] {
        let choices = AppEnvironment.shared.plugins.widgetChoices
        return WidgetGalleryLayout.lines(widths: choices.map { PillButton.width(title: $0.title) },
                                         available: expandedWidth - NotchSpacing.panelInset * 2)
            .map { line in line.map { choices[$0] } }
    }

    var galleryHeight: CGFloat {
        WidgetGalleryLayout.height(lineCount: galleryLines.count, room: maxPanelHeight - pageHeight)
    }

    func bodySize(for s: NotchState) -> CGSize {
        let closed = closedSize
        let k = CGFloat(settings.motionIntensity)
        switch s {
        case .collapsed:
            return closed
        case .compact:
            return CGSize(width: closed.width + sideWidth * 2, height: closed.height)
        case .hovering:
            if peeking { return CGSize(width: max(closed.width + 170, 370), height: closed.height + 48) }
            let base = bodySize(for: baseState)
            return CGSize(width: base.width + 14 * k, height: base.height + 5 * k)
        case .expanding, .expanded, .pinned, .editing, .collapsing:
            return expandedSize
        case .dragging:
            return CGSize(width: max(closed.width + 220, 420), height: closed.height + 124)
        case .temporaryActivity:
            return CGSize(width: max(closed.width + 190, 380), height: closed.height + 62)
        }
    }

    func radii(for s: NotchState) -> (top: CGFloat, bottom: CGFloat) {
        let r = CGFloat(settings.cornerRadius)
        switch s {
        case .collapsed: return (6, 10)
        case .compact: return (6, 11)
        case .hovering: return peeking ? (10, 22) : (7, 13)
        case .temporaryActivity: return (10, min(r, 20))
        case .dragging: return (12, r + 2)
        default:
            // Painel aberto: cantos bem mais redondos, proporcionais ao tamanho, para não parecer uma caixa.
            return (16, min(40, r + 12))
        }
    }

    var geometry: NotchGeometry {
        let open = expandedSize
        return NotchGeometry(collapsedWidth: closedSize.width, collapsedHeight: closedSize.height,
                             expandedWidth: open.width, expandedHeight: open.height,
                             topCornerRadius: radii(for: state).top, bottomCornerRadius: radii(for: state).bottom,
                             expansionProgress: state.isOpenFamily ? 1 : 0)
    }

    /// Retângulo do corpo do notch em coordenadas globais da tela.
    func bodyRect(for s: NotchState) -> CGRect {
        let size = bodySize(for: s)
        return CGRect(x: metrics.centerX - size.width / 2, y: metrics.screenFrame.maxY - size.height,
                      width: size.width, height: size.height + 4)
    }

    // MARK: - Trocas de estado

    private func setState(_ new: NotchState, animation: Animation? = nil) {
        guard new != state else { return }
        let anim = animation ?? NotchAnimations.animation(from: state, to: new, motion: motion)
        withAnimation(anim) { state = new }
        updateMouseIgnore(NSEvent.mouseLocation)
    }

    func refreshBaseState() {
        if state == .collapsed || state == .compact { setState(baseState) }
    }

    // MARK: - Montagem antecipada

    private func prewarm() {
        guard state.isClosedFamily else { return }
        SoundService.prepare()
        // Ensaio com a janela transparente: a primeira abertura de verdade já encontra
        // as superfícies, os ícones e as fontes prontos em vez de congelar para criá-los.
        prewarming = true
        panel?.alphaValue = 0
        mountContent()
        var still = Transaction(); still.disablesAnimations = true
        withTransaction(still) { state = .expanded }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self else { return }
            withTransaction(still) { self.state = self.baseState }
            self.prewarming = false
            self.scheduleUnmount()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.applyFullscreenVisibility() }
        }
    }

    private func mountContent() {
        mountWork?.cancel(); mountWork = nil
        if !contentMounted { contentMounted = true }
    }

    /// Fechado há alguns segundos, o painel sai da memória e volta a não gastar nada.
    private func scheduleUnmount() {
        mountWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.state.isOpenFamily || self.state == .hovering { return self.scheduleUnmount() }
            self.contentMounted = false
        }
        mountWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
    }

    func open(pin: Bool = false) {
        guard !isLocked, !prewarming else { return }
        cancelTimers()
        if pin { isPinned = true }
        if !contentMounted {
            // Aberto sem passar pela prévia (atalho, clique): monta primeiro e cresce no quadro seguinte.
            mountContent()
            let work = DispatchWorkItem { [weak self] in self?.open(pin: pin) }
            openWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: work)
            return
        }
        mountContent()
        if state.showsExpandedContent {
            if pin { setState(.pinned) }
            return
        }
        temporary = nil
        if settings.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        SoundService.play(.open)
        setState(.expanding)
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.state == .expanding else { return }
            self.setState(self.isPinned ? .pinned : .expanded, animation: SpringPresets.open(self.motion))
        }
        phaseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + motion.scaled(MotionTokens.revealLead), execute: work)
    }

    /// Abre o painel já na página que contém o widget pedido.
    func open(showing kind: WidgetKind, pluginID: String? = nil, pin: Bool = false) {
        withAnimation(SpringPresets.widget(motion)) { _ = layout.select(kind: kind, pluginID: pluginID) }
        open(pin: pin)
    }

    /// Abre som, desempenho ou rede. Tocar de novo no mesmo botão volta para os widgets.
    func showCentral(_ tab: CentralTab) {
        let order = CentralTab.allCases
        centralForward = (order.firstIndex(of: tab) ?? 0) >= (central.flatMap { order.firstIndex(of: $0) } ?? -1)
        withAnimation(SpringPresets.reorder(motion)) { central = central == tab ? nil : tab }
        if !state.isOpenFamily { open(pin: true) }
    }

    func close(force: Bool = false) {
        guard force || !isPinned else { return }
        cancelTimers()
        guard !state.isClosedFamily || state == .hovering else { return }
        if force { isPinned = false }
        let hadKey = panel?.isKeyWindow ?? false
        temporary = nil
        if state == .hovering || state == .temporaryActivity || state == .dragging {
            setState(baseState, animation: SpringPresets.close(motion))
        } else {
            SoundService.play(.close)
            glow.set(nil)
            scheduleUnmount()
            if pull != 0 { pull = 0 }
            setState(.collapsing)
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.state == .collapsing else { return }
                self.setState(self.baseState)
            }
            phaseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + motion.scaled(MotionTokens.contentOut), execute: work)
            // Na próxima abertura o painel volta para a página de sempre, e nada fica medindo com ele fechado.
            if central != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    if self?.state.isClosedFamily == true { self?.central = nil }
                }
            }
        }
        if hadKey {
            // Devolve o teclado ao aplicativo que estava em uso.
            panel?.makeFirstResponder(nil)
            if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                front.activate()
            }
        }
    }

    // MARK: - Puxar para fixar

    /// Chamado durante o arrasto da barra de cima; aplica resistência de elástico.
    func dragPull(_ translation: CGFloat) {
        guard state == .expanded || state == .pinned else { return }
        let t = max(0, translation)
        let limit: CGFloat = 84
        pull = (1 - 1 / (t * 0.55 / limit + 1)) * limit
    }

    func endPull() {
        let trigger = pull >= NotchManager.pullThreshold
        withAnimation(.spring(response: 0.36, dampingFraction: 0.58)) { pull = 0 }
        guard trigger else { return }
        if settings.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        togglePin()
    }

    func toggle() {
        if state.isOpenFamily && state != .collapsing { close(force: true) } else { open() }
    }

    func togglePin() {
        isPinned.toggle()
        if state.showsExpandedContent, state != .editing {
            setState(isPinned ? .pinned : .expanded)
        } else if isPinned {
            open(pin: true)
        }
    }

    func setEditing(_ on: Bool) {
        if on {
            if central != nil { withAnimation(SpringPresets.widget(motion)) { central = nil } }
            if !state.showsExpandedContent { open() }
            DispatchQueue.main.asyncAfter(deadline: .now() + (state.showsExpandedContent ? 0 : 0.15)) {
                self.setState(.editing)
            }
        } else if state == .editing {
            setState(isPinned ? .pinned : .expanded)
        }
    }

    func selectPage(_ index: Int) {
        withAnimation(SpringPresets.widget(motion)) { central = nil; layout.select(index: index) }
    }

    /// Envolve mudanças de layout em animação, para o painel crescer junto com o conteúdo.
    func animateLayout(_ change: () -> Void) {
        withAnimation(SpringPresets.reorder(motion)) { change() }
    }

    private func cancelTimers() {
        openWork?.cancel(); openWork = nil
        closeWork?.cancel(); closeWork = nil
        phaseWork?.cancel(); phaseWork = nil
        temporaryWork?.cancel(); temporaryWork = nil
    }

    // MARK: - Atividades temporárias

    func present(_ activity: TemporaryActivity) {
        guard !settings.pauseActivities, !isLocked else { return }
        if state.isOpenFamily || state == .dragging {
            // Com o painel aberto, mostra um aviso discreto em vez de trocar de estado.
            withAnimation(SpringPresets.activity(motion)) { toast = activity }
            toastWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                withAnimation(.easeOut(duration: 0.2)) { self?.toast = nil }
            }
            toastWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + activity.duration, execute: work)
            return
        }
        cancelTimers()
        temporary = activity
        if state == .temporaryActivity {
            // Já havia um aviso: só troca o conteúdo.
            objectWillChange.send()
        } else {
            setState(.temporaryActivity)
        }
        scheduleTemporaryDismiss(after: activity.duration)
    }

    private func scheduleTemporaryDismiss(after seconds: TimeInterval) {
        temporaryWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.state == .temporaryActivity else { return }
            self.setState(self.baseState)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                if self.state != .temporaryActivity { self.temporary = nil }
            }
        }
        temporaryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func dismissTemporary() {
        guard state == .temporaryActivity else { return }
        temporaryWork?.cancel()
        setState(baseState)
    }

    // MARK: - Mouse

    private var hoverAllowed: Bool {
        !(isFullscreen && settings.fullscreenBehavior != .normal)
    }

    /// Ligado durante o print: o cursor está desenhando a área, não chamando o notch.
    var suspended = false

    /// Contador de eventos de mouse recebidos, para diagnóstico.
    private(set) var mouseEventCount = 0

    private func handleMouse(_ loc: CGPoint, _ type: NSEvent.EventType) {
        guard !prewarming, !suspended else { return }
        mouseEventCount &+= 1
        // Com mais de uma tela, o notch vai para a tela onde o cursor está. Só troca fechado,
        // para um painel aberto ou fixado não sumir da frente de quem está usando.
        if screens.followsCursor, !metrics.screenFrame.contains(loc),
           state == .collapsed || state == .compact || state == .temporaryActivity, type != .leftMouseDown {
            screens.follow(loc)
        }
        // Caminho rápido: com o notch fechado e o cursor longe da câmera não há nada a calcular.
        // É o caso de quase todos os eventos do dia, então precisa custar praticamente zero.
        if type == .mouseMoved, state == .collapsed || state == .compact,
           loc.y < metrics.screenFrame.maxY - 90 || abs(loc.x - metrics.centerX) > 420 {
            if let panel, !panel.ignoresMouseEvents, menuHold == 0 { panel.ignoresMouseEvents = true }
            return
        }
        updateGlow(loc)
        guard !isLocked else { return }
        if type == .leftMouseDown { dragBaseline = NSPasteboard(name: .drag).changeCount }

        switch state {
        case .collapsed, .compact:
            let pad = CGFloat(settings.activationPadding)
            if hoverAllowed, bodyRect(for: state).insetBy(dx: -pad, dy: -pad).contains(loc) {
                if type == .leftMouseDragged { break }
                peeking = settings.hoverPreview && PeekContent.current != nil
                setState(.hovering, animation: peeking ? SpringPresets.activity(motion) : nil)
                scheduleOpen()
            }
        case .hovering:
            if !bodyRect(for: .hovering).insetBy(dx: -8, dy: -8).contains(loc) {
                openWork?.cancel(); openWork = nil
                setState(baseState)
            }
        case .expanding, .expanded:
            let inside = bodyRect(for: state).insetBy(dx: -NotchSpacing.closeTolerance, dy: -NotchSpacing.closeTolerance).contains(loc)
            if inside {
                closeWork?.cancel(); closeWork = nil
            } else if type == .leftMouseDown || type == .rightMouseDown {
                if menuHold == 0 { close() }
            } else if closeWork == nil, menuHold == 0, !(panel?.isKeyWindow ?? false), type != .leftMouseDragged {
                scheduleClose()
            }
        case .temporaryActivity:
            if bodyRect(for: state).contains(loc) {
                // O cursor em cima segura o aviso na tela.
                temporaryWork?.cancel(); temporaryWork = nil
            } else if temporaryWork == nil {
                scheduleTemporaryDismiss(after: 1.2)
            }
        case .dragging:
            if type == .leftMouseUp {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    if self?.state == .dragging { self?.close(force: true) }
                }
            } else if type == .leftMouseDragged,
                      !bodyRect(for: .dragging).insetBy(dx: -90, dy: -70).contains(loc) {
                setState(baseState, animation: SpringPresets.close(motion))
            }
        case .pinned, .editing, .collapsing:
            break
        }

        if type == .leftMouseDragged, state.isClosedFamily || state == .temporaryActivity {
            detectFileDrag(at: loc)
        }
        updateMouseIgnore(loc)
    }

    private func detectFileDrag(at loc: CGPoint) {
        let pb = NSPasteboard(name: .drag)
        guard pb.changeCount != dragBaseline else { return }
        let zone = bodyRect(for: .dragging).insetBy(dx: -70, dy: -50)
        guard zone.contains(loc) else { return }
        let types = pb.types ?? []
        guard types.contains(.fileURL) || types.contains(.URL) || types.contains(.string) else { return }
        cancelTimers()
        temporary = nil
        setState(.dragging)
    }

    private func scheduleOpen() {
        openWork?.cancel()
        if !contentMounted {
            // Espera a reação do cursor assentar e monta o painel enquanto a prévia está parada.
            let mount = DispatchWorkItem { [weak self] in
                guard let self, self.state == .hovering else { return }
                self.mountContent()
                self.scheduleUnmount()
            }
            mountWork?.cancel()
            mountWork = mount
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: mount)
        }
        guard settings.openOnHover else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.state == .hovering else { return }
            self.open()
        }
        openWork = work
        // Na prévia o painel só abre inteiro se o cursor continuar ali.
        let delay = peeking ? max(settings.openDelay, settings.previewDwell) : settings.openDelay
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.02, delay), execute: work)
    }

    /// Atualiza o ponto do brilho da borda (em coordenadas da janela, origem no topo).
    private func updateGlow(_ loc: CGPoint) {
        guard settings.pointerGlow, state.isOpenFamily, state != .collapsing,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
              bodyRect(for: state).insetBy(dx: -70, dy: -70).contains(loc) else {
            if glow.point != nil { glow.set(nil) }
            return
        }
        let f = panelFrame
        glow.set(CGPoint(x: loc.x - f.minX, y: f.maxY - loc.y))
    }

    private func scheduleClose() {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.closeWork = nil
            let loc = NSEvent.mouseLocation
            let inside = self.bodyRect(for: self.state).insetBy(dx: -NotchSpacing.closeTolerance, dy: -NotchSpacing.closeTolerance).contains(loc)
            if !inside, self.menuHold == 0, self.state == .expanded || self.state == .expanding { self.close() }
        }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, settings.closeDelay), execute: work)
    }

    /// A janela só recebe o mouse quando o cursor está sobre a forma visível.
    /// Fora dela, os cliques passam direto para o que estiver atrás.
    private func updateMouseIgnore(_ loc: CGPoint) {
        guard let panel else { return }
        let rect = bodyRect(for: state).insetBy(dx: -3, dy: -3)
        let interactive = rect.contains(loc) || menuHold > 0
        if panel.ignoresMouseEvents == interactive { panel.ignoresMouseEvents = !interactive }
    }

    #if DEBUG
    /// Mostra um notch repetido na própria tela, deslocado, para conferir o desenho sem outro monitor.
    func debugMirror(_ on: Bool) {
        var m = metrics
        m.hasPhysicalNotch = false
        m.notchWidth = 180
        m.centerX = metrics.centerX - 480
        syncMirrors(on ? [MirrorScreen(id: "debug", metrics: m)] : screens.mirrors)
    }

    func debugMouse(dx: Double, dy: Double) {
        handleMouse(CGPoint(x: metrics.centerX + dx, y: metrics.screenFrame.maxY - dy), .mouseMoved)
    }
    #endif

    /// Clique no corpo do notch fechado.
    func handleTap() {
        guard settings.openOnClick else { return }
        if state.isClosedFamily || state == .temporaryActivity {
            if let kind = activities.primary?.kind ?? (baseState == .compact && (WidgetMetrics.env?.usage.sideWidth ?? 0) > 0 ? .usage : nil), state != .temporaryActivity, baseState == .compact {
                open(showing: kind, pin: settings.pinOnClick)
            } else {
                open(pin: settings.pinOnClick)
            }
        }
    }

    // MARK: - Gestos do trackpad

    private func handleScroll(_ e: NSEvent) -> Bool {
        guard settings.gesturesEnabled, e.hasPreciseScrollingDeltas else { return false }
        if e.phase == .began || e.phase == .mayBegin {
            scrollAccum = .zero
            scrollHandled = false
        }
        guard !scrollHandled, e.momentumPhase == [] else { return false }
        scrollAccum.x += e.scrollingDeltaX
        scrollAccum.y += e.scrollingDeltaY
        let ax = abs(scrollAccum.x), ay = abs(scrollAccum.y)

        if state.isClosedFamily {
            if scrollAccum.y > 24, ay > ax { scrollHandled = true; open(); return true }
            return false
        }
        guard state == .expanded || state == .pinned else { return false }
        if ax > 60, ax > ay * 1.6, central == nil {
            scrollHandled = true
            withAnimation(SpringPresets.widget(motion)) { layout.step(scrollAccum.x < 0 ? 1 : -1) }
            return true
        }
        // Deslizar para cima na faixa superior recolhe o painel.
        let loc = NSEvent.mouseLocation
        let band = metrics.screenFrame.maxY - loc.y < metrics.notchHeight + 4
        if band, scrollAccum.y < -40, ay > ax * 1.6 {
            scrollHandled = true
            close(force: true)
            return true
        }
        return false
    }

    // MARK: - Tela cheia

    private func checkFullscreen() {
        let menuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let screenTop = NSScreen.screens.first?.frame.maxY ?? 0
        let primary = NSScreen.screens.first?.frame
        /// Em tela cheia a janela da barra de menus sai da lista de janelas visíveis.
        func isFull(_ frame: CGRect) -> Bool {
            // Sem "Os monitores têm Spaces separados", só a tela principal tem barra de menus.
            // Nas outras a falta dela não quer dizer tela cheia.
            if !NSScreen.screensHaveSeparateSpaces, frame != primary { return false }
            let menuBarVisible = list.contains { w in
                guard (w[kCGWindowLayer as String] as? Int) == menuLevel,
                      let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                      let x = b["X"], let y = b["Y"], let width = b["Width"] else { return false }
                // Coordenadas do Quartz têm origem no topo da tela principal.
                let midX = x + width / 2
                let top = screenTop - y
                return midX >= frame.minX && midX <= frame.maxX && abs(top - frame.maxY) < 4
            }
            return !menuBarVisible
        }
        let full = isFull(metrics.screenFrame)
        let mirrorsFull = Set(mirrorScreens.filter { isFull($0.metrics.screenFrame) }.map(\.id))
        if full != isFullscreen || mirrorsFull != fullscreenMirrors {
            fullscreenMirrors = mirrorsFull
            if full != isFullscreen { isFullscreen = full }
            applyFullscreenVisibility()
        }
    }

    /// Monitores repetidos que estão com um aplicativo em tela cheia.
    private var fullscreenMirrors: Set<String> = []

    private func applyFullscreenVisibility() {
        let hide = isFullscreen && settings.fullscreenBehavior == .hide
        panel?.alphaValue = hide ? 0 : 1
        if hide { panel?.ignoresMouseEvents = true }
        for (id, mirror) in mirrorPanels {
            mirror.alphaValue = settings.fullscreenBehavior == .hide && fullscreenMirrors.contains(id) ? 0 : 1
        }
    }
}
