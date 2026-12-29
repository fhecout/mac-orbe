import CoreGraphics

enum NotchSpacing {
    static let panelInset: CGFloat = 12
    static let cardPadding: CGFloat = 10
    static let cardRadius: CGFloat = 18
    static let rowHeight: CGFloat = 132
    static let gridColumns = 12
    /// Largura de cada lado do notch no estado compacto.
    static let compactSide: CGFloat = 50
    static let usageRing: CGFloat = 34
    static let usagePercent: CGFloat = 32
    /// Folga em volta do painel aberto antes de considerar que o cursor saiu.
    static let closeTolerance: CGFloat = 14
}
