import SwiftUI

/// Widget drawn by a plugin. Shows a notice when the plugin is missing, off or failing.
struct PluginWidget: View {
    let pluginID: String?
    let size: WidgetSize
    @ObservedObject private var plugins = AppEnvironment.shared.plugins

    var body: some View {
        if let runtime = plugins.runtime(for: pluginID) {
            PluginRuntimeView(runtime: runtime, size: size.rawValue).id(ObjectIdentifier(runtime))
        } else if let plugin = plugins.plugin(pluginID) {
            EmptyState(symbol: PluginService.symbol, text: plugin.problem ?? "\(plugin.name) está desativado.")
        } else {
            EmptyState(symbol: PluginService.symbol, text: "Este plugin foi removido.")
        }
    }
}

private struct PluginRuntimeView: View {
    @ObservedObject var runtime: PluginRuntime
    let size: String
    @Environment(\.panelRevealed) private var revealed
    /// Size registered in the runtime, so every `show` has exactly one `hide`.
    @State private var shown: String?

    var body: some View {
        Group {
            if let failure = runtime.failure {
                EmptyState(symbol: "exclamationmark.triangle", text: failure, actionTitle: "Tentar de novo") { runtime.retry() }
            } else if let tree = runtime.trees[size] {
                PluginNodeView(node: tree) { runtime.perform(action: $0, payload: $1) }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { sync(revealed) }
        .onChange(of: revealed) { _, now in sync(now) }
        .onChange(of: size) { sync(revealed) }
        .onDisappear { sync(false) }
    }

    private func sync(_ visible: Bool) {
        let wanted = visible ? size : nil
        guard wanted != shown else { return }
        let old = shown
        shown = wanted
        if let wanted { runtime.show(size: wanted) }
        if let old { runtime.hide(size: old) }
    }
}

/// Draws the description sent by the plugin with the app's own components.
struct PluginNodeView: View {
    let node: PluginNode
    let perform: (_ action: String, _ payload: String?) -> Void

    var body: some View {
        switch node.kind {
        case .text:
            Text(verbatim: node.text)
                .font(Self.font(node.style))
                .foregroundStyle(Self.color(node.color) ?? NotchColors.textPrimary)
                .lineLimit(4)
                .minimumScaleFactor(0.8)
        case .icon:
            Image(systemName: node.symbol ?? PluginService.symbol)
                .font(.system(size: node.style == "large" ? 24 : 14, weight: .semibold))
                .foregroundStyle(Self.color(node.color) ?? NotchColors.textPrimary)
                .accessibilityHidden(true)
        case .button:
            button
        case .progress:
            BarGauge(progress: node.progress, tint: tint)
                .accessibilityElement()
                .accessibilityLabel("Progresso")
                .accessibilityValue("\(Int(node.progress * 100))%")
        case .ring:
            RingGauge(progress: node.progress, tint: tint, lineWidth: 4)
                .overlay {
                    Text(verbatim: node.text).font(NotchFont.digits(13)).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.5).padding(8)
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 78, maxHeight: 78)
                .accessibilityElement()
                .accessibilityLabel(node.text.isEmpty ? "Progresso" : node.text)
                .accessibilityValue("\(Int(node.progress * 100))%")
        case .row:
            HStack(alignment: Self.vertical(node.align), spacing: node.spacing ?? 8) { children }
        case .column:
            VStack(alignment: Self.horizontal(node.align), spacing: node.spacing ?? 6) { children }
        case .list:
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: Self.horizontal(node.align ?? "start"), spacing: node.spacing ?? 4) { children }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .spacer:
            Spacer(minLength: 0)
        }
    }

    private var tint: Color { Self.color(node.color) ?? NotchColors.blue }

    private var children: some View {
        ForEach(Array(node.children.enumerated()), id: \.offset) { _, child in
            PluginNodeView(node: child, perform: perform)
        }
    }

    @ViewBuilder private var button: some View {
        let run = { if let action = node.action { perform(action, node.payload) } }
        if node.style == "icon", let symbol = node.symbol {
            IconButton(symbol: symbol, tint: Self.color(node.color) ?? .white, active: true, help: node.text, action: run)
        } else {
            PillButton(title: node.text, symbol: node.symbol, tint: (Self.color(node.color) ?? .white).opacity(node.color == nil ? 0.14 : 0.45), action: run)
        }
    }

    private static func font(_ style: String?) -> Font {
        switch style {
        case "title": return NotchFont.title()
        case "caption": return NotchFont.caption()
        case "large": return NotchFont.digits(26)
        default: return NotchFont.body()
        }
    }

    private static func color(_ name: String?) -> Color? {
        switch name {
        case "secondary": return NotchColors.textSecondary
        case "tertiary": return NotchColors.textTertiary
        case "yellow": return NotchColors.yellow
        case let name? where NotchColors.accentNames.contains(name): return NotchColors.accent(named: name)
        default: return nil
        }
    }

    private static func vertical(_ align: String?) -> VerticalAlignment {
        switch align { case "start": return .top; case "end": return .bottom; default: return .center }
    }

    private static func horizontal(_ align: String?) -> HorizontalAlignment {
        switch align { case "start": return .leading; case "end": return .trailing; default: return .center }
    }
}
