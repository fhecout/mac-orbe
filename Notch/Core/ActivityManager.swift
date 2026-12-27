import SwiftUI
import AppKit

/// Aviso rápido: o notch abre por alguns segundos e volta ao estado anterior.
struct TemporaryActivity: Identifiable {
    let id = UUID()
    var symbol: String
    var tint: Color = .white
    var title: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var secondaryTitle: String? = nil
    var secondaryAction: (() -> Void)? = nil
    var duration: TimeInterval = 4
    /// Ícone do aplicativo de origem; quando existe, o símbolo vira um selo pequeno sobre ele.
    var icon: NSImage? = nil
    /// Desenho próprio no lugar do ícone (por exemplo, o Orbe segurando um copo).
    var art: AnyView? = nil
}

/// Atividade contínua mostrada nas laterais do notch fechado.
struct LiveActivity: Identifiable {
    let id: String
    var priority: Int
    var leading: AnyView
    var trailing: AnyView
    /// Widget para abrir ao clicar.
    var kind: WidgetKind
}

/// Registro central das atividades. Os serviços publicam aqui; o NotchManager decide o que mostrar,
/// para que uma atividade nunca atropele outra (por exemplo, a música não fecha a bandeja).
final class ActivityManager: ObservableObject {
    @Published private(set) var live: [LiveActivity] = []
    var onTemporary: ((TemporaryActivity) -> Void)?

    var primary: LiveActivity? { live.first }

    func setLive(_ activity: LiveActivity) {
        var list = live.filter { $0.id != activity.id }
        list.append(activity)
        list.sort { $0.priority > $1.priority }
        live = list
    }

    func removeLive(_ id: String) {
        guard live.contains(where: { $0.id == id }) else { return }
        live.removeAll { $0.id == id }
    }

    func post(_ activity: TemporaryActivity) {
        DispatchQueue.main.async { self.onTemporary?(activity) }
    }
}
