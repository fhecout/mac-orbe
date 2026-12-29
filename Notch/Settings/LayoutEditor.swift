import SwiftUI
import UniformTypeIdentifiers

extension WidgetKind {
    /// Cor do ícone no catálogo.
    var tint: Color {
        switch self {
        case .music: return NotchColors.pink
        case .calendar: return NotchColors.red
        case .fileTray: return NotchColors.blue
        case .clipboard: return Color(hex: 0x8E8E93)
        case .mirror: return NotchColors.purple
        case .shortcuts: return Color(hex: 0x5E5CE6)
        case .system: return Color(hex: 0x248A3D)
        case .timer: return NotchColors.orange
        case .notes: return Color(hex: 0xB8860B)
        case .agents: return NotchColors.purple
        case .usage: return NotchColors.claude
        case .claude: return NotchColors.claude
        case .chatgpt: return Color(hex: 0x10A37F)
        case .whatsapp: return Color(hex: 0x1FA855)
        case .discord: return NotchColors.discord
        case .prompter: return Color(hex: 0x636366)
        case .plugin: return Color(hex: 0x5E5CE6)
        }
    }

    /// Uma linha dizendo para que o widget serve.
    var summary: String {
        switch self {
        case .music: return "Capa e controles do Spotify ou do Apple Music."
        case .calendar: return "Os próximos compromissos do dia."
        case .fileTray: return "Arquivos que você arrastou até o notch."
        case .clipboard: return "O que você copiou, guardado só neste Mac."
        case .mirror: return "Sua câmera, para se ver antes de uma chamada."
        case .shortcuts: return "Seus aplicativos a um clique."
        case .system: return "Processador, memória, disco e rede."
        case .timer: return "Pomodoro e contagem regressiva."
        case .notes: return "Anotações rápidas."
        case .agents: return "O que os agentes de código estão fazendo."
        case .usage: return "Quanto do limite dos seus agentes de código você já usou."
        case .claude: return "Atalho para o Claude."
        case .chatgpt: return "Atalho e perguntas para o ChatGPT."
        case .whatsapp: return "Atalho para o WhatsApp."
        case .discord: return "Atalho para o Discord."
        case .prompter: return "Pauta para ler durante a reunião."
        case .plugin: return "Widget instalado por um plugin."
        }
    }
}

extension LayoutStore {
    func movePage(by delta: Int) {
        let from = safeIndex, to = from + delta
        guard pages.indices.contains(to) else { return }
        pages.swapAt(from, to)
        currentIndex = to
    }

    func duplicateCurrentPage() {
        var copy = currentPage
        copy.id = UUID()
        copy.name += " (cópia)"
        copy.widgets = copy.widgets.map { WidgetInstance(kind: $0.kind, size: $0.size, pluginID: $0.pluginID) }
        pages.insert(copy, at: safeIndex + 1)
        currentIndex = safeIndex + 1
    }
}

/// Página "Painel" das configurações: monta as páginas do notch arrastando widgets.
struct LayoutEditorPage: View {
    @ObservedObject private var layout = AppEnvironment.shared.layout
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @ObservedObject private var plugins = AppEnvironment.shared.plugins
    @State private var selected: UUID? = LayoutEditorPage.initialSelection
    @State private var confirmDelete = false
    @State private var confirmReset = false

    /// Só para testes: abre a página já com este widget selecionado.
    static var initialSelection: UUID?

    private static let pageSymbols = ["house.fill", "timer", "text.bubble.fill", "tray.full.fill", "square.grid.2x2.fill",
                                      "music.note", "briefcase.fill", "gamecontroller.fill", "book.fill", "star.fill",
                                      "bolt.fill", "moon.fill"]

    private var page: WidgetPage { layout.currentPage }
    private var index: Int { layout.safeIndex }
    private var selectedWidget: WidgetInstance? { page.widgets.first { $0.id == selected } }

    private func change(_ body: () -> Void) {
        withAnimation(settings.reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.8)) { body() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            pageBar
            VStack(alignment: .leading, spacing: 14) {
                pageControls
                PanelCanvas(page: page, rows: layout.rows(for: page), selected: $selected, accent: settings.accent) { id, target in
                    change { layout.move(id, onto: target) }
                }
                inspector
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))

            catalog

            HStack {
                Button("Editar no próprio notch") { AppEnvironment.shared.manager.setEditing(true) }
                Spacer()
                Button("Restaurar páginas padrão…", role: .destructive) { confirmReset = true }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 24)
        .confirmationDialog("Excluir a página \"\(page.name)\"?", isPresented: $confirmDelete) {
            Button("Excluir página", role: .destructive) { change { layout.removeCurrentPage() }; selected = nil }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Os widgets dela saem do painel. Você pode adicioná-los de novo pelo catálogo.")
        }
        .confirmationDialog("Voltar às páginas padrão?", isPresented: $confirmReset) {
            Button("Restaurar padrão", role: .destructive) { change { layout.reset() }; selected = nil }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("As páginas e os widgets que você montou serão trocados pelos originais.")
        }
        .onChange(of: layout.currentIndex) { _, _ in selected = nil }
    }

    // MARK: Páginas

    private var pageBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(layout.pages.enumerated()), id: \.element.id) { i, p in
                    Button { change { layout.select(index: i) } } label: {
                        Label(p.name, systemImage: p.symbol)
                            .font(.system(size: 12.5, weight: i == index ? .semibold : .regular))
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .foregroundStyle(i == index ? Color.white : Color.primary)
                            .background(Capsule().fill(i == index ? settings.accentFill : Color.primary.opacity(0.08)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(i == index ? .isSelected : [])
                }
                Button { change { layout.addPage() } } label: {
                    Label("Nova página", systemImage: "plus")
                        .font(.system(size: 12.5))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 1)
        }
    }

    private var pageControls: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(LayoutEditorPage.pageSymbols, id: \.self) { s in
                    Button { layout.pages[index].symbol = s } label: { Image(systemName: s) }
                }
            } label: {
                Image(systemName: page.symbol).frame(width: 18)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Ícone da página")
            .accessibilityLabel("Ícone da página")

            TextField("Nome da página", text: Binding(get: { page.name }, set: { layout.pages[index].name = $0 }))
                .textFieldStyle(.roundedBorder)
                .frame(width: 170)

            Spacer(minLength: 8)

            Text("Largura").font(.caption).foregroundStyle(.secondary)
            Slider(value: Binding(get: { Double(page.columnCount) }, set: { v in change { layout.setColumns(Int(v)) } }),
                   in: 8...26, step: 2)
                .frame(width: 130)
                .accessibilityLabel("Largura da página")
            Text("\(page.columnCount) col.").font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)

            Menu {
                Button("Mover para a esquerda") { change { layout.movePage(by: -1) } }.disabled(index == 0)
                Button("Mover para a direita") { change { layout.movePage(by: 1) } }.disabled(index == layout.pages.count - 1)
                Button("Duplicar página") { change { layout.duplicateCurrentPage() } }
                Divider()
                Button("Excluir página…", role: .destructive) { confirmDelete = true }.disabled(layout.pages.count < 2)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Mais opções da página")
            .accessibilityLabel("Mais opções da página")
        }
    }

    // MARK: Widget selecionado

    @ViewBuilder private var inspector: some View {
        if let w = selectedWidget {
            HStack(spacing: 10) {
                SettingsTile(symbol: w.symbol, tint: w.kind.tint, size: 24)
                Text(w.title).font(.system(size: 13, weight: .semibold))
                Picker("Tamanho", selection: Binding(get: { w.size }, set: { s in change { layout.resize(w.id, to: s) } })) {
                    ForEach(w.supportedSizes) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .frame(width: 160)
                Spacer(minLength: 6)
                Button { change { layout.move(w.id, by: -1) } } label: { Image(systemName: "arrow.left") }
                    .help("Mover para antes").accessibilityLabel("Mover para antes")
                    .disabled(page.widgets.first?.id == w.id)
                Button { change { layout.move(w.id, by: 1) } } label: { Image(systemName: "arrow.right") }
                    .help("Mover para depois").accessibilityLabel("Mover para depois")
                    .disabled(page.widgets.last?.id == w.id)
                Button("Remover", role: .destructive) { change { layout.remove(w.id) }; selected = nil }
            }
            .transition(.opacity)
        } else {
            Text(page.widgets.isEmpty
                 ? "Esta página está vazia. Adicione widgets pelo catálogo abaixo."
                 : "Clique em um widget para mudar o tamanho ou remover. Arraste um sobre o outro para trocar de lugar.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(minHeight: 24)
        }
    }

    // MARK: Catálogo

    private var catalog: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Catálogo de widgets").font(.system(size: 13, weight: .semibold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 0, alignment: .top)], spacing: 0) {
                ForEach(plugins.widgetChoices) { choice in
                    let count = page.widgets.filter { $0.kind == choice.kind && $0.pluginID == choice.pluginID }.count
                    let summary = choice.pluginID.flatMap { plugins.plugin($0)?.manifest?.description } ?? choice.kind.summary
                    HStack(spacing: 10) {
                        SettingsTile(symbol: choice.symbol, tint: choice.kind.tint, size: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(choice.title).font(.system(size: 12.5, weight: .medium))
                                if count > 0 {
                                    Text(count == 1 ? "na página" : "\(count) na página")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Text(summary).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        Button {
                            change { layout.add(choice.instance) }
                            selected = layout.currentPage.widgets.last?.id
                        } label: {
                            Image(systemName: "plus")
                        }
                        .help("Adicionar \(choice.title) a \(page.name)")
                        .accessibilityLabel("Adicionar \(choice.title)")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                }
            }
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
        }
    }
}

/// Miniatura do painel aberto, com os widgets na ordem e na proporção reais.
private struct PanelCanvas: View {
    let page: WidgetPage
    let rows: [[WidgetInstance]]
    @Binding var selected: UUID?
    let accent: Color
    let move: (UUID, UUID) -> Void

    private let gap: CGFloat = 5
    private let rowHeight: CGFloat = 58

    var body: some View {
        let count = max(rows.count, 1)
        GeometryReader { geo in
            let cols = CGFloat(page.columnCount)
            let inner = geo.size.width - 20
            let unit = (inner - gap * (cols - 1)) / cols
            VStack(alignment: .leading, spacing: gap) {
                if rows.isEmpty {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                        .frame(height: rowHeight)
                        .overlay(Text("Página vazia").font(.caption).foregroundStyle(Color.white.opacity(0.6)))
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: gap) {
                        ForEach(row) { w in
                            let span = CGFloat(page.span(w))
                            CanvasTile(widget: w, selected: selected == w.id, accent: accent,
                                       select: { selected = selected == w.id ? nil : w.id }, move: move)
                                .frame(width: max(24, span * unit + (span - 1) * gap), height: rowHeight)
                        }
                    }
                }
            }
            .padding(10)
            .frame(width: geo.size.width, alignment: .topLeading)
        }
        .frame(height: CGFloat(count) * rowHeight + CGFloat(count - 1) * gap + 20)
        .background(UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 18, bottomTrailingRadius: 18,
                                           topTrailingRadius: 6, style: .continuous).fill(Color.black))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Painel da página \(page.name)")
    }
}

private struct CanvasTile: View {
    let widget: WidgetInstance
    let selected: Bool
    let accent: Color
    let select: () -> Void
    let move: (UUID, UUID) -> Void
    @State private var targeted = false
    @State private var hovering = false

    var body: some View {
        Button(action: select) {
            VStack(spacing: 3) {
                Image(systemName: widget.symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                Text(widget.title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(hex: 0x1C1C1E).opacity(1)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.white.opacity(hovering || targeted ? 0.07 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(selected || targeted ? accent : Color.white.opacity(0.1), lineWidth: selected || targeted ? 2 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .onDrag { NSItemProvider(object: widget.id.uuidString as NSString) }
        .onDrop(of: [.plainText], isTargeted: $targeted) { providers in
            _ = providers.first?.loadObject(ofClass: NSString.self) { value, _ in
                guard let s = value as? String, let id = UUID(uuidString: s) else { return }
                DispatchQueue.main.async { move(id, widget.id) }
            }
            return true
        }
        .help("\(widget.title) · \(widget.size.title)")
        .accessibilityLabel("\(widget.title), \(widget.size.title)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
