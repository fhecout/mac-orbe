import SwiftUI

/// Relógio das cenas: acumula a fase quadro a quadro, então mudar a velocidade nunca dá um salto.
final class PhaseClock {
    private var last: Date?
    private var speed: Double?
    private(set) var phase = 0.0

    func advance(to date: Date, speed target: Double) -> Double {
        let dt = min(0.1, max(0, last.map { date.timeIntervalSince($0) } ?? 0))
        last = date
        let now = speed.map { $0 + (target - $0) * min(1, dt * 3) } ?? target
        speed = now
        phase += dt * now
        return phase
    }
}

/// Repete o desenho só enquanto o painel está à vista e a pessoa não pediu menos movimento.
private struct SceneTimeline<Content: View>: View {
    var active = true
    /// Cenas lentas usam menos quadros, para a própria tela não pesar no Mac.
    var fps = 60.0
    @ViewBuilder var content: (Date) -> Content
    @Environment(\.panelRevealed) private var revealed

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / fps, paused: !active || !revealed || MotionSettings.current.reduceMotion)) { content($0.date) }
    }
}

/// O Orbe na esteira: quanto mais o processador trabalha, mais ele corre.
struct OrbeTreadmill: View {
    let cpu: Double
    @State private var clock = PhaseClock()

    var body: some View {
        SceneTimeline { date in
            let load = max(0, min(1, cpu))
            let phase = clock.advance(to: date, speed: 1.3 + load * 6.5)
            let stride = sin(phase * .pi)
            ZStack(alignment: .bottom) {
                Canvas { ctx, size in
                    let belt = CGRect(x: 1, y: size.height - 9, width: size.width - 2, height: 8)
                    ctx.fill(Path(roundedRect: belt, cornerRadius: 4), with: .color(.white.opacity(0.13)))
                    ctx.clip(to: Path(roundedRect: belt, cornerRadius: 4))
                    let gap = 11.0, shift = (phase * gap).truncatingRemainder(dividingBy: gap)
                    var x = -shift
                    while x < size.width + gap {
                        var mark = Path()
                        mark.move(to: CGPoint(x: x + 3, y: belt.minY + 1.5))
                        mark.addLine(to: CGPoint(x: x, y: belt.maxY - 1.5))
                        ctx.stroke(mark, with: .color(.white.opacity(0.4)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        x += gap
                    }
                }
                let mood: OrbeMood = load >= 0.85 ? .hot : (load >= 0.5 ? .busy : .idle)
                OrbeFigure(width: 42, mood: mood, look: CGPoint(x: 1, y: 0.1), stride: stride, style: .chosen(mood))
                    .rotationEffect(.degrees(2 + load * 9), anchor: .bottom)
                    .offset(y: -8 - abs(stride) * (1.5 + load * 3.5))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A memória do Mac em blocos. Os ocupados têm a cor dos aplicativos que mais usam.
struct MemoryBlocks: View {
    let used: Double
    let totalGB: Double
    let groups: [ProcessUsageService.Group]
    @State private var shown = false
    @Environment(\.panelRevealed) private var revealed

    private var count: Int {
        let gb = Int(totalGB.rounded())
        return (8...32).contains(gb) ? gb : 16
    }

    var body: some View {
        let colors = palette
        let columns = count / 2
        Grid(horizontalSpacing: 3, verticalSpacing: 3) {
            ForEach(0..<2, id: \.self) { row in
                GridRow {
                    ForEach(0..<columns, id: \.self) { column in
                        // Preenche coluna por coluna, da esquerda para a direita.
                        let i = column * 2 + row
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(i < colors.count ? colors[i] : Color.white.opacity(0.08))
                            .scaleEffect(shown ? 1 : 0.4)
                            .opacity(shown ? 1 : 0)
                            .animation(MotionSettings.current.reduceMotion ? .easeOut(duration: 0.15)
                                : .spring(response: 0.34, dampingFraction: 0.66).delay(Double(column) * 0.022), value: shown)
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.35), value: colors)
        .onAppear { shown = revealed }
        .onChange(of: revealed) { _, now in shown = now }
        .accessibilityHidden(true)
    }

    private var palette: [Color] {
        let filled = Int((max(0, min(1, used)) * Double(count)).rounded())
        let sorted = groups.sorted { $0.memory > $1.memory }
        let total = sorted.reduce(0) { $0 + $1.memory }
        guard total > 0 else { return Array(repeating: NotchColors.purple, count: filled) }
        return (0..<filled).map { i in
            var target = (Double(i) + 0.5) / Double(filled) * total
            for g in sorted.prefix(6) {
                target -= g.memory
                if target <= 0 { return g.owner.color }
            }
            return Color.white.opacity(0.34)
        }
    }
}

/// O caminho entre o Mac e a internet. Os pontos verdes chegam, os laranja saem, e a quantidade
/// acompanha o uso de agora. No teste de ping, o Orbe joga uma bolinha e espera ela voltar.
struct NetworkFlow: View {
    let down: Double
    let up: Double
    let pinging: Bool
    @State private var clockDown = PhaseClock()
    @State private var clockUp = PhaseClock()
    @State private var ball = PhaseClock()

    /// Cresce com a ordem de grandeza: 1 KB/s já aparece e 10 MB/s ainda cabe.
    private static func strength(_ rate: Double) -> Double { rate < 100 ? 0 : max(0.12, min(1, log10(rate / 100) / 5)) }

    var body: some View {
        let d = Self.strength(down), u = Self.strength(up)
        SceneTimeline(active: d + u > 0 || pinging, fps: pinging ? 60 : 30) { date in
            let pd = clockDown.advance(to: date, speed: 0.16 + d * 0.6)
            let pu = clockUp.advance(to: date, speed: 0.16 + u * 0.6)
            let pb = ball.advance(to: date, speed: 1.9)
            // 0 no Orbe, 1 no globo, ida e volta.
            let t = 0.5 - 0.5 * cos(pb * .pi)
            HStack(spacing: 6) {
                OrbeFigure(width: 32, mood: .idle, look: pinging ? CGPoint(x: 0.4 + t * 0.6, y: -0.6 * sin(t * .pi)) : CGPoint(x: 0.8, y: 0), style: .chosen())
                    .offset(y: pinging ? -3 * max(0, 1 - t * 6) : 0)
                Canvas { ctx, size in
                    lane(ctx, size, bend: -9, color: NotchColors.orange, strength: pinging ? 0 : u, phase: pu, reversed: false)
                    lane(ctx, size, bend: 9, color: NotchColors.green, strength: pinging ? 0 : d, phase: pd, reversed: true)
                    if pinging {
                        for k in stride(from: 5, through: 0, by: -1) {
                            let tk = 0.5 - 0.5 * cos((pb - Double(k) * 0.035) * .pi)
                            let p = CGPoint(x: 6 + tk * (size.width - 12), y: size.height / 2 - sin(tk * .pi) * 13)
                            let r = 5.0 - Double(k) * 0.55
                            ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                                     with: .color(k == 0 ? .white : .white.opacity(0.3 - Double(k) * 0.045)))
                        }
                    }
                }
                Image(systemName: "globe.americas.fill").font(.system(size: 27)).foregroundStyle(NotchColors.blue)
                    .scaleEffect(pinging ? 1 + 0.12 * max(0, (t - 0.85) / 0.15) : 1)
            }
        }
        .frame(height: 40)
        .accessibilityHidden(true)
    }

    private func lane(_ ctx: GraphicsContext, _ size: CGSize, bend: CGFloat, color: Color, strength: Double, phase: Double, reversed: Bool) {
        func point(_ t: Double) -> CGPoint {
            CGPoint(x: 3 + t * (size.width - 6), y: size.height / 2 + bend * (0.35 + 0.65 * sin(t * .pi)))
        }
        var line = Path()
        line.move(to: point(0))
        for i in 1...24 { line.addLine(to: point(Double(i) / 24)) }
        ctx.stroke(line, with: .color(.white.opacity(0.13)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        guard strength > 0 else { return }
        let n = 1 + Int((strength * 8).rounded())
        for i in 0..<n {
            let raw = (phase + Double(i) / Double(n)).truncatingRemainder(dividingBy: 1)
            let t = reversed ? 1 - raw : raw
            // Nasce e some nas pontas em vez de piscar.
            let edge = min(1, min(raw, 1 - raw) * 8)
            let r = 2.0 + strength * 1.4
            let p = point(t)
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(color.opacity(edge)))
        }
    }
}

/// Cada um dos sinais do ping: quanto mais alta a barra, mais demorou. Vermelho é sinal perdido.
struct PingBars: View {
    let times: [Double?]
    @State private var shown = false

    var body: some View {
        let top = max(times.compactMap { $0 }.max() ?? 1, 30)
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(times.enumerated()), id: \.offset) { i, time in
                Capsule()
                    .fill(time == nil ? NotchColors.red : tint(time ?? 0))
                    .frame(width: 4, height: time.map { max(5, 24 * $0 / top) } ?? 5)
                    .scaleEffect(y: shown ? 1 : 0.05, anchor: .bottom)
                    .opacity(shown ? 1 : 0)
                    .animation(MotionSettings.current.reduceMotion ? .easeOut(duration: 0.15)
                        : .spring(response: 0.32, dampingFraction: 0.62).delay(Double(i) * 0.035), value: shown)
            }
        }
        .frame(height: 24, alignment: .bottom)
        .onAppear { shown = true }
        .accessibilityHidden(true)
    }

    private func tint(_ ms: Double) -> Color { ms < 50 ? NotchColors.green : (ms < 120 ? NotchColors.yellow : NotchColors.red) }
}

/// Anel que se completa no tempo máximo do teste de velocidade.
struct CountdownRing: View {
    let seconds: Double
    @State private var full = false

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.14), lineWidth: 3)
            Circle().trim(from: 0, to: full ? 1 : 0.02)
                .stroke(NotchColors.blue, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 24, height: 24)
        .onAppear { withAnimation(.linear(duration: seconds)) { full = true } }
        .accessibilityLabel("Medindo")
    }
}

/// O aparelho de som com as ondas saindo dele (ou chegando, no microfone). Quantas acendem segue o volume;
/// elas só se mexem quando há som tocando ou alguém usando o microfone.
struct SoundWaves: View {
    let symbol: String
    let level: Double
    let live: Bool
    let incoming: Bool
    let tint: Color
    @State private var clock = PhaseClock()

    var body: some View {
        SceneTimeline(active: live, fps: 30) { date in
            let phase = clock.advance(to: date, speed: 1.1)
            ZStack(alignment: .leading) {
                Canvas { ctx, size in
                    let c = CGPoint(x: 20, y: size.height / 2)
                    let lit = level <= 0.005 ? 0 : 1 + Int((level * 2.99).rounded(.down))
                    for i in 0..<3 {
                        let on = i < lit
                        var alpha = on ? 1.0 : 0.16
                        if live, on {
                            let shift = incoming ? phase + Double(i) / 3 : phase - Double(i) / 3
                            alpha = 0.4 + 0.6 * (0.5 + 0.5 * cos(shift * 2 * .pi))
                        }
                        var arc = Path()
                        arc.addArc(center: c, radius: 21 + CGFloat(i) * 7, startAngle: .degrees(-34), endAngle: .degrees(34), clockwise: false)
                        ctx.stroke(arc, with: .color((on ? tint : .white).opacity(alpha)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    }
                }
                Image(systemName: symbol).font(.system(size: 21, weight: .medium)).foregroundStyle(.white)
                    .frame(width: 36, height: 44)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .frame(width: 60, height: 44)
        .accessibilityHidden(true)
    }
}
