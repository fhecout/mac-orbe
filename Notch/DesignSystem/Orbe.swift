import SwiftUI

/// Jeito do Orbe naquele momento.
enum OrbeMood: Equatable {
    case idle, happy, busy, dancing
    /// Bateria fraca: olhos pesados e um "z".
    case sleepy
    /// Mac pesado: uma gota de suor.
    case hot
}

/// Corpo do Orbe: o próprio recorte da câmera, de topo reto e base redonda. Desenho original do projeto.
struct OrbeBody: Shape {
    func path(in r: CGRect) -> Path {
        let top = r.width * 0.15, bottom = min(r.width * 0.44, r.height * 0.62)
        return Path(roundedRect: r, cornerRadii: .init(topLeading: top, bottomLeading: bottom, bottomTrailing: bottom, topTrailing: top), style: .continuous)
    }
}

/// O bonequinho. Só desenha; quem decide o humor e o olhar é quem usa.
struct OrbeFigure: View {
    var width: CGFloat = 26
    var color: Color = Orbe.yellow
    var mood: OrbeMood = .idle
    /// Direção do olhar, de -1 a 1 em cada eixo.
    var look: CGPoint = .zero
    var blinking = false
    /// Quanto ele está sendo esticado para baixo (0 a 1).
    var stretch: CGFloat = 0
    /// Passada: de -1 a 1, levanta um pé e depois o outro.
    var stride: CGFloat = 0
    /// Visual e modo. Sem isso, é o Orbe amarelo de sempre.
    var style: OrbeStyle? = nil

    var body: some View {
        let color = style?.color ?? self.color
        let u = width / 100
        let height = (82 + 34 * stretch) * u
        VStack(spacing: -4 * u) {
            ZStack(alignment: .top) {
                OrbeBody().fill(color)
                HStack(spacing: 7 * u) { eye(u); eye(u) }
                    .offset(x: look.x * 5 * u, y: 20 * u + look.y * 4 * u)
            }
            .frame(width: width * (1 - 0.1 * stretch), height: height)
            .overlay(alignment: .top) {
                if let style { OrbeExtrasLayer(style: style, u: u) }
            }
            .overlay(alignment: .topTrailing) {
                if style?.sign ?? .none != .none {
                    EmptyView()
                } else if mood == .sleepy {
                    Text("z").font(.system(size: 34 * u, weight: .heavy, design: .rounded)).foregroundStyle(Color.white.opacity(0.85))
                        .offset(x: 26 * u, y: -14 * u)
                } else if mood == .hot {
                    Image(systemName: "drop.fill").font(.system(size: 26 * u, weight: .bold)).foregroundStyle(Color(hex: 0x6FD3FF))
                        .offset(x: 20 * u, y: 4 * u)
                }
            }
            HStack(spacing: 14 * u) {
                Capsule().fill(color).frame(width: 18 * u, height: 15 * u).offset(x: stride * 6 * u, y: -max(0, stride) * 7 * u)
                Capsule().fill(color).frame(width: 18 * u, height: 15 * u).offset(x: -stride * 6 * u, y: -max(0, -stride) * 7 * u)
            }
        }
        .frame(width: width, height: 93 * u, alignment: .top)
    }

    @ViewBuilder private func eye(_ u: CGFloat) -> some View {
        let s = 36 * u
        let forced = style?.eyes
        ZStack {
            if forced == .shut {
                Path { p in
                    p.addArc(center: CGPoint(x: s / 2, y: s * 0.3), radius: s * 0.36, startAngle: .degrees(30), endAngle: .degrees(150), clockwise: false)
                }
                .stroke(Color.black, style: StrokeStyle(lineWidth: s * 0.18, lineCap: .round))
            } else if forced == .wired {
                Circle().fill(.white)
                Circle().fill(.black).frame(width: s * 0.28, height: s * 0.28)
            } else if (forced == .happy || mood == .happy) && !blinking {
                Path { p in
                    p.addArc(center: CGPoint(x: s / 2, y: s * 0.68), radius: s * 0.36, startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false)
                }
                .stroke(Color.black, style: StrokeStyle(lineWidth: s * 0.2, lineCap: .round))
            } else {
                Circle().fill(.white)
                Circle().fill(.black).frame(width: s * 0.52, height: s * 0.52)
                    .offset(x: look.x * s * 0.2, y: look.y * s * 0.2)
            }
        }
        .frame(width: s, height: s)
        .scaleEffect(x: 1, y: forced == .shut ? 1 : (blinking ? 0.1 : (forced == .heavy ? 0.45 : (forced != nil ? 1 : (mood == .busy ? 0.62 : (mood == .sleepy ? 0.36 : 1))))))
    }
}

enum Orbe {
    static let yellow = Color(red: 1, green: 0.77, blue: 0.16)
    static let repository = URL(string: "https://github.com/fhecout/mac-orbe")!
}

/// Orbe no canto do painel: pisca, acompanha o cursor, dança com a música, comemora quando um agente termina e
/// se estica quando você puxa a barra. Parado e sem temporizador enquanto o painel está fechado.
struct OrbeCorner: View {
    @ObservedObject private var manager = AppEnvironment.shared.manager
    @ObservedObject private var music = AppEnvironment.shared.music
    @ObservedObject private var agents = AppEnvironment.shared.agents
    @ObservedObject private var system = AppEnvironment.shared.system
    @ObservedObject private var orbe = OrbeState.shared
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @Environment(\.panelRevealed) private var revealed
    @State private var blinking = false
    @State private var hop = false
    @State private var beat = false
    @State private var sampling = false
    @ObservedObject private var rhythm = AppEnvironment.shared.rhythm
    /// Pulo da batida, giro comemorativo e contagem de batidas da dança.
    @State private var bounce = false
    @State private var spin = 0.0
    @State private var steps = 0

    /// Agitação usada na dança: a da música quando o Orbe está ouvindo; senão, um meio-termo.
    private var energy: Double { rhythm.listening && !rhythm.silent ? rhythm.energy : 0.45 }
    private var style: (tilt: Double, hop: CGFloat, squash: CGFloat) {
        switch energy {
        case ..<0.3: return (4, 0, 0)
        case ..<0.6: return (8, 3, 0.05)
        default: return (13, 6, 0.12)
        }
    }

    /// Um passo de dança: balança para o outro lado e, se a música pede, pula e estica.
    private func step(every interval: Double) {
        let s = style
        steps += 1
        withAnimation(.easeInOut(duration: min(0.9, max(0.18, interval * 0.85)))) { beat.toggle() }
        if s.hop > 0 {
            withAnimation(.spring(response: 0.14, dampingFraction: 0.55)) { bounce = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.5)) { bounce = false }
            }
        }
        // Música bem agitada: uma pirueta a cada 16 batidas.
        if energy >= 0.6, steps % 16 == 0 {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) { spin += 360 }
        }
    }

    private var mood: OrbeMood {
        if let forced = orbe.forced { return forced }
        if hop || orbe.cheering { return .happy }
        // Com a dança no ritmo ligada, música tocando ganha de "ocupado".
        if settings.danceToMusic, music.now?.isPlaying == true { return .dancing }
        if let s = agents.sessions.max(by: { $0.updated < $1.updated }) {
            if s.status == .done, Date().timeIntervalSince(s.updated) < 90 { return .happy }
            if s.status.isActive { return .busy }
        }
        if settings.orbeMoods {
            if system.metrics.cpu >= 0.85 { return .hot }
            let b = system.battery
            if b.hasBattery, !b.isPluggedIn, b.level <= 0.2 { return .sleepy }
        }
        return music.now?.isPlaying == true ? .dancing : .idle
    }

    private var tip: String {
        switch mood {
        case .hot: return "Ufa, o Mac está pesado: processador em \(Int(system.metrics.cpu * 100))%"
        case .sleepy: return "Que sono. A bateria está em \(Int(system.battery.level * 100))%"
        default: return "Oi, eu sou o Orbe"
        }
    }

    /// O uso do processador só é medido enquanto o painel está aberto.
    private func sample(_ on: Bool) {
        guard on != sampling else { return }
        sampling = on
        if on { system.beginViewing() } else { system.endViewing() }
    }

    var body: some View {
        let still = manager.motion.reduceMotion
        let dancing = mood == .dancing && revealed && !still
        Button {
            jump()
            AppEnvironment.shared.showWelcome()
        } label: {
            OrbeGaze(glow: manager.glow, mood: mood, blinking: blinking,
                     stretch: min(1, max(0, manager.pull / 90)), still: still)
                .scaleEffect(x: dancing && bounce ? 1 - style.squash * 0.6 : 1, y: dancing && bounce ? 1 + style.squash : 1, anchor: .bottom)
                .rotationEffect(.degrees(spin))
                .rotationEffect(.degrees(dancing ? (beat ? style.tilt : -style.tilt) : 0), anchor: .bottom)
                .offset(y: hop ? -5 : (dancing && bounce ? -style.hop : 0))
                .frame(width: 34, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tip)
        .accessibilityLabel("Orbe, sobre o Mac Orbe")
        .onChange(of: revealed, initial: true) { _, now in sample(now && settings.orbeMoods) }
        .onDisappear { sample(false) }
        .onChange(of: orbe.cheering) { _, now in if now, revealed { jump() } }
        .task(id: revealed) {
            guard revealed, !still else { return }
            try? await Task.sleep(for: .seconds(0.35))
            guard !Task.isCancelled else { return }
            jump()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 2.2...4.8)))
                guard !Task.isCancelled else { break }
                withAnimation(.easeIn(duration: 0.07)) { blinking = true }
                try? await Task.sleep(for: .seconds(0.11))
                withAnimation(.easeOut(duration: 0.12)) { blinking = false }
            }
            blinking = false
        }
        .task(id: dancing) {
            rhythm.setActive(dancing, player: music.now?.player)
            while dancing, !Task.isCancelled {
                let hearing = rhythm.listening && !rhythm.silent
                // Com batidas de verdade chegando, quem marca o passo é a música (ver onChange abaixo).
                if hearing, rhythm.bpm > 40 {
                    try? await Task.sleep(for: .seconds(0.5))
                    continue
                }
                let interval = hearing ? 1.1 : 0.5
                step(every: interval)
                try? await Task.sleep(for: .seconds(interval))
            }
        }
        .onChange(of: rhythm.beat) {
            if dancing, rhythm.bpm > 40 { step(every: 60 / rhythm.bpm) }
        }
        .onDisappear { rhythm.setActive(false, player: nil) }
    }

    private func jump() {
        guard !manager.motion.reduceMotion else { return }
        withAnimation(.spring(response: 0.2, dampingFraction: 0.6)) { hop = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.45)) { hop = false }
        }
    }
}

/// Separado para que mover o mouse redesenhe só os olhos.
private struct OrbeGaze: View {
    @ObservedObject var glow: PointerGlow
    let mood: OrbeMood
    let blinking: Bool
    let stretch: CGFloat
    let still: Bool

    var body: some View {
        GeometryReader { geo in
            let f = geo.frame(in: .global)
            StyledOrbe(width: 25, mood: mood, lookAt: still ? .zero : direction(from: CGPoint(x: f.midX, y: f.midY)),
                       blinking: blinking, stretch: stretch)
                .animation(.easeOut(duration: 0.18), value: glow.point)
        }
        .frame(width: 25, height: 24)
    }

    private func direction(from c: CGPoint) -> CGPoint {
        guard let p = glow.point else { return .zero }
        let dx = p.x - c.x, dy = p.y - c.y, d = max(1, hypot(dx, dy)), k = min(1, d / 60)
        return CGPoint(x: dx / d * k, y: dy / d * k)
    }
}

/// Boas-vindas: aparece uma vez, no primeiro uso, e sempre que alguém clica no Orbe.
struct WelcomeView: View {
    var onStart: () -> Void
    @State private var arrived = false
    @State private var blinking = false
    @State private var look = CGPoint.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                Orbe.yellow
                // Ele vem pendurado no recorte da câmera.
                OrbeFigure(width: 150, color: .black, look: look, blinking: blinking)
                    .offset(y: arrived ? 46 : -170)
            }
            .frame(height: 220)
            .clipped()
            VStack(alignment: .leading, spacing: 10) {
                Text("Oi, eu sou o Orbe.").font(.system(size: 26, weight: .bold))
                Text("Eu moro no recorte da câmera do seu Mac. Leve o cursor até o topo da tela e eu abro para você.")
                Text("O meu código é aberto. Mude o que quiser, melhore o que faltar e me mostre como ficou.")
                Spacer(minLength: 0)
                HStack {
                    Button("Ver o código") { NSWorkspace.shared.open(Orbe.repository) }
                    Spacer()
                    Button("Começar", action: onStart).keyboardShortcut(.defaultAction)
                }
                .controlSize(.large)
            }
            .font(.system(size: 14))
            .fixedSize(horizontal: false, vertical: false)
            .padding(24)
        }
        .frame(width: 440, height: 440)
        .task {
            if reduceMotion { arrived = true; return }
            try? await Task.sleep(for: .seconds(0.25))
            withAnimation(.spring(response: 0.55, dampingFraction: 0.58)) { arrived = true }
            let looks = [CGPoint(x: -1, y: 0.2), CGPoint(x: 1, y: 0.2), CGPoint(x: 0, y: 1), .zero]
            var i = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.1))
                withAnimation(.easeInOut(duration: 0.2)) { look = looks[i % looks.count] }
                i += 1
                if i % 3 == 0 {
                    withAnimation(.easeIn(duration: 0.07)) { blinking = true }
                    try? await Task.sleep(for: .seconds(0.11))
                    withAnimation(.easeOut(duration: 0.12)) { blinking = false }
                }
            }
        }
    }
}
