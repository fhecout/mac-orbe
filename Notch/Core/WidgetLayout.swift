import SwiftUI

enum WidgetKind: String, Codable, CaseIterable, Identifiable {
    case music, calendar, fileTray, clipboard, mirror, shortcuts, system, timer, notes, agents, usage
    case claude, chatgpt, whatsapp, discord, prompter
    /// Drawn by an installed plugin. `WidgetInstance.pluginID` says which one.
    case plugin
    var id: String { rawValue }

    static let builtIn = allCases.filter { $0 != .plugin }

    var title: String {
        switch self {
        case .music: return "Música"
        case .calendar: return "Calendário"
        case .fileTray: return "Bandeja"
        case .clipboard: return "Área de transferência"
        case .mirror: return "Espelho"
        case .shortcuts: return "Atalhos"
        case .system: return "Sistema"
        case .timer: return "Temporizador"
        case .notes: return "Notas"
        case .agents: return "Agentes de IA"
        case .usage: return "Uso dos agentes"
        case .claude: return "Claude"
        case .chatgpt: return "ChatGPT"
        case .whatsapp: return "WhatsApp"
        case .discord: return "Discord"
        case .prompter: return "Pauta de reunião"
        case .plugin: return "Plugin"
        }
    }

    var symbol: String {
        switch self {
        case .music: return "music.note"
        case .calendar: return "calendar"
        case .fileTray: return "tray.full"
        case .clipboard: return "doc.on.clipboard"
        case .mirror: return "web.camera"
        case .shortcuts: return "square.grid.2x2"
        case .system: return "gauge.with.dots.needle.33percent"
        case .timer: return "timer"
        case .notes: return "note.text"
        case .agents: return "sparkles"
        case .usage: return "gauge.with.dots.needle.67percent"
        case .claude: return "sparkle"
        case .chatgpt: return "bubble.left.and.text.bubble.right"
        case .whatsapp: return "phone.bubble"
        case .discord: return "headphones"
        case .prompter: return "text.bubble"
        case .plugin: return "puzzlepiece.extension"
        }
    }

    var supportedSizes: [WidgetSize] {
        switch self {
        case .music: return [.small, .medium, .large, .wide, .full]
        case .calendar: return [.small, .medium, .large]
        case .fileTray: return [.medium, .large, .wide, .full]
        case .clipboard: return [.medium, .large, .wide, .full]
        case .prompter: return [.large, .wide, .full]
        case .mirror: return [.small, .medium, .large]
        case .shortcuts: return [.medium, .large, .wide, .full]
        case .system: return [.compact, .small, .medium, .large]
        case .timer: return [.compact, .small, .medium]
        case .notes: return [.medium, .large, .wide, .full]
        case .agents: return [.small, .medium, .large]
        case .usage: return [.small, .large]
        case .claude, .chatgpt, .whatsapp, .discord: return [.small, .medium, .large]
        case .plugin: return WidgetSize.allCases
        }
    }

    var defaultSize: WidgetSize {
        switch self {
        case .music, .calendar, .clipboard, .notes, .usage: return .large
        case .fileTray, .shortcuts, .prompter: return .full
        case .mirror, .claude, .chatgpt, .whatsapp, .discord: return .small
        default: return .medium
        }
    }
}

enum WidgetSize: String, Codable, CaseIterable, Identifiable {
    case compact, small, medium, large, wide, full
    var id: String { rawValue }

    /// Colunas ocupadas em uma grade de 12.
    var columns: Int {
        switch self {
        case .compact: return 2
        case .small: return 3
        case .medium: return 4
        case .large: return 6
        case .wide: return 8
        case .full: return 12
        }
    }

    var title: String {
        switch self {
        case .compact: return "Mini"
        case .small: return "Pequeno"
        case .medium: return "Médio"
        case .large: return "Grande"
        case .wide: return "Largo"
        case .full: return "Largura completa"
        }
    }
}

struct WidgetInstance: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: WidgetKind
    var size: WidgetSize
    /// Only for `kind == .plugin`.
    var pluginID: String? = nil
}

struct WidgetPage: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var symbol: String
    var widgets: [WidgetInstance]
    /// Quantas colunas a página tem. Mais colunas = painel mais largo. Sem valor, vale 12.
    var columns: Int? = nil

    var columnCount: Int { min(26, max(8, columns ?? NotchSpacing.gridColumns)) }

    /// Colunas que um widget ocupa nesta página ("Largura completa" ocupa a linha toda).
    func span(_ w: WidgetInstance) -> Int {
        w.size == .full ? columnCount : min(w.size.columns, columnCount)
    }
}

extension WidgetPage {
    private enum CodingKeys: String, CodingKey { case id, name, symbol, widgets, columns }

    /// Skips widgets this version does not know instead of losing the whole layout.
    init(from decoder: Decoder) throws {
        struct Lenient: Decodable {
            let widget: WidgetInstance?
            init(from decoder: Decoder) throws { widget = try? WidgetInstance(from: decoder) }
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), name: try c.decode(String.self, forKey: .name),
                  symbol: try c.decode(String.self, forKey: .symbol),
                  widgets: try c.decode([Lenient].self, forKey: .widgets).compactMap(\.widget),
                  columns: try c.decodeIfPresent(Int.self, forKey: .columns))
    }
}

/// Guarda as páginas de widgets e a ordem escolhida pelo usuário.
final class LayoutStore: ObservableObject {
    @Published var pages: [WidgetPage] { didSet { JSONStore.save(pages, "layout4") } }
    @Published var currentIndex = 0
    /// Direção da última troca de página, para a transição.
    @Published var movedForward = true

    init() {
        pages = JSONStore.load([WidgetPage].self, "layout4").flatMap { $0.isEmpty ? nil : $0 } ?? LayoutStore.defaultPages
    }

    static var defaultPages: [WidgetPage] {
        [
            // Cada página tem a sua largura: o painel estica para os lados conforme o que ela mostra.
            WidgetPage(name: "Início", symbol: "house.fill", widgets: [
                .init(kind: .music, size: .wide),
                .init(kind: .claude, size: .small), .init(kind: .chatgpt, size: .small),
                .init(kind: .whatsapp, size: .small), .init(kind: .discord, size: .small),
                .init(kind: .calendar, size: .medium),
                .init(kind: .shortcuts, size: .full),
            ], columns: 24),
            WidgetPage(name: "Foco", symbol: "timer", widgets: [
                .init(kind: .timer, size: .medium), .init(kind: .system, size: .medium), .init(kind: .agents, size: .medium),
                .init(kind: .notes, size: .wide),
            ], columns: 20),
            WidgetPage(name: "Reunião", symbol: "text.bubble.fill", widgets: [
                .init(kind: .prompter, size: .full),
            ], columns: 14),
            WidgetPage(name: "Arquivos", symbol: "tray.full.fill", widgets: [
                .init(kind: .fileTray, size: .wide), .init(kind: .clipboard, size: .large), .init(kind: .mirror, size: .large),
            ], columns: 20),
        ]
    }

    var safeIndex: Int { min(max(0, currentIndex), max(0, pages.count - 1)) }
    var currentPage: WidgetPage { pages[safeIndex] }

    /// Quebra os widgets de uma página em linhas de até 12 colunas.
    func rows(for page: WidgetPage) -> [[WidgetInstance]] {
        var rows: [[WidgetInstance]] = []
        var current: [WidgetInstance] = []
        var used = 0
        for w in page.widgets {
            if used + page.span(w) > page.columnCount, !current.isEmpty {
                rows.append(current)
                current = []
                used = 0
            }
            current.append(w)
            used += page.span(w)
        }
        if !current.isEmpty { rows.append(current) }
        return rows
    }

    var currentRowCount: Int { max(1, rows(for: currentPage).count) }

    func select(index: Int) {
        guard index != safeIndex, pages.indices.contains(index) else { return }
        movedForward = index > safeIndex
        currentIndex = index
    }

    func step(_ delta: Int) {
        select(index: min(max(0, safeIndex + delta), pages.count - 1))
    }

    /// Vai para a primeira página que contém o widget pedido.
    @discardableResult
    func select(kind: WidgetKind, pluginID: String? = nil) -> Bool {
        guard let i = pages.firstIndex(where: { $0.widgets.contains { $0.kind == kind && $0.pluginID == pluginID } }) else { return false }
        select(index: i)
        return true
    }

    func add(_ widget: WidgetInstance) {
        pages[safeIndex].widgets.append(widget)
    }

    func remove(_ id: UUID) {
        pages[safeIndex].widgets.removeAll { $0.id == id }
    }

    func resize(_ id: UUID, to size: WidgetSize) {
        guard let i = pages[safeIndex].widgets.firstIndex(where: { $0.id == id }) else { return }
        pages[safeIndex].widgets[i].size = size
    }

    func move(_ id: UUID, by delta: Int) {
        var list = pages[safeIndex].widgets
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        let j = min(max(0, i + delta), list.count - 1)
        guard i != j else { return }
        list.move(fromOffsets: IndexSet(integer: i), toOffset: j > i ? j + 1 : j)
        pages[safeIndex].widgets = list
    }

    func move(_ id: UUID, onto target: UUID) {
        var list = pages[safeIndex].widgets
        guard id != target,
              let from = list.firstIndex(where: { $0.id == id }),
              let to = list.firstIndex(where: { $0.id == target }) else { return }
        list.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        pages[safeIndex].widgets = list
    }

    /// Torna um widget o principal (primeiro) da página.
    func makePrimary(_ id: UUID) {
        var list = pages[safeIndex].widgets
        guard let i = list.firstIndex(where: { $0.id == id }), i != 0 else { return }
        list.move(fromOffsets: IndexSet(integer: i), toOffset: 0)
        pages[safeIndex].widgets = list
    }

    func addPage() {
        pages.append(WidgetPage(name: "Página \(pages.count + 1)", symbol: "square.grid.2x2.fill", widgets: []))
        select(index: pages.count - 1)
    }

    func removeCurrentPage() {
        guard pages.count > 1 else { return }
        pages.remove(at: safeIndex)
        currentIndex = min(currentIndex, pages.count - 1)
    }

    /// Muda a largura da página atual (em colunas).
    func setColumns(_ n: Int) {
        pages[safeIndex].columns = min(26, max(8, n))
    }

    func reset() {
        pages = LayoutStore.defaultPages
        currentIndex = 0
    }
}
