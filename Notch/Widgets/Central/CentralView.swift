import SwiftUI
import AppKit

/// Telas de acesso rápido da barra de cima: som, desempenho e rede.
enum CentralTab: String, CaseIterable, Identifiable {
    case sound, performance, network
    var id: String { rawValue }

    var title: String {
        switch self {
        case .sound: return "Som"
        case .performance: return "Desempenho"
        case .network: return "Rede"
        }
    }

    var symbol: String {
        switch self {
        case .sound: return "speaker.wave.2.fill"
        case .performance: return "cpu"
        case .network: return "network"
        }
    }

    static let width: CGFloat = 920
    static let height: CGFloat = 268
}

struct CentralView: View {
    let tab: CentralTab

    var body: some View {
        Group {
            switch tab {
            case .sound: SoundPanel()
            case .performance: PerformancePanel()
            case .network: NetworkPanel()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: CentralTab.height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tab.title)
    }
}

/// Cartão das telas de acesso rápido, igual ao dos widgets.
struct CentralCard<Content: View>: View {
    @ObservedObject private var settings = AppEnvironment.shared.settings
    var padding: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .cardBackground(settings.effectiveTheme)
            .clipShape(RoundedRectangle(cornerRadius: NotchSpacing.cardRadius, style: .continuous))
    }
}

struct OwnerIcon: View {
    let owner: ProcessOwner
    var size: CGFloat = 22

    var body: some View {
        Group {
            if let icon = owner.icon {
                Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .fill(Color.white.opacity(0.1))
                    .overlay(Image(systemName: owner.symbol).font(.system(size: size * 0.46, weight: .medium)).foregroundStyle(NotchColors.textSecondary))
                    .padding(1.5)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Barra de volume grossa, para arrastar em qualquer ponto. O risco marca os 100% quando dá para passar deles.
struct LevelSlider: View {
    var value: Double
    var maximum: Double = 1
    var tint: Color = .white
    var dimmed = false
    var height: CGFloat = 18
    var symbol: String? = nil
    var label: String
    var onChange: (Double) -> Void
    @State private var dragging = false
    @State private var hovering = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let fraction = CGFloat(max(0, min(1, value / maximum)))
            ZStack(alignment: .leading) {
                Color.white.opacity(hovering || dragging ? 0.17 : 0.11)
                Rectangle().fill(tint.opacity(dimmed ? 0.28 : 1)).frame(width: w * fraction)
                    .overlay(alignment: .trailing) {
                        Capsule().fill(.white.opacity(dimmed || fraction < 0.04 ? 0 : 0.9)).frame(width: 3, height: height * 0.5).padding(.trailing, 4)
                    }
                if maximum > 1 {
                    Rectangle().fill(value > 1.001 ? Color.black.opacity(0.35) : Color.white.opacity(0.35)).frame(width: 1.5)
                        .offset(x: w * CGFloat(1 / maximum) - 0.75)
                        .opacity(abs(value - 1) < 0.001 ? 0 : 1)
                }
                if let symbol {
                    Image(systemName: symbol).font(.system(size: height * 0.46, weight: .semibold)).foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace)).padding(.leading, 9)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: height * 0.38, style: .continuous))
            // Engorda de leve enquanto está na mão.
            .scaleEffect(x: 1, y: dragging && !MotionSettings.current.reduceMotion ? 1.14 : 1)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    if !dragging { dragging = true }
                    let next = max(0, min(1, Double(g.location.x / max(1, w)))) * maximum
                    tick(from: value, to: next)
                    onChange(next)
                }
                .onEnded { _ in dragging = false })
            .onHover { hovering = $0 }
            .animation(SpringPresets.button, value: dragging)
            .animation(.easeOut(duration: MotionTokens.hoverFeedback), value: hovering)
            .animation(dragging ? nil : .spring(response: 0.3, dampingFraction: 0.85), value: value)
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int((value * 100).rounded())) por cento")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(min(maximum, value + 0.05))
            case .decrement: onChange(max(0, value - 0.05))
            @unknown default: break
            }
        }
    }

    /// Um toque no trackpad ao chegar no zero, nos 100% e no fim.
    private func tick(from old: Double, to new: Double) {
        guard AppEnvironment.shared.settings.haptics else { return }
        for stop in [0, 1, maximum] where (old - stop) * (new - stop) <= 0 && old != stop && old != new {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            return
        }
    }
}

/// Texto curto quando ainda não há o que listar.
struct CentralNote: View {
    let text: String
    var mood = OrbeMood.idle
    var body: some View {
        VStack(spacing: 9) {
            OrbeBadge(mood: mood)
            Text(text).font(NotchFont.caption()).foregroundStyle(NotchColors.textSecondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Linhas que piscam de leve enquanto a primeira medida não chega.
struct CentralSkeleton: View {
    var body: some View {
        PhaseAnimator([0.05, 0.11]) { glow in
            VStack(spacing: 12) {
                ForEach(0..<6, id: \.self) { i in
                    HStack(spacing: 9) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).frame(width: 22, height: 22)
                        Capsule().frame(width: [120, 84, 140, 96, 110, 76][i], height: 9)
                        Spacer()
                        Capsule().frame(width: 52, height: 9)
                    }
                }
            }
            .foregroundStyle(Color.white.opacity(glow))
        } animation: { _ in .easeInOut(duration: 0.8) }
        .padding(.horizontal, 12).padding(.top, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement()
        .accessibilityLabel("Medindo")
    }
}

extension Double {
    var percentText: String { "\(Int((self * 100).rounded()))%" }
}
