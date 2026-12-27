import SwiftUI

/// Botão que encolhe de leve ao ser pressionado.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.9
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(SpringPresets.button, value: configuration.isPressed)
    }
}

/// Botão redondo com ícone SF Symbols e realce no hover.
struct IconButton: View {
    let symbol: String
    var size: CGFloat = 13
    var diameter: CGFloat = 24
    var tint: Color = NotchColors.textPrimary
    var active: Bool = false
    var help: String = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: diameter, height: diameter)
                .background(Circle().fill(Color.white.opacity(active ? 0.18 : (hovering ? 0.12 : 0))))
                .contentShape(Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help.isEmpty ? symbol : help)
    }
}

/// Botão em cápsula com texto.
struct PillButton: View {
    let title: String
    var symbol: String? = nil
    var tint: Color = Color.white.opacity(0.14)
    var foreground: Color = .white
    let action: () -> Void
    @State private var hovering = false

    /// Width of a button with a symbol, rounded up. Used to break lines before drawing.
    static func width(title: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        let text = (title as NSString).size(withAttributes: [.font: font]).width
        return ceil(text) + 12 + 4 + 20
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
                Text(title).font(NotchFont.label()).lineLimit(1)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 10)
            .frame(height: 22)
            .background(Capsule().fill(tint).brightness(hovering ? 0.08 : 0))
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle(scale: 0.95))
        .onHover { hovering = $0 }
    }
}

/// Estado vazio padrão de um widget.
struct EmptyState: View {
    let symbol: String
    let text: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(NotchColors.textTertiary)
            Text(text)
                .font(NotchFont.caption())
                .foregroundStyle(NotchColors.textSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                PillButton(title: actionTitle, action: action)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Texto que desliza quando não cabe na largura disponível.
struct MarqueeText: View {
    let text: String
    var font: Font = NotchFont.title()
    var color: Color = NotchColors.textPrimary
    var height: CGFloat = 16
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var slide = false

    private var overflow: CGFloat { max(0, textWidth - boxWidth) }

    var body: some View {
        Color.clear
            .frame(height: height)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boxWidth = $0 }
            .overlay(alignment: .leading) {
                Text(text)
                    .font(font)
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
                    .offset(x: slide ? -overflow : 0)
            }
            .clipped()
            .onChange(of: text) { restart() }
            .onChange(of: overflow) { restart() }
            .onAppear { restart() }
    }

    private func restart() {
        withAnimation(.linear(duration: 0)) { slide = false }
        guard overflow > 1 else { return }
        let duration = Double(overflow) / 28 + 0.4
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            withAnimation(.linear(duration: duration).delay(1.4).repeatForever(autoreverses: true)) {
                slide = true
            }
        }
    }
}

/// Anel de progresso fino.
struct RingGauge: View {
    var progress: Double
    var tint: Color
    var lineWidth: CGFloat = 3

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.3), value: progress)
        }
    }
}

/// Barra de progresso fina.
struct BarGauge: View {
    var progress: Double
    var tint: Color
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(tint)
                    .frame(width: max(height, geo.size.width * max(0, min(1, progress))))
                    .animation(.easeOut(duration: 0.3), value: progress)
            }
        }
        .frame(height: height)
    }
}

/// Barras decorativas de reprodução. Não representam o áudio real.
struct PlaybackBars: View {
    var playing: Bool
    var tint: Color = .white
    var count = 4
    var height: CGFloat = 12

    var body: some View {
        TimelineView(.periodic(from: .now, by: playing ? 0.2 : 3600)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<count, id: \.self) { i in
                    let phase = sin(t * (3.1 + Double(i) * 0.9) + Double(i) * 1.7)
                    let level = playing ? 0.35 + 0.65 * abs(phase) : 0.22
                    Capsule()
                        .fill(tint)
                        .frame(width: 2.5, height: max(2.5, height * level))
                }
            }
            .frame(height: height)
        }
        .accessibilityHidden(true)
    }
}

/// Estado compacto de um widget desconectado: ícone, duas linhas e uma ação pequena.
struct ConnectRow: View {
    var icon: NSImage? = nil
    var symbol: String = "app.dashed"
    var title: String
    var subtitle: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 9) {
            Group {
                if let icon {
                    Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
                } else {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                        .overlay(Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(NotchColors.textSecondary))
                }
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(NotchFont.title(0.95)).foregroundStyle(.white).lineLimit(1)
                Text(subtitle).font(NotchFont.caption(0.95)).foregroundStyle(NotchColors.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let actionTitle, let action {
                PillButton(title: actionTitle, action: action)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Luz colorida discreta no canto do cartão, na cor do aplicativo.
struct CardGlow: View {
    var color: Color
    var strength: Double = 0.2

    var body: some View {
        RadialGradient(colors: [color.opacity(strength), color.opacity(0)], center: .topLeading, startRadius: 0, endRadius: 150)
            .padding(-NotchSpacing.cardPadding)
            .allowsHitTesting(false)
    }
}

/// Ponto que respira enquanto algo está em andamento. Fica parado com a redução de movimento.
struct PulseDot: View {
    var color: Color
    var size: CGFloat = 7

    var body: some View {
        if MotionSettings.current.reduceMotion {
            Circle().fill(color).frame(width: size, height: size)
        } else {
            PhaseAnimator([0.35, 1.0]) { phase in
                Circle().fill(color).frame(width: size, height: size)
                    .opacity(phase)
                    .scaleEffect(0.8 + 0.2 * phase)
                    .shadow(color: color.opacity(0.7 * phase), radius: 4)
            } animation: { _ in .easeInOut(duration: 0.85) }
        }
    }
}

/// Botão redondo de controle (microfone, fone) com resposta física ao clicar.
struct ControlButton: View {
    let symbol: String
    var tint: Color = .white
    var help: String = ""
    var pulse: Int = 0
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .symbolEffect(.bounce, value: pulse)
                .frame(width: 30, height: 26)
                .background(Capsule().fill(Color.white.opacity(hovering ? 0.2 : 0.1)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(hovering ? 0.18 : 0.06), lineWidth: 0.5))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle(scale: 0.88))
        .onHover { h in withAnimation(.easeOut(duration: MotionTokens.hoverFeedback)) { hovering = h } }
        .help(help)
        .accessibilityLabel(help)
    }
}
