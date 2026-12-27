import SwiftUI
import UniformTypeIdentifiers

struct FileTrayWidget: View {
    let size: WidgetSize
    @ObservedObject private var files = AppEnvironment.shared.files
    @ObservedObject private var manager = AppEnvironment.shared.manager
    @State private var targeted = false
    @State private var bounce = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Bandeja").font(NotchFont.title()).foregroundStyle(.white)
                if !files.items.isEmpty {
                    Text("\(files.items.count)")
                        .font(NotchFont.digits(10))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).frame(height: 16)
                        .background(Capsule().fill(Color.white.opacity(0.16)))
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 0)
                if !files.items.isEmpty {
                    PillButton(title: "Limpar") { files.clear() }
                        .help("Esvazia a bandeja. Os arquivos originais não são apagados.")
                }
            }
            if files.items.isEmpty {
                EmptyState(symbol: "tray.and.arrow.down", text: "Arraste arquivos, links ou textos para cá.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 64, maximum: 72), spacing: 8)], alignment: .leading, spacing: 6) {
                        ForEach(Array(files.items.enumerated()), id: \.element.id) { index, item in
                            TrayItemView(item: item, index: index)
                                .transition(.scale(scale: 0.5).combined(with: .opacity))
                        }
                    }
                }
            }
        }
        .scaleEffect(bounce ? 1.015 : 1)
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .padding(-6)
            }
        }
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $targeted) { providers in
            files.receive(providers)
            return true
        }
        .onChange(of: manager.dropPulse) {
            withAnimation(.spring(response: 0.2, dampingFraction: 0.4)) { bounce = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { bounce = false }
            }
        }
    }
}

/// Um item da bandeja, com jeito de objeto físico: leve rotação e realce no hover.
private struct TrayItemView: View {
    let item: TrayItem
    let index: Int
    @ObservedObject private var files = AppEnvironment.shared.files
    @State private var hovering = false

    private var available: Bool { files.isAvailable(item) }
    private var tilt: Double { hovering ? 0 : [(-3.0), 2.0, (-1.5), 3.0, (-2.0)][index % 5] }

    var body: some View {
        VStack(spacing: 3) {
            thumbnail
                .frame(width: 46, height: 46)
                .rotationEffect(.degrees(tilt))
                .scaleEffect(hovering ? 1.1 : 1)
                .shadow(color: .black.opacity(0.4), radius: hovering ? 6 : 3, y: 2)
                .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
            Text(available ? files.name(for: item) : "Indisponível")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(available ? NotchColors.textSecondary : NotchColors.red)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 64)
        }
        .frame(width: 66, height: 64)
        .contentShape(Rectangle())
        .opacity(available ? 1 : 0.55)
        .onHover { hovering = $0 }
        .onAppear { files.loadThumbnail(for: item) }
        .onDrag { files.itemProvider(for: item) }
        .onTapGesture(count: 2) { files.open(item) }
        .contextMenu {
            if item.kind == .file {
                Button("Visualização rápida") { files.quickLook(item) }.disabled(!available)
                Button("Abrir") { files.open(item) }.disabled(!available)
                Button("Mostrar no Finder") { files.revealInFinder(item) }.disabled(!available)
                Divider()
                Button("Copiar arquivo") { files.copy(item) }.disabled(!available)
                Button("Copiar caminho") { files.copyPath(item) }.disabled(!available)
                Divider()
                if files.isImage(item) { Button("Diminuir imagem") { files.shrink(item) }.disabled(!available) }
                Button("Criar zip") { files.zip(item) }.disabled(!available)
            } else {
                if item.kind == .link { Button("Abrir link") { files.open(item) } }
                Button("Copiar") { files.copy(item) }
            }
            Divider()
            Button("Compartilhar…") { files.share(item) }.disabled(!available)
            Button("Enviar por AirDrop") { files.share(item, airDrop: true) }.disabled(!available)
            Divider()
            Button("Remover da bandeja") { files.remove(item) }
        }
        .help(item.kind == .file ? (item.path ?? "") : (item.text ?? ""))
        .accessibilityLabel(files.name(for: item))
    }

    @ViewBuilder
    private var thumbnail: some View {
        switch item.kind {
        case .file:
            if let img = files.thumbnails[item.id] {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: available ? "doc.fill" : "questionmark.folder.fill")
                    .font(.system(size: 26)).foregroundStyle(NotchColors.textSecondary)
            }
        case .link:
            tile(symbol: "link", tint: NotchColors.blue)
        case .text:
            tile(symbol: "text.alignleft", tint: NotchColors.orange)
        }
    }

    private func tile(symbol: String, tint: Color) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(tint.opacity(0.22))
            .overlay(Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(tint))
            .padding(4)
    }
}
