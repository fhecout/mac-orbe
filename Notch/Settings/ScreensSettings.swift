import SwiftUI
import AppKit

/// Página Telas: em quais monitores o Orbe aparece.
struct ScreensSection: View {
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @ObservedObject private var screens = AppEnvironment.shared.screens

    #if DEBUG
    /// Monitores de exemplo, para conferir a página sem ter três telas ligadas.
    static var sample: [ScreenInfo]?
    #endif

    private var list: [ScreenInfo] {
        #if DEBUG
        if let sample = ScreensSection.sample { return sample }
        #endif
        return screens.connected
    }

    private var activeID: String {
        #if DEBUG
        if let sample = ScreensSection.sample { return sample.first { isOn($0) }?.id ?? "" }
        #endif
        return screens.currentID
    }

    private func isOn(_ s: ScreenInfo) -> Bool { !settings.excludedScreens.contains(s.id) }

    /// O Orbe precisa de pelo menos uma tela, então a última ligada não pode ser desligada.
    private func isLastOn(_ s: ScreenInfo) -> Bool {
        let on = list.filter(isOn)
        return on.count == 1 && on.first?.id == s.id
    }

    private func set(_ s: ScreenInfo, on: Bool) {
        guard on || !isLastOn(s) else { return }
        var excluded = settings.excludedScreens.filter { $0 != s.id }
        if !on { excluded.append(s.id) }
        withAnimation(settings.reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.72)) {
            settings.excludedScreens = excluded
        }
    }

    /// Monitores desligados aqui que não estão conectados agora.
    private var remembered: [String] {
        settings.excludedScreens.filter { id in !list.contains { $0.id == id } }
    }

    private func detail(_ s: ScreenInfo) -> String {
        let size = "\(Int(s.frame.width)) × \(Int(s.frame.height))"
        guard isOn(s) else { return "O Orbe não aparece aqui · \(size)" }
        return (s.hasNotch ? "No notch do MacBook" : "Em uma ilha no topo da tela") + " · \(size)"
    }

    var body: some View {
        Section {
            DisplayMap(screens: list, activeID: activeID, accent: settings.accentFill,
                       isOn: isOn, isLocked: isLastOn) { set($0, on: !isOn($0)) }
                .listRowInsets(EdgeInsets())
        } footer: {
            Text(list.count > 1
                 ? "Os monitores aparecem na mesma posição dos Ajustes do Sistema. Clique em um deles para ligar ou desligar o Orbe."
                 : "Só há um monitor conectado agora. Quando você ligar outro, ele aparece aqui e o Orbe já vai para ele.")
        }

        Section {
            ForEach(Array(list.enumerated()), id: \.element.id) { index, s in
                HStack(spacing: 12) {
                    DisplayNumber(index + 1, on: isOn(s), accent: settings.accentFill)
                    Image(systemName: s.hasNotch ? "laptopcomputer" : "display")
                        .font(.system(size: 17))
                        .foregroundStyle(isOn(s) ? .primary : .secondary)
                        .frame(width: 26)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(s.name)
                            if s.id == activeID, isOn(s), list.count > 1 {
                                Text("cursor aqui")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(settings.accent)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Capsule().fill(settings.accent.opacity(0.14)))
                            }
                        }
                        Text(detail(s)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Toggle("Mostrar o Orbe em \(s.name)", isOn: Binding(get: { isOn(s) }, set: { set(s, on: $0) }))
                        .labelsHidden()
                        .disabled(isLastOn(s))
                        .help(isLastOn(s) ? "O Orbe precisa de pelo menos um monitor." : "")
                }
                .padding(.vertical, 2)
            }
            if !remembered.isEmpty {
                HStack {
                    Text(remembered.count == 1
                         ? "1 monitor desconectado continua desligado."
                         : "\(remembered.count) monitores desconectados continuam desligados.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Esquecer") {
                        settings.excludedScreens = settings.excludedScreens.filter { id in list.contains { $0.id == id } }
                    }
                    .controlSize(.small)
                }
            }
        } header: {
            HStack {
                Text("Monitores")
                Spacer()
                if list.count > 1 {
                    Button("Identificar") { ScreenIdentifier.shared.flash(accent: settings.accentFill) }
                        .controlSize(.small)
                        .help("Mostra o número de cada monitor na própria tela por alguns segundos")
                }
            }
        }

        Section {
            Picker("Com mais de um monitor", selection: Binding(
                get: { settings.screenMode == "follow" ? "follow" : "all" },
                set: { settings.screenMode = $0 })) {
                Text("Mostrar em todos ao mesmo tempo").tag("all")
                Text("Mostrar só onde o cursor está").tag("follow")
            }
            .pickerStyle(.radioGroup)
            if settings.screenMode != "follow" {
                Toggle("Repetir os avisos em todos os monitores", isOn: Binding(
                    get: { settings.mirrorAlerts }, set: { settings.mirrorAlerts = $0 }))
            }
        } footer: {
            Text(settings.screenMode == "follow"
                 ? "O Orbe muda de monitor junto com o cursor e some dos outros."
                 : (settings.mirrorAlerts
                    ? "O notch e os avisos aparecem em todos os monitores ligados. O painel abre no monitor em que o cursor está."
                    : "O notch aparece em todos os monitores ligados, mas os avisos só no monitor em que o cursor está."))
        }

        Section("Tela cheia") {
            Picker("Com um aplicativo em tela cheia", selection: Binding(
                get: { settings.fullscreenBehaviorRaw }, set: { settings.fullscreenBehaviorRaw = $0 })) {
                ForEach(FullscreenBehavior.allCases) { Text($0.title).tag($0.rawValue) }
            }
        }
    }
}

/// Número do monitor, igual no desenho e na lista, para saber qual é qual quando os nomes se repetem.
private struct DisplayNumber: View {
    let number: Int
    let on: Bool
    let accent: Color

    init(_ number: Int, on: Bool, accent: Color) {
        self.number = number
        self.on = on
        self.accent = accent
    }

    var body: some View {
        Text("\(number)")
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(on ? Color.white : Color.secondary)
            .frame(width: 20, height: 20)
            .background(Circle().fill(on ? accent : Color.primary.opacity(0.1)))
            .accessibilityHidden(true)
    }
}

/// Desenho dos monitores na posição real, com o Orbe nos que estão ligados.
private struct DisplayMap: View {
    let screens: [ScreenInfo]
    let activeID: String
    let accent: Color
    let isOn: (ScreenInfo) -> Bool
    let isLocked: (ScreenInfo) -> Bool
    let toggle: (ScreenInfo) -> Void

    var body: some View {
        GeometryReader { geo in
            let union = screens.reduce(CGRect.null) { $0.union($1.frame) }
            let fit = min((geo.size.width - 56) / max(union.width, 1), (geo.size.height - 44) / max(union.height, 1))
            let scale = min(fit, 0.16)
            ZStack(alignment: .topLeading) {
                ForEach(Array(screens.enumerated()), id: \.element.id) { index, s in
                    // O AppKit mede de baixo para cima; o desenho, de cima para baixo.
                    let w = s.frame.width * scale, h = s.frame.height * scale
                    DisplayTile(screen: s, number: index + 1, on: isOn(s), active: s.id == activeID && screens.count > 1,
                                locked: isLocked(s), accent: accent) { toggle(s) }
                        .frame(width: w - 6, height: h - 6)
                        .offset(x: (s.frame.minX - union.minX) * scale + 3, y: (union.maxY - s.frame.maxY) * scale + 3)
                }
            }
            .frame(width: union.width * scale, height: union.height * scale, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 216)
    }
}

private struct DisplayTile: View {
    let screen: ScreenInfo
    let number: Int
    let on: Bool
    let active: Bool
    let locked: Bool
    let accent: Color
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            GeometryReader { geo in
                let orbe = min(30, max(14, geo.size.height * 0.3))
                let island = max(20, geo.size.width * (screen.hasNotch ? 0.13 : 0.16))
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(on ? Color.black : Color.primary.opacity(0.06))
                    if on {
                        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(accent.opacity(0.3))
                    }
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(on ? (active ? accent : Color.white.opacity(0.18)) : Color.secondary.opacity(0.45),
                                      style: StrokeStyle(lineWidth: active ? 2 : 1, dash: on ? [] : [4, 3]))

                    if on {
                        VStack(spacing: 2) {
                            UnevenRoundedRectangle(bottomLeadingRadius: 3.5, bottomTrailingRadius: 3.5, style: .continuous)
                                .fill(Color.black)
                                .frame(width: island, height: 6)
                            OrbeFigure(width: orbe, mood: active || hovering ? .happy : .idle)
                        }
                        .transition(.scale(scale: 0.4, anchor: .top).combined(with: .opacity))
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Spacer(minLength: 0)
                        // Monitor em pé é estreito: o nome vai embaixo do número, em até duas linhas.
                        let narrow = geo.size.width < 120
                        let layout = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                                            : AnyLayout(HStackLayout(spacing: 5))
                        layout {
                            DisplayNumber(number, on: on, accent: accent).scaleEffect(0.85)
                            Text(screen.name)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(on ? Color.white : Color.secondary)
                                .lineLimit(narrow ? 2 : 1)
                                .minimumScaleFactor(0.85)
                                .truncationMode(.tail)
                                .fixedSize(horizontal: false, vertical: true)
                            if !narrow { Spacer(minLength: 0) }
                        }
                        if !on {
                            Text("Desligado").font(.system(size: 10)).foregroundStyle(.secondary).padding(.leading, 3)
                        }
                    }
                    .padding(6)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .scaleEffect(hovering && !locked && !reduceMotion ? 1.025 : 1)
        .animation(.easeOut(duration: 0.16), value: hovering)
        .onHover { hovering = $0 }
        .help(locked ? "O Orbe precisa de pelo menos um monitor." : (on ? "Clique para tirar o Orbe deste monitor" : "Clique para mostrar o Orbe neste monitor"))
        .accessibilityLabel("Monitor \(number), \(screen.name)")
        .accessibilityValue(on ? "Orbe ligado" : "Orbe desligado")
        .accessibilityHint(locked ? "O Orbe precisa de pelo menos um monitor." : "Liga ou desliga o Orbe neste monitor")
    }
}

/// Mostra por alguns segundos, em cada monitor, o número que ele tem na página Telas.
final class ScreenIdentifier {
    static let shared = ScreenIdentifier()
    private var windows: [NSWindow] = []
    private var work: DispatchWorkItem?

    func flash(accent: Color) {
        close()
        for (index, screen) in NSScreen.screens.enumerated() {
            let size = CGSize(width: 220, height: 220)
            let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2,
                               width: size.width, height: size.height)
            let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
            window.level = .statusBar
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = true
            window.ignoresMouseEvents = true
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            window.contentView = NSHostingView(rootView: IdentifierBadge(number: index + 1, name: screen.localizedName, accent: accent))
            window.alphaValue = 0
            window.orderFrontRegardless()
            window.animator().alphaValue = 1
            windows.append(window)
        }
        let work = DispatchWorkItem { [weak self] in self?.close() }
        self.work = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    private func close() {
        work?.cancel(); work = nil
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
    }
}

private struct IdentifierBadge: View {
    let number: Int
    let name: String
    let accent: Color

    var body: some View {
        VStack(spacing: 6) {
            OrbeFigure(width: 34, mood: .happy)
            Text("\(number)")
                .font(.system(size: 84, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
            Text(name)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
        }
        .padding(16)
        .frame(width: 220, height: 220)
        .background(RoundedRectangle(cornerRadius: 34, style: .continuous).fill(Color.black.opacity(0.86)))
        .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).strokeBorder(accent, lineWidth: 2))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Monitor \(number), \(name)")
    }
}
