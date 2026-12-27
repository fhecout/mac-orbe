import SwiftUI
import UniformTypeIdentifiers

/// Cartão de um widget. No modo de edição, mostra os controles de remover,
/// redimensionar e mover, e aceita arrastar para reordenar.
struct WidgetHost: View {
    let instance: WidgetInstance
    @ObservedObject private var manager = AppEnvironment.shared.manager
    @ObservedObject private var layout = AppEnvironment.shared.layout
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @State private var wiggle = false
    @State private var targeted = false
    @State private var hovering = false

    private var editing: Bool { manager.state == .editing }

    var body: some View {
        WidgetRegistry.view(for: instance)
            .padding(NotchSpacing.cardPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .blur(radius: editing ? 5 : 0)
            .cardBackground(settings.effectiveTheme)
            .clipShape(RoundedRectangle(cornerRadius: NotchSpacing.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NotchSpacing.cardRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(hovering && !editing ? 0.16 : 0), lineWidth: 0.75)
                .allowsHitTesting(false))
            .brightness(hovering && !editing ? 0.025 : 0)
            .scaleEffect(hovering && !editing && lifts ? 1.018 : 1)
            .shadow(color: .black.opacity(hovering && !editing && lifts ? 0.5 : 0), radius: 10, y: 5)
            .zIndex(hovering ? 1 : 0)
            .onHover { h in
                withAnimation(.spring(response: MotionTokens.cardHover * 1.6, dampingFraction: 0.78)) { hovering = h }
            }
            .allowsHitTesting(!editing)
            .overlay { if editing { editOverlay } }
            .rotationEffect(.degrees(editing && wiggle && !manager.motion.reduceMotion ? 0.7 : (editing ? -0.7 : 0)))
            .scaleEffect(targeted ? 1.03 : 1)
            .onChange(of: editing) { _, on in setWiggle(on) }
            .onAppear { setWiggle(editing) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(instance.title)
    }

    /// Cartões largos (Dock, bandeja) só acendem a borda; os menores também sobem um pouco.
    private var lifts: Bool { instance.size != .full && !manager.motion.reduceMotion }

    private func setWiggle(_ on: Bool) {
        if on, !manager.motion.reduceMotion {
            withAnimation(.easeInOut(duration: 0.14).repeatForever(autoreverses: true)) { wiggle = true }
        } else {
            withAnimation(.easeOut(duration: 0.1)) { wiggle = false }
        }
    }

    private var editOverlay: some View {
        ZStack {
            RoundedRectangle(cornerRadius: NotchSpacing.cardRadius, style: .continuous)
                .fill(Color.black.opacity(0.8))
                .contentShape(Rectangle())
                .onDrag {
                    NSItemProvider(object: instance.id.uuidString as NSString)
                }
                .onDrop(of: [.plainText], isTargeted: $targeted) { providers in
                    _ = providers.first?.loadObject(ofClass: NSString.self) { value, _ in
                        guard let s = value as? String, let id = UUID(uuidString: s) else { return }
                        DispatchQueue.main.async {
                            manager.animateLayout { layout.move(id, onto: instance.id) }
                        }
                    }
                    return true
                }
            VStack(spacing: 6) {
                Label(instance.title, systemImage: instance.symbol)
                    .font(NotchFont.label())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Menu {
                    ForEach(instance.supportedSizes) { size in
                        Button {
                            manager.animateLayout { layout.resize(instance.id, to: size) }
                        } label: {
                            if size == instance.size { Label(size.title, systemImage: "checkmark") } else { Text(size.title) }
                        }
                    }
                    Divider()
                    Button("Tornar principal") { manager.animateLayout { layout.makePrimary(instance.id) } }
                } label: {
                    Text(instance.size.title).font(NotchFont.micro())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                HStack(spacing: 4) {
                    IconButton(symbol: "chevron.left", size: 10, diameter: 22, help: "Mover para antes") {
                        manager.animateLayout { layout.move(instance.id, by: -1) }
                    }
                    IconButton(symbol: "chevron.right", size: 10, diameter: 22, help: "Mover para depois") {
                        manager.animateLayout { layout.move(instance.id, by: 1) }
                    }
                }
            }
            .padding(6)
        }
        .overlay(alignment: .topLeading) {
            Button {
                manager.animateLayout { layout.remove(instance.id) }
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Color.white.opacity(0.9)))
            }
            .buttonStyle(PressableStyle())
            .padding(6)
            .help("Remover widget")
            .accessibilityLabel("Remover \(instance.title)")
        }
    }
}

/// Galeria para adicionar widgets à página atual.
struct WidgetGalleryStrip: View {
    @ObservedObject private var manager = AppEnvironment.shared.manager
    @ObservedObject private var layout = AppEnvironment.shared.layout
    @ObservedObject private var plugins = AppEnvironment.shared.plugins

    var body: some View {
        let lines = manager.galleryLines
        let overflows = WidgetGalleryLayout.naturalHeight(lines.count) > manager.galleryHeight
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: WidgetGalleryLayout.spacing) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    HStack(spacing: WidgetGalleryLayout.spacing) {
                        ForEach(line) { choice in
                            PillButton(title: choice.title, symbol: "plus") {
                                manager.animateLayout { layout.add(choice.instance) }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, NotchSpacing.panelInset)
            .padding(.vertical, WidgetGalleryLayout.verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDisabled(!overflows)
        .scrollIndicators(overflows ? .visible : .never)
        // macOS hides the bar when idle, so it flashes to show that there is more below.
        .scrollIndicatorsFlash(onAppear: overflows)
    }
}
