import SwiftUI
import AppKit
import AppIntents

/// Olhos que um visual ou um modo impõem. Sem nada, valem os do humor.
enum OrbeEyes: Equatable { case happy, shut, heavy, wired }

enum OrbeAccessory: Equatable { case none, phones, glasses, hoodie, hardHat, magnifier }

/// Selo no canto do Orbe que diz em que modo o Mac está.
enum OrbeSign: Equatable { case none, moon, work, heart, zzz }

/// Visuais que já vêm prontos.
enum OrbeLook: String, CaseIterable, Identifiable {
    case original, dj, dev, backend, devops, qa
    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "Original"
        case .dj: return "DJ"
        case .dev: return "Dev"
        case .backend: return "Backend"
        case .devops: return "DevOps"
        case .qa: return "QA"
        }
    }

    var color: Color {
        switch self {
        case .original: return Orbe.yellow
        case .dj: return Color(hex: 0xBF5AF2)
        case .dev: return Color(hex: 0x30D158)
        case .backend: return Color(hex: 0x5B6478)
        case .devops: return Color(hex: 0x4C9DFF)
        case .qa: return Color(hex: 0xFF7AA2)
        }
    }

    var accessory: OrbeAccessory {
        switch self {
        case .original: return .none
        case .dj: return .phones
        case .dev: return .glasses
        case .backend: return .hoodie
        case .devops: return .hardHat
        case .qa: return .magnifier
        }
    }
}

/// Modo em que o Orbe está: o foco do Mac, ou a soneca quando ninguém mexe no computador.
enum OrbeMode: String, CaseIterable, Identifiable {
    case none, dnd, work, personal, sleep
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Sem foco"
        case .dnd: return "Não perturbe"
        case .work: return "Trabalho"
        case .personal: return "Pessoal"
        case .sleep: return "Repouso"
        }
    }
}

/// Cores que o usuário pode escolher no lugar da cor do visual. Zero = a do visual.
enum OrbePalette {
    static let choices: [(name: String, hex: Int)] = [
        ("Amarelo", 0xFFC429), ("Rosa", 0xFF5470), ("Azul", 0x4C9DFF),
        ("Verde", 0x30D158), ("Roxo", 0xBF5AF2), ("Branco", 0xF2F2F4),
    ]
}

/// Tudo o que muda no desenho do Orbe conforme o visual e o modo.
struct OrbeStyle {
    /// O visual escolhido, sem o modo do momento: para as cenas em que o Orbe está fazendo alguma coisa.
    static func chosen(_ mood: OrbeMood = .idle) -> OrbeStyle {
        let settings = AppEnvironment.shared.settings
        return OrbeStyle(look: settings.orbeLook, colorHex: settings.orbeColor, mode: .none, mood: mood)
    }

    var color: Color
    var eyes: OrbeEyes?
    var accessory: OrbeAccessory
    var sign: OrbeSign = .none
    var coffee = false

    init(look: OrbeLook, colorHex: Int, mode: OrbeMode, mood: OrbeMood) {
        color = colorHex == 0 ? look.color : Color(hex: UInt32(colorHex))
        accessory = look.accessory
        // O sorriso do DJ só vale parado, para não esconder o humor (ocupado, sono, calor).
        eyes = look == .dj && mood == .idle ? .happy : nil
        switch mode {
        case .none: break
        case .dnd:
            eyes = look == .dev ? .heavy : .shut
            sign = .moon
        case .work:
            sign = .work
            if look == .backend { coffee = true }
            if look == .dev {
                eyes = .wired
                coffee = true
            }
        case .personal:
            eyes = .happy
            sign = .heart
        case .sleep:
            color = Color(hex: 0x4C9DFF)
            accessory = .none
            eyes = .shut
            sign = .zzz
        }
    }
}

/// O Orbe com o visual escolhido e o modo atual. Usado no canto do painel e no notch fechado.
struct StyledOrbe: View {
    var width: CGFloat
    var mood: OrbeMood = .idle
    var lookAt: CGPoint = .zero
    var blinking = false
    var stretch: CGFloat = 0
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @ObservedObject private var state = OrbeState.shared

    var body: some View {
        OrbeFigure(width: width, mood: mood, look: lookAt, blinking: blinking, stretch: stretch,
                   style: OrbeStyle(look: settings.orbeLook, colorHex: settings.orbeColor, mode: state.mode, mood: mood))
    }
}

/// Acessório, café e selo, desenhados por cima do corpo. As medidas são em centésimos da largura do Orbe.
struct OrbeExtrasLayer: View {
    let style: OrbeStyle
    let u: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            switch style.accessory {
            case .none: EmptyView()
            case .phones: phones
            case .glasses: glasses
            case .hoodie: hoodie
            case .hardHat: hardHat
            case .magnifier: magnifier
            }
            if style.coffee {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 34 * u, weight: .bold))
                    .foregroundStyle(Color(hex: 0xF5F1E8))
                    .position(x: 88 * u, y: 72 * u)
            }
            sign
        }
        .frame(width: 100 * u, height: 82 * u)
        .allowsHitTesting(false)
    }

    private var phones: some View {
        ZStack(alignment: .topLeading) {
            Path { p in
                p.move(to: CGPoint(x: 2 * u, y: 34 * u))
                p.addCurve(to: CGPoint(x: 98 * u, y: 34 * u), control1: CGPoint(x: -4 * u, y: -24 * u), control2: CGPoint(x: 104 * u, y: -24 * u))
            }
            .stroke(Color(hex: 0xD8D8DC), lineWidth: 6 * u)
            Capsule().fill(.white).frame(width: 16 * u, height: 30 * u).position(x: -1 * u, y: 39 * u)
            Capsule().fill(.white).frame(width: 16 * u, height: 30 * u).position(x: 101 * u, y: 39 * u)
        }
    }

    private var glasses: some View {
        Path { p in
            let corner = CGSize(width: 10 * u, height: 10 * u)
            p.addRoundedRect(in: CGRect(x: 8 * u, y: 22 * u, width: 40 * u, height: 32 * u), cornerSize: corner)
            p.addRoundedRect(in: CGRect(x: 52 * u, y: 22 * u, width: 40 * u, height: 32 * u), cornerSize: corner)
            p.move(to: CGPoint(x: 48 * u, y: 34 * u))
            p.addLine(to: CGPoint(x: 52 * u, y: 34 * u))
        }
        .stroke(Color(hex: 0x141414), lineWidth: 3.5 * u)
    }

    /// Capuz com cordões e um terminal no peito.
    private var hoodie: some View {
        ZStack(alignment: .topLeading) {
            Path { p in
                p.move(to: CGPoint(x: 0, y: 15 * u))
                p.addQuadCurve(to: CGPoint(x: 15 * u, y: 0), control: .zero)
                p.addLine(to: CGPoint(x: 85 * u, y: 0))
                p.addQuadCurve(to: CGPoint(x: 100 * u, y: 15 * u), control: CGPoint(x: 100 * u, y: 0))
                p.addLine(to: CGPoint(x: 100 * u, y: 46 * u))
                p.addCurve(to: CGPoint(x: 50 * u, y: 9 * u), control1: CGPoint(x: 96 * u, y: 18 * u), control2: CGPoint(x: 78 * u, y: 9 * u))
                p.addCurve(to: CGPoint(x: 0, y: 46 * u), control1: CGPoint(x: 22 * u, y: 9 * u), control2: CGPoint(x: 4 * u, y: 18 * u))
                p.closeSubpath()
            }
            .fill(Color(hex: 0x2B3040))
            Path { p in
                for x in [40.0, 60.0] {
                    p.move(to: CGPoint(x: x * u, y: 56 * u))
                    p.addLine(to: CGPoint(x: x * u, y: 68 * u))
                }
            }
            .stroke(Color(hex: 0xC9CED8), style: StrokeStyle(lineWidth: 2.5 * u, lineCap: .round))
            Text(">_ api")
                .font(.system(size: 10 * u, weight: .bold, design: .monospaced))
                .foregroundStyle(Color(hex: 0x30D158))
                .frame(width: 38 * u, height: 14 * u)
                .background(RoundedRectangle(cornerRadius: 4 * u).fill(Color(hex: 0x111318)))
                .position(x: 50 * u, y: 73 * u)
        }
    }

    /// Capacete de obra e o símbolo do infinito, do ciclo de DevOps.
    private var hardHat: some View {
        ZStack(alignment: .topLeading) {
            Path { p in
                p.move(to: CGPoint(x: 16 * u, y: 17 * u))
                p.addCurve(to: CGPoint(x: 84 * u, y: 17 * u), control1: CGPoint(x: 16 * u, y: -18 * u), control2: CGPoint(x: 84 * u, y: -18 * u))
                p.closeSubpath()
            }
            .fill(Color(hex: 0xFF9F0A))
            RoundedRectangle(cornerRadius: 3.5 * u).fill(Color(hex: 0xE8860A))
                .frame(width: 86 * u, height: 7 * u).position(x: 50 * u, y: 16.5 * u)
            RoundedRectangle(cornerRadius: 4 * u).fill(Color(hex: 0xFFB84D))
                .frame(width: 12 * u, height: 25 * u).position(x: 50 * u, y: 2.5 * u)
            Image(systemName: "infinity")
                .font(.system(size: 30 * u, weight: .bold))
                .foregroundStyle(.white)
                .position(x: 50 * u, y: 68 * u)
        }
    }

    /// Lupa sobre o olho direito e um bug que ele achou.
    private var magnifier: some View {
        let dark = Color(hex: 0x20242E)
        return ZStack(alignment: .topLeading) {
            Circle().fill(Color(hex: 0x9FD8FF).opacity(0.22))
                .overlay(Circle().stroke(dark, lineWidth: 5 * u))
                .frame(width: 44 * u, height: 44 * u).position(x: 71.5 * u, y: 38 * u)
            Path { p in
                p.move(to: CGPoint(x: 87 * u, y: 54 * u))
                p.addLine(to: CGPoint(x: 106 * u, y: 73 * u))
            }
            .stroke(dark, style: StrokeStyle(lineWidth: 8 * u, lineCap: .round))
            Image(systemName: "ladybug.fill")
                .font(.system(size: 18 * u, weight: .bold))
                .foregroundStyle(dark)
                .position(x: 22 * u, y: 66 * u)
        }
    }

    @ViewBuilder private var sign: some View {
        switch style.sign {
        case .none: EmptyView()
        case .moon: badge("moon.fill", Color(hex: 0x5E5CE6))
        case .work: badge("briefcase.fill", Color(hex: 0x8A5A2B))
        case .heart: badge("heart.fill", Color(hex: 0xFF375F))
        case .zzz:
            Text("zz").font(.system(size: 30 * u, weight: .heavy, design: .rounded))
                .foregroundStyle(Color(hex: 0x8FC0FF)).position(x: 92 * u, y: 0)
        }
    }

    private func badge(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15 * u, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 28 * u, height: 28 * u)
            .background(Circle().fill(color))
            .position(x: 94 * u, y: 0)
    }
}

// MARK: - Foco do macOS

/// Modos que podem ser ligados a um foco nos Ajustes do Sistema.
enum OrbeFocusMode: String, AppEnum {
    case dnd, work, personal

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Modo do Orbe"
    static var caseDisplayRepresentations: [OrbeFocusMode: DisplayRepresentation] = [
        .dnd: "Não perturbe", .work: "Trabalho", .personal: "Pessoal",
    ]

    var mode: OrbeMode {
        switch self {
        case .dnd: return .dnd
        case .work: return .work
        case .personal: return .personal
        }
    }
}

/// Filtro de foco: o macOS não conta aos apps qual foco está ligado, então a pessoa diz, em cada foco, como o Orbe fica.
/// Quando o foco termina, o sistema chama de novo sem modo.
struct OrbeFocusFilter: SetFocusFilterIntent {
    static var title: LocalizedStringResource = "Modo do Orbe"
    static var description: IntentDescription? = IntentDescription("Muda o jeito do Orbe enquanto este foco está ligado.")

    @Parameter(title: "Modo")
    var mode: OrbeFocusMode?

    var displayRepresentation: DisplayRepresentation {
        switch mode {
        case .dnd: return DisplayRepresentation(title: "Não perturbe")
        case .work: return DisplayRepresentation(title: "Trabalho")
        case .personal: return DisplayRepresentation(title: "Pessoal")
        case nil: return DisplayRepresentation(title: "Sem modo")
        }
    }

    func perform() async throws -> some IntentResult {
        let chosen = mode?.mode ?? .none
        await MainActor.run { OrbeState.shared.focus = chosen }
        return .result()
    }
}
