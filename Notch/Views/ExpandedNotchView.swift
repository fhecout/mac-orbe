import SwiftUI

/// Painel aberto: faixa superior (ao lado da câmera) e a página de widgets.
struct ExpandedNotchView: View {
    @ObservedObject private var manager = AppEnvironment.shared.manager
    @ObservedObject private var layout = AppEnvironment.shared.layout
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @ObservedObject private var chat = AppEnvironment.shared.chat
    @Namespace private var nav

    var body: some View {
        let m = manager.motion
        VStack(spacing: 0) {
            header
                .frame(height: manager.metrics.notchHeight)
            Color.clear.frame(height: 6)
            ZStack(alignment: .top) {
                if let tab = manager.central {
                    CentralView(tab: tab)
                        .id(tab)
                        .padding(.horizontal, NotchSpacing.panelInset)
                        .transition(.page(forward: manager.centralForward, m))
                } else {
                    PageView(page: layout.currentPage)
                        .id(layout.currentPage.id)
                        .transition(.page(forward: layout.movedForward, m))
                }
            }
            .frame(maxWidth: .infinity, alignment: .top)
            if manager.state == .editing {
                WidgetGalleryStrip()
                    .frame(height: manager.galleryHeight)
                    .transition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .overlay(alignment: .top) {
            if chat.expanded, manager.state != .editing {
                ChatAnswerSheet()
                    .padding(.horizontal, NotchSpacing.panelInset)
                    .padding(.top, manager.metrics.notchHeight + 6)
                    .padding(.bottom, NotchSpacing.panelInset)
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = manager.toast {
                ToastView(activity: toast)
                    .padding(.bottom, 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 1) {
                ForEach(Array(layout.pages.enumerated()), id: \.element.id) { index, page in
                    PageTab(page: page, selected: index == layout.safeIndex && manager.central == nil, showsName: layout.pages.count <= 4 && manager.state != .editing && manager.expandedWidth >= 820, namespace: nav) {
                        manager.selectPage(index)
                    }
                }
                if manager.state == .editing {
                    IconButton(symbol: "plus", size: 11, help: "Nova página") {
                        manager.animateLayout { layout.addPage() }
                    }
                    if layout.pages.count > 1 {
                        IconButton(symbol: "minus", size: 11, help: "Remover esta página") {
                            manager.animateLayout { layout.removeCurrentPage() }
                        }
                    }
                }
            }
            .padding(.trailing, 10)
            .frame(maxWidth: .infinity, alignment: .trailing)

            // Espaço da câmera: clicar aqui recolhe o painel.
            Color.clear
                .frame(width: manager.closedSize.width)
                .contentShape(Rectangle())
                .onTapGesture { manager.close(force: true) }
                .contextMenu { NotchContextMenu() }
                .accessibilityLabel("Recolher painel")

            HStack(spacing: 2) {
                if manager.state == .editing {
                    IconButton(symbol: "arrow.right.and.line.vertical.and.arrow.left", size: 10, help: "Página mais estreita") {
                        manager.animateLayout { layout.setColumns(layout.currentPage.columnCount - 2) }
                    }
                    IconButton(symbol: "arrow.left.and.line.vertical.and.arrow.right", size: 10, help: "Página mais larga") {
                        manager.animateLayout { layout.setColumns(layout.currentPage.columnCount + 2) }
                    }
                    PillButton(title: "Padrão") { manager.animateLayout { layout.reset() } }
                    PillButton(title: "Concluir", tint: settings.accent) { manager.setEditing(false) }
                } else {
                    if manager.expandedWidth >= 700 {
                        ForEach(CentralTab.allCases) { CentralButton(tab: $0, namespace: nav) }
                    } else {
                        // No painel estreito cabe um botão só; os outros aparecem com a tela aberta.
                        CentralButton(tab: .sound, namespace: nav)
                    }
                    if manager.expandedWidth >= 700 {
                        Rectangle().fill(Color.white.opacity(0.14)).frame(width: 1, height: 12).padding(.horizontal, 4)
                    }
                    IconButton(symbol: "square.grid.2x2", size: 12, help: "Editar widgets") {
                        manager.setEditing(true)
                    }
                    IconButton(symbol: manager.isPinned ? "pin.fill" : "pin", size: 12,
                               tint: manager.isPinned || manager.pull >= NotchManager.pullThreshold ? settings.accent : .white,
                               active: manager.isPinned || manager.pull >= NotchManager.pullThreshold,
                               help: manager.isPinned ? "Desafixar" : "Fixar painel aberto") {
                        manager.togglePin()
                    }
                    .rotationEffect(.degrees(manager.isPinned ? 0 : 38 - Double(min(manager.pull, NotchManager.pullThreshold) / NotchManager.pullThreshold) * 38))
                    .scaleEffect(1 + min(manager.pull, 60) / 200)
                    .animation(.spring(response: 0.32, dampingFraction: 0.55), value: manager.isPinned)
                    IconButton(symbol: "gearshape", size: 12, help: "Configurações") {
                        AppEnvironment.shared.showSettings()
                    }
                }
            }
            .padding(.leading, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .overlay(alignment: .trailing) {
            if manager.state != .editing { OrbeCorner().padding(.trailing, manager.expandedWidth >= 700 ? 16 : 2).offset(y: 3) }
        }
        .contentShape(Rectangle())
        // Puxar a barra para baixo fixa (ou solta) o painel, com resistência de elástico.
        .simultaneousGesture(DragGesture(minimumDistance: 8)
            .onChanged { g in
                if abs(g.translation.height) > abs(g.translation.width) { manager.dragPull(g.translation.height) }
            }
            .onEnded { _ in manager.endPull() })
    }
}

/// Botão de acesso rápido na barra de cima. Com a tela aberta, mostra também o nome.
private struct CentralButton: View {
    let tab: CentralTab
    let namespace: Namespace.ID
    @ObservedObject private var manager = AppEnvironment.shared.manager
    @State private var hovering = false

    var body: some View {
        let selected = manager.central == tab
        Button { manager.showCentral(tab) } label: {
            HStack(spacing: 4) {
                Image(systemName: tab.symbol).font(.system(size: 11, weight: .semibold))
                    .symbolEffect(.bounce, value: selected)
                if selected { Text(tab.title).font(NotchFont.label(1.03)).lineLimit(1).fixedSize().transition(.opacity) }
            }
            .foregroundStyle(selected || hovering ? .white : Color.white.opacity(0.85))
            .padding(.horizontal, selected ? 8 : 0)
            .frame(minWidth: 24).frame(height: 22)
            .background {
                if selected {
                    // A mesma cápsula das páginas: ela desliza de um botão para o outro.
                    Capsule().fill(Color.white.opacity(0.16))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
                        .matchedGeometryEffect(id: "page", in: namespace)
                } else {
                    Capsule().fill(Color.white.opacity(hovering ? 0.12 : 0))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .help(selected ? "Voltar para os widgets" : tab.title)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct PageTab: View {
    let page: WidgetPage
    let selected: Bool
    let showsName: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: page.symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .symbolEffect(.bounce, value: selected)
                if selected || showsName {
                    Text(page.name)
                        .font(NotchFont.label(1.03))
                        .lineLimit(1)
                        .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
                }
            }
            .foregroundStyle(selected ? .white : (hovering ? Color.white.opacity(0.85) : NotchColors.textSecondary))
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background {
                if selected {
                    Capsule().fill(Color.white.opacity(0.16))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
                        .matchedGeometryEffect(id: "page", in: namespace)
                } else if hovering {
                    Capsule().fill(Color.white.opacity(0.07))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle(scale: 0.94))
        .onHover { h in withAnimation(.easeOut(duration: MotionTokens.hoverFeedback)) { hovering = h } }
        .help(page.name)
        .accessibilityLabel("Página \(page.name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Uma página: widgets distribuídos em linhas de 12 colunas.
struct PageView: View {
    let page: WidgetPage
    @ObservedObject private var manager = AppEnvironment.shared.manager
    @ObservedObject private var layout = AppEnvironment.shared.layout
    // Observados porque a altura das linhas depende do que está tocando e do que está conectado.
    @ObservedObject private var music = AppEnvironment.shared.music
    @ObservedObject private var calendar = AppEnvironment.shared.calendar

    var body: some View {
        let sp = manager.gridSpacing
        let inner = manager.width(for: page) - NotchSpacing.panelInset * 2
        let unit = (inner - sp * CGFloat(page.columnCount - 1)) / CGFloat(page.columnCount)
        let rows = layout.rows(for: page)

        VStack(alignment: .leading, spacing: sp) {
            if rows.isEmpty {
                EmptyState(symbol: "square.grid.2x2", text: "Esta página está vazia.",
                           actionTitle: "Adicionar widgets") { manager.setEditing(true) }
                    .frame(height: manager.rowHeight)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                let height = WidgetMetrics.height(row: row) * manager.scale
                HStack(spacing: sp) {
                    ForEach(Array(row.enumerated()), id: \.element.id) { colIndex, widget in
                        let cols = CGFloat(page.span(widget))
                        WidgetHost(instance: widget)
                            .frame(width: cols * unit + (cols - 1) * sp, height: height)
                            .staggeredEntrance(rowIndex * 2 + colIndex)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(width: inner, alignment: .leading)
    }
}

private struct ToastView: View {
    let activity: TemporaryActivity
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: activity.symbol).foregroundStyle(activity.tint)
            Text(activity.title).foregroundStyle(.white)
            if let t = activity.actionTitle, let act = activity.action {
                PillButton(title: t, action: act)
            }
        }
        .font(NotchFont.label())
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(Capsule().fill(NotchColors.widgetRaised).shadow(color: .black.opacity(0.5), radius: 8, y: 2))
    }
}
