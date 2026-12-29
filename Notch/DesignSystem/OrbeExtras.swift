import SwiftUI
import AppIntents

/// O que está acontecendo com o Orbe além do humor de base: comemoração rápida, sono e calor.
final class OrbeState: ObservableObject {
    static let shared = OrbeState()
    @Published private(set) var cheering = false
    /// Só para testes: força um humor, para conferir o desenho.
    @Published var forced: OrbeMood?
    private var work: DispatchWorkItem?

    /// Foco escolhido pelo filtro de foco do macOS.
    @Published var focus: OrbeMode = .none
    /// Ninguém mexe no teclado nem no mouse há um tempo.
    @Published private(set) var asleep = false
    private var idleTimer: Timer?
    private static let idleLimit: TimeInterval = 120

    var mode: OrbeMode { asleep ? .sleep : focus }

    func start() {
        // O filtro de um foco que já estava ligado quando o app abriu.
        Task { @MainActor in
            if let filter = try? await OrbeFocusFilter.current { focus = filter.mode?.mode ?? .none }
        }
        idleTimer?.invalidate()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, let any = CGEventType(rawValue: ~0) else { return }
            // Só o tempo desde o último evento: não lê teclas e não pede permissão.
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
            let now = idle >= Self.idleLimit
            if now != self.asleep { self.asleep = now }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
    }

    /// Comemora por alguns segundos (download terminou, arquivo pronto, copo de água).
    func cheer(for seconds: TimeInterval = 6) {
        work?.cancel()
        cheering = true
        let w = DispatchWorkItem { [weak self] in self?.cheering = false }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }
}

/// Objeto que o Orbe segura num aviso.
enum OrbeProp { case none, cup, coffee }

/// Copo de água. Desenho original do projeto.
struct CupView: View {
    var size: CGFloat = 14
    var coffee = false

    private struct Glass: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - r.width * 0.16, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + r.width * 0.16, y: r.maxY))
            p.closeSubpath()
            return p
        }
    }

    var body: some View {
        let fill = coffee ? Color(hex: 0x8A5A3B) : Color(hex: 0x4FC3F7)
        ZStack(alignment: .bottom) {
            Glass().fill(Color.white.opacity(0.18))
            Glass().fill(fill).frame(height: size * 0.62)
                .mask(alignment: .bottom) { Glass().frame(height: size) }
            Glass().stroke(Color.white, style: StrokeStyle(lineWidth: max(1, size * 0.09), lineJoin: .round))
        }
        .frame(width: size * 0.82, height: size)
    }
}

/// Orbe usado nos avisos: dá um pulinho ao aparecer e pode segurar um copo.
struct OrbeBadge: View {
    var mood: OrbeMood = .happy
    var prop: OrbeProp = .none
    @State private var up = false
    @State private var blinking = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            OrbeFigure(width: 30, mood: mood, blinking: blinking)
                .offset(y: up ? -4 : 0)
            if prop != .none {
                CupView(size: 15, coffee: prop == .coffee)
                    .rotationEffect(.degrees(up ? -14 : 0), anchor: .bottom)
                    .offset(x: 6, y: 1)
            }
        }
        .frame(width: 38, height: 36)
        .task {
            guard !AppEnvironment.shared.settings.shouldReduceMotion else { return }
            for _ in 0..<2 {
                withAnimation(.spring(response: 0.2, dampingFraction: 0.55)) { up = true }
                try? await Task.sleep(for: .seconds(0.28))
                withAnimation(.spring(response: 0.3, dampingFraction: 0.45)) { up = false }
                try? await Task.sleep(for: .seconds(0.42))
            }
            withAnimation(.easeIn(duration: 0.07)) { blinking = true }
            try? await Task.sleep(for: .seconds(0.11))
            withAnimation(.easeOut(duration: 0.12)) { blinking = false }
        }
        .accessibilityHidden(true)
    }
}
