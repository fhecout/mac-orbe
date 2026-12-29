import SwiftUI
import UniformTypeIdentifiers

/// Raiz da janela: desenha a forma do notch e troca o conteúdo conforme o estado.
struct NotchRootView: View {
    @ObservedObject var manager: NotchManager
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @ObservedObject private var layout = AppEnvironment.shared.layout
    @ObservedObject private var activities = AppEnvironment.shared.activities
    @ObservedObject private var music = AppEnvironment.shared.music
    @ObservedObject private var calendar = AppEnvironment.shared.calendar
    @ObservedObject private var usage = AppEnvironment.shared.usage
    /// Forma realmente desenhada. Largura e altura têm molas próprias (ver `retarget`).
    @State private var drawn: ShapeTarget?

    var body: some View {
        let state = manager.state
        let size = manager.bodySize(for: state)
        let radii = manager.radii(for: state)
        let target = ShapeTarget(width: size.width, height: size.height, top: radii.top, bottom: radii.bottom)
        let now = drawn ?? target
        let shape = DynamicNotchShape(bodyWidth: now.width, bodyHeight: now.height,
                                      topRadius: now.top, bottomRadius: now.bottom)
        let m = manager.motion
        let showsTheme = state.isOpenFamily || state == .dragging || state == .temporaryActivity

        ZStack(alignment: .top) {
            NotchBackground(theme: showsTheme ? settings.effectiveTheme : .black,
                            blur: settings.blurIntensity, notchHeight: manager.metrics.notchHeight,
                            bodyHeight: size.height,
                            ambient: music.now?.isPlaying == true ? music.tint : settings.accent.opacity(0.45))
                // A troca de tema é instantânea: um esmaecimento aqui deixaria o painel inteiro translúcido por um instante.
                .animation(nil, value: showsTheme)

            // Camada própria: dentro da pilha de baixo, o tamanho do painel empurraria a prévia e os avisos.
            if manager.contentMounted || state.isOpenFamily {
                // Tamanho final desde o primeiro quadro: quem anima é só a máscara, sem refazer o layout.
                let open = manager.expandedSize
                let revealed = state.showsExpandedContent
                ZStack(alignment: .top) {
                    ExpandedNotchView()
                    if manager.prewarming {
                        ForEach(layout.pages) { PageView(page: $0) }.environment(\.panelRevealed, true)
                    }
                }
                .environment(\.panelRevealed, revealed)
                .frame(width: open.width, height: open.height, alignment: .top)
                // Quase zero em vez de zero: o SwiftUI só desenha de fato (e guarda em memória) o que não é invisível.
                .opacity(revealed ? 1 : 0.004)
                .animation(revealed ? .easeOut(duration: m.scaled(MotionTokens.contentIn)) : .easeIn(duration: m.scaled(MotionTokens.contentOut)), value: revealed)
                .allowsHitTesting(revealed)
                .accessibilityHidden(!revealed)
            }

            ZStack(alignment: .top) {
                if state.isClosedFamily || state == .temporaryActivity {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { manager.handleTap() }
                        .contextMenu { NotchContextMenu() }
                }
                if state == .hovering, manager.peeking {
                    PeekView()
                        .transition(.notchContent(m))
                }
                if state == .compact || (state == .hovering && manager.baseState == .compact && !manager.peeking) {
                    CompactNotchView()
                        .transition(.notchSide(m))
                }
                if state == .temporaryActivity, let activity = manager.temporary {
                    ActivityView(activity: activity)
                        .id(activity.id)
                        .transition(.notchContent(m))
                }
                if state == .dragging {
                    DropZoneView()
                        .transition(.notchContent(m))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipShape(shape)
        .overlay {
            // Fio de luz na borda inferior, como a quina de um vidro.
            if showsTheme, settings.effectiveTheme == .edge {
                let h = NotchManager.canvas.height
                shape.stroke(LinearGradient(stops: [.init(color: .white.opacity(0), location: max(0, size.height - 90) / h),
                                                    .init(color: .white.opacity(0.42), location: size.height / h)],
                                            startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    .blendMode(.plusLighter)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .overlay {
            if settings.pointerGlow { PointerGlowOverlay(glow: manager.glow, shape: shape) }
        }
        .shadow(color: .black.opacity(state.isOpenFamily ? settings.shadow : 0), radius: 16, y: 8)
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: nil) { providers in
            manager.onDrop?(providers)
            return true
        }
        .environment(\.colorScheme, .dark)
        .tint(settings.accent)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mac Orbe")
        .onChange(of: target, initial: true) { old, new in retarget(from: drawn ?? old, to: new) }
    }

    /// Leva a forma até o novo tamanho. Em mudanças grandes, largura e altura usam molas diferentes.
    private func retarget(from old: ShapeTarget, to new: ShapeTarget) {
        guard drawn != nil else { drawn = new; return }
        let m = manager.motion
        let dw = new.width - old.width, dh = new.height - old.height
        let small = abs(dw) < 44 && abs(dh) < 44
        let growing = dw + dh > 0
        let wAnim: Animation = small ? SpringPresets.hover(m) : (growing ? SpringPresets.openWidth(m) : SpringPresets.closeWidth(m))
        let hAnim: Animation = small ? SpringPresets.hover(m) : (growing ? SpringPresets.openHeight(m) : SpringPresets.closeHeight(m))
        withAnimation(wAnim) {
            drawn?.width = new.width
            drawn?.top = new.top
        }
        withAnimation(hAnim) {
            drawn?.height = new.height
            drawn?.bottom = new.bottom
        }
    }
}

private struct ShapeTarget: Equatable {
    var width: CGFloat
    var height: CGFloat
    var top: CGFloat
    var bottom: CGFloat
}

/// Menu do clique direito no notch.
struct NotchContextMenu: View {
    @ObservedObject private var manager = AppEnvironment.shared.manager
    @ObservedObject private var settings = AppEnvironment.shared.settings

    var body: some View {
        Button(manager.state.isOpenFamily ? "Recolher" : "Abrir notch") { manager.toggle() }
        Button(manager.isPinned ? "Desafixar painel" : "Fixar painel") { manager.togglePin() }
        Button("Editar widgets") { manager.setEditing(true) }
        Divider()
        Toggle("Modo discreto", isOn: Binding(get: { settings.discreetMode }, set: { settings.discreetMode = $0 }))
        Toggle("Pausar atividades", isOn: Binding(get: { settings.pauseActivities }, set: { settings.pauseActivities = $0 }))
        Divider()
        Button("Configurações…") { AppEnvironment.shared.showSettings() }
        Button("Encerrar Mac Orbe") { NSApp.terminate(nil) }
    }
}

/// Laterais do notch fechado com uma atividade em andamento.
struct CompactNotchView: View {
    @ObservedObject private var manager = AppEnvironment.shared.manager
    @ObservedObject private var activities = AppEnvironment.shared.activities
    /// Medidas de outra tela, quando o notch é repetido nela.
    var notchHeight: CGFloat?
    var closedWidth: CGFloat?
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @ObservedObject private var usage = AppEnvironment.shared.usage

    private func notchOrbe(_ height: CGFloat) -> some View {
        StyledOrbe(width: min(20, height - 12))
            .frame(width: NotchSpacing.usageRing, height: height)
            .accessibilityHidden(true)
    }

    var body: some View {
        let side = NotchSpacing.compactSide
        let height = notchHeight ?? manager.metrics.notchHeight
        HStack(spacing: 0) {
            Color.clear.frame(width: manager.orbeSlot)
            UsageCompactSide(leading: true, height: height)
            if let a = activities.primary {
                a.leading.frame(width: side - 8, height: height - 8).padding(.leading, 6).id(a.id)
            }
            Spacer(minLength: closedWidth ?? manager.closedSize.width)
            if let a = activities.primary {
                a.trailing.frame(width: side - 8, height: height - 8).padding(.trailing, 6).id(a.id)
            }
            UsageCompactSide(leading: false, height: height)
                .overlay(alignment: .trailing) {
                    if settings.orbeInNotch, manager.orbeSlot == 0 { notchOrbe(height) }
                }
            if manager.orbeSlot > 0 { notchOrbe(height) }
        }
        .frame(height: height)
        .allowsHitTesting(false)
    }
}

/// Aviso rápido (música trocou, bateria conectada, temporizador terminou, reunião próxima).
struct ActivityView: View {
    let activity: TemporaryActivity
    /// Altura do notch de outra tela, quando o aviso é repetido nela.
    var notchHeight: CGFloat?
    @ObservedObject private var manager = AppEnvironment.shared.manager

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: notchHeight ?? manager.metrics.notchHeight)
            HStack(spacing: 10) {
                if let art = activity.art {
                    art
                } else if let icon = activity.icon {
                    Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
                        .frame(width: 36, height: 36)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: activity.symbol)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 16, height: 16)
                                .background(Circle().fill(activity.tint))
                                .overlay(Circle().strokeBorder(Color.black, lineWidth: 1.5))
                                .offset(x: 3, y: 2)
                                .symbolEffect(.bounce, value: activity.id)
                        }
                } else {
                    Image(systemName: activity.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(activity.tint)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(activity.tint.opacity(0.16)))
                        .symbolEffect(.bounce, value: activity.id)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(activity.title)
                        .font(NotchFont.title())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let sub = activity.subtitle {
                        Text(sub)
                            .font(NotchFont.caption())
                            .foregroundStyle(NotchColors.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if let t = activity.secondaryTitle, let act = activity.secondaryAction {
                    PillButton(title: t) { act(); manager.dismissTemporary() }
                }
                if let t = activity.actionTitle, let act = activity.action {
                    PillButton(title: t, tint: activity.tint == .white ? NotchColors.blue : activity.tint) {
                        act()
                        manager.dismissTemporary()
                    }
                }
            }
            .padding(.horizontal, 16)
            .frame(maxHeight: .infinity)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Área de soltura mostrada enquanto um arquivo é arrastado para o notch.
struct DropZoneView: View {
    @ObservedObject private var manager = AppEnvironment.shared.manager
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: manager.metrics.notchHeight)
            VStack(spacing: 8) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(.white)
                    .scaleEffect(pulse ? 1.06 : 0.96)
                Text("Solte para guardar na bandeja")
                    .font(NotchFont.body())
                    .foregroundStyle(NotchColors.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.22), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
            .padding(.top, 2)
        }
        .onAppear {
            guard !manager.motion.reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

/// Notch repetido em outro monitor: mostra o notch fechado, a atividade em andamento e os avisos.
/// Não abre o painel. Quando o cursor chega a essa tela, o notch de verdade vem para ela.
struct MirrorNotchView: View {
    @ObservedObject var manager: NotchManager
    let metrics: NotchMetrics
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @ObservedObject private var activities = AppEnvironment.shared.activities
    @ObservedObject private var usage = AppEnvironment.shared.usage

    static let canvas = CGSize(width: 760, height: 180)

    var body: some View {
        let closed = CGSize(width: metrics.notchWidth + CGFloat(settings.closedExtraWidth), height: metrics.notchHeight)
        let alert = manager.state == .temporaryActivity && settings.mirrorAlerts ? manager.temporary : nil
        let compact = manager.baseState == .compact
        let size: CGSize = alert != nil
            ? CGSize(width: max(closed.width + 190, 380), height: closed.height + 62)
            : CGSize(width: closed.width + (compact ? manager.sideWidth * 2 : 0), height: closed.height)
        let radii: (top: CGFloat, bottom: CGFloat) = alert != nil
            ? (10, min(CGFloat(settings.cornerRadius), 20)) : (6, compact ? 11 : 10)
        let m = manager.motion
        let shape = DynamicNotchShape(bodyWidth: size.width, bodyHeight: size.height,
                                      topRadius: radii.top, bottomRadius: radii.bottom)

        ZStack(alignment: .top) {
            NotchBackground(theme: alert != nil ? settings.effectiveTheme : .black, blur: settings.blurIntensity,
                            notchHeight: metrics.notchHeight, bodyHeight: size.height,
                            ambient: settings.accent.opacity(0.45))
                .animation(nil, value: alert != nil)
            ZStack(alignment: .top) {
                if let alert {
                    ActivityView(activity: alert, notchHeight: metrics.notchHeight)
                        .id(alert.id)
                        .transition(.notchContent(m))
                } else if compact {
                    CompactNotchView(notchHeight: metrics.notchHeight, closedWidth: closed.width)
                        .transition(.notchSide(m))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipShape(shape)
        .overlay {
            // O mesmo fio de luz do notch principal no tema "Borda de vidro".
            if alert != nil, settings.effectiveTheme == .edge {
                let h = MirrorNotchView.canvas.height
                shape.stroke(LinearGradient(stops: [.init(color: .white.opacity(0), location: max(0, size.height - 90) / h),
                                                    .init(color: .white.opacity(0.42), location: size.height / h)],
                                            startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    .blendMode(.plusLighter)
                    .transition(.opacity)
            }
        }
        .animation(SpringPresets.activity(m), value: size)
        .environment(\.colorScheme, .dark)
        .tint(settings.accent)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
