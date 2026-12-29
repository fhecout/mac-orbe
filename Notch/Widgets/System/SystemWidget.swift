import SwiftUI

struct SystemWidget: View {
    let size: WidgetSize
    @ObservedObject private var system = AppEnvironment.shared.system
    @ObservedObject private var settings = AppEnvironment.shared.settings

    var body: some View {
        Group {
            switch size {
            case .compact:
                gauge("Bateria", symbol: system.batterySymbol, value: system.battery.level,
                      text: percent(system.battery.level), tint: system.batteryTint, big: true)
            case .small:
                VStack(spacing: 8) {
                    row("Bateria", system.batterySymbol, system.battery.level, percent(system.battery.level), system.batteryTint)
                    row("CPU", "cpu", system.metrics.cpu, percent(system.metrics.cpu), NotchColors.blue)
                    row("Memória", "memorychip", system.metrics.memory, percent(system.metrics.memory), NotchColors.purple)
                }
            case .medium:
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        gauge("Bateria", symbol: system.batterySymbol, value: system.battery.level, text: percent(system.battery.level), tint: system.batteryTint)
                        gauge("CPU", symbol: "cpu", value: system.metrics.cpu, text: percent(system.metrics.cpu), tint: NotchColors.blue)
                        gauge("Memória", symbol: "memorychip", value: system.metrics.memory, text: percent(system.metrics.memory), tint: NotchColors.purple)
                    }
                    footer
                }
            default:
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            gauge("Bateria", symbol: system.batterySymbol, value: system.battery.level, text: percent(system.battery.level), tint: system.batteryTint)
                            gauge("CPU", symbol: "cpu", value: system.metrics.cpu, text: percent(system.metrics.cpu), tint: NotchColors.blue)
                            gauge("Memória", symbol: "memorychip", value: system.metrics.memory, text: percent(system.metrics.memory), tint: NotchColors.purple)
                        }
                        footer
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Sparkline(values: system.metrics.cpuHistory, tint: NotchColors.blue).frame(height: 30)
                        detail("internaldrive", String(format: "%.0f GB livres de %.0f", system.metrics.diskFreeGB, system.metrics.diskTotalGB))
                        detail("speaker.wave.2", system.metrics.audioDevice + (system.metrics.volume.map { " · \(Int($0 * 100))%" } ?? ""))
                        if let t = system.batteryTimeText { detail("clock", t) }
                        if system.battery.lowPowerMode { detail("leaf", "Modo Pouca Energia") }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { AppEnvironment.shared.manager.showCentral(.performance) }
        .help("Ver o que está usando o processador e a memória")
        .accessibilityAddTraits(.isButton)
        .onAppear { system.beginViewing() }
        .onDisappear { system.endViewing() }
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }

    private var footer: some View {
        HStack(spacing: 8) {
            Label(SystemService.rate(system.metrics.netDown), systemImage: "arrow.down")
            Label(SystemService.rate(system.metrics.netUp), systemImage: "arrow.up")
            Spacer(minLength: 0)
        }
        .font(NotchFont.digits(9, weight: .medium))
        .foregroundStyle(NotchColors.textSecondary)
        .labelStyle(.titleAndIcon)
        .lineLimit(1)
    }

    private func detail(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 9, weight: .medium)).frame(width: 12)
            Text(text).font(NotchFont.micro()).lineLimit(1)
        }
        .foregroundStyle(NotchColors.textSecondary)
    }

    /// Medidor no formato escolhido nas configurações: circular, barra ou texto.
    @ViewBuilder
    private func gauge(_ title: String, symbol: String, value: Double, text: String, tint: Color, big: Bool = false) -> some View {
        VStack(spacing: 4) {
            switch settings.gaugeStyle {
            case .ring:
                ZStack {
                    RingGauge(progress: value, tint: tint, lineWidth: big ? 4 : 3.5)
                    Image(systemName: symbol).font(.system(size: big ? 15 : 12, weight: .medium)).foregroundStyle(tint)
                }
                .frame(width: big ? 50 : 42, height: big ? 50 : 42)
            case .bar:
                Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(tint).frame(height: 24)
                BarGauge(progress: value, tint: tint).padding(.horizontal, 4)
            case .text:
                Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(tint).frame(height: 20)
            }
            Text(text)
                .font(NotchFont.digits(settings.gaugeStyle == .text ? 17 : 11))
                .foregroundStyle(.white)
                .contentTransition(.numericText())
            Text(title).font(NotchFont.micro()).foregroundStyle(NotchColors.textTertiary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.3), value: text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(text)")
    }

    private func row(_ title: String, _ symbol: String, _ value: Double, _ text: String, _ tint: Color) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 10, weight: .medium)).foregroundStyle(tint).frame(width: 16)
                Text(title).font(NotchFont.micro()).foregroundStyle(NotchColors.textSecondary)
                Spacer(minLength: 0)
                Text(text).font(NotchFont.digits(10)).foregroundStyle(.white).contentTransition(.numericText())
            }
            if settings.gaugeStyle != .text { BarGauge(progress: value, tint: tint, height: 3) }
        }
    }
}

/// Gráfico compacto de linha.
struct Sparkline: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            if values.count > 1 {
                let step = geo.size.width / CGFloat(max(1, values.count - 1))
                let points = values.enumerated().map { i, v in
                    CGPoint(x: CGFloat(i) * step, y: geo.size.height * (1 - CGFloat(max(0.02, min(1, v)))))
                }
                ZStack {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: geo.size.height))
                        points.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: points.last!.x, y: geo.size.height))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0)], startPoint: .top, endPoint: .bottom))
                    Path { p in
                        p.move(to: points[0])
                        points.dropFirst().forEach { p.addLine(to: $0) }
                    }
                    .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            } else {
                Capsule().fill(Color.white.opacity(0.08)).frame(height: 2).frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .accessibilityLabel("Histórico de uso da CPU")
    }
}
