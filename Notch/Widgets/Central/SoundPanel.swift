import SwiftUI
import AppKit

/// Saída, microfone e o volume de cada aplicativo.
struct SoundPanel: View {
    @ObservedObject private var mixer = AppEnvironment.shared.mixer
    @ObservedObject private var settings = AppEnvironment.shared.settings

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: 10) {
                CentralCard { DeviceControl(side: mixer.output, input: false, accent: settings.accent, live: mixer.apps.contains(where: \.playing)) }.staggeredEntrance(0)
                CentralCard { DeviceControl(side: mixer.input, input: true, accent: settings.accent, live: !mixer.listening.isEmpty, listening: mixer.listening) }.staggeredEntrance(1)
            }
            .frame(width: 330)
            CentralCard(padding: 0) { apps }.staggeredEntrance(2)
        }
        .onAppear { mixer.beginViewing() }
        .onDisappear { mixer.endViewing() }
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Volume por aplicativo").font(NotchFont.title(0.95)).foregroundStyle(.white)
                Spacer()
                if !mixer.volumes.isEmpty || !mixer.mutedApps.isEmpty {
                    PillButton(title: "Tudo em 100%", symbol: "arrow.counterclockwise") { mixer.resetApps() }.transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .frame(height: 22)
            .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 4)
            if mixer.apps.isEmpty {
                CentralNote(text: "Abra um aplicativo que toca som\ne ele aparece aqui.")
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(mixer.apps) { AppVolumeRow(app: $0) }
                    }
                    .padding(.horizontal, 6).padding(.bottom, 8)
                }
                .scrollIndicators(.never)
            }
        }
    }
}

private struct DeviceControl: View {
    let side: AudioMixerService.Side
    let input: Bool
    let accent: Color
    var live = false
    var listening: [ProcessOwner] = []
    @State private var hovering = false
    private var mixer: AudioMixerService { AppEnvironment.shared.mixer }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                SoundWaves(symbol: side.device?.symbol ?? (input ? "mic" : "hifispeaker"), level: side.muted ? 0 : (side.volume ?? 1),
                           live: live && !side.muted, incoming: input, tint: input ? NotchColors.orange : accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(input ? "Microfone" : "Saída de som").font(NotchFont.title()).foregroundStyle(.white)
                    menu
                    if input, !listening.isEmpty {
                        Text("Em uso: " + listening.map(\.name).joined(separator: ", "))
                            .font(NotchFont.micro()).foregroundStyle(NotchColors.orange).lineLimit(1).transition(.opacity)
                    }
                }
                Spacer(minLength: 0)
                if let volume = side.volume {
                    Text(side.muted ? "Mudo" : volume.percentText).font(NotchFont.digits(20))
                        .foregroundStyle(side.muted ? NotchColors.red : .white).contentTransition(.numericText())
                        .animation(.easeOut(duration: 0.18), value: volume)
                }
            }
            .frame(maxHeight: .infinity)
            if let volume = side.volume {
                HStack(spacing: 8) {
                    LevelSlider(value: volume, tint: input ? NotchColors.orange : accent, dimmed: side.muted, height: 28, symbol: symbol(volume),
                                label: input ? "Volume do microfone" : "Volume da saída") { mixer.setVolume($0, input: input) }
                    MuteButton(muted: side.muted, symbol: input ? "mic.slash.fill" : "speaker.slash.fill", diameter: 28,
                               help: side.muted ? "Ligar" : "Silenciar") { mixer.setMuted(!side.muted, input: input) }
                        .disabled(!side.canMute).opacity(side.canMute ? 1 : 0.4)
                }
            } else {
                Text(side.current == 0 ? "Conecte um aparelho para ajustar." : "Este aparelho só ajusta o volume nele mesmo.")
                    .font(NotchFont.caption()).foregroundStyle(NotchColors.textSecondary).frame(height: 28)
            }
        }
    }

    private var menu: some View {
        Menu {
            ForEach(side.devices) { d in
                Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { mixer.select(d, input: input) } } label: {
                    Label(d.name, systemImage: d.id == side.current ? "checkmark" : d.symbol)
                }
            }
            Divider()
            Button("Ajustes de Som…") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") { NSWorkspace.shared.open(url) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(side.device?.name ?? (input ? "Nenhum microfone" : "Nenhuma saída")).font(NotchFont.caption()).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(hovering ? .white : NotchColors.textSecondary)
            .padding(.horizontal, 8).frame(height: 20)
            .background(Capsule().fill(Color.white.opacity(hovering ? 0.16 : 0.09)))
            .contentShape(Capsule())
        }
        .menuStyle(.button).buttonStyle(.plain).fixedSize(horizontal: false, vertical: true)
        .padding(.leading, -2)
        .onHover { h in withAnimation(.easeOut(duration: MotionTokens.hoverFeedback)) { hovering = h } }
        .help("Trocar de aparelho")
        .accessibilityLabel(input ? "Escolher microfone" : "Escolher saída de som")
    }

    private func symbol(_ v: Double) -> String {
        if input { return side.muted ? "mic.slash.fill" : "mic.fill" }
        if side.muted || v == 0 { return "speaker.slash.fill" }
        return v < 0.34 ? "speaker.wave.1.fill" : (v < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")
    }
}

/// Botão de mudo: fica vermelho e balança quando silencia.
private struct MuteButton: View {
    let muted: Bool
    let symbol: String
    var diameter: CGFloat = 24
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: diameter * 0.42, weight: .semibold))
                .foregroundStyle(muted ? .white : NotchColors.textSecondary)
                .symbolEffect(.bounce, value: muted)
                .frame(width: diameter, height: diameter)
                .background(Circle().fill(muted ? NotchColors.red : Color.white.opacity(hovering ? 0.18 : 0.09)))
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: muted)
        .animation(.easeOut(duration: MotionTokens.hoverFeedback), value: hovering)
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct AppVolumeRow: View {
    let app: AudioMixerService.App
    @ObservedObject private var mixer = AppEnvironment.shared.mixer

    var body: some View {
        let volume = mixer.volume(of: app.id), muted = mixer.isMuted(app.id)
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                OwnerIcon(owner: app.owner, size: 26)
                    .saturation(muted ? 0.15 : 1)
                    .overlay(alignment: .bottomTrailing) {
                        if app.playing, !muted {
                            PlaybackBars(playing: true, tint: .white, count: 3, height: 8)
                                .padding(3).background(Circle().fill(Color.black.opacity(0.85))).offset(x: 5, y: 4)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                VStack(alignment: .leading, spacing: 0) {
                    Text(app.owner.name).font(NotchFont.body()).foregroundStyle(.white).lineLimit(1)
                    if app.playing { Text("Tocando agora").font(NotchFont.micro()).foregroundStyle(NotchColors.green) }
                }
                .frame(width: 118, alignment: .leading)
                LevelSlider(value: volume, maximum: AudioMixerService.maximum, tint: app.owner.color, dimmed: muted,
                            label: "Volume de \(app.owner.name)") { mixer.setVolume($0, app: app.id) }
                Text(muted ? "Mudo" : volume.percentText).font(NotchFont.digits(11, weight: .medium))
                    .foregroundStyle(muted ? NotchColors.red : .white).frame(width: 38, alignment: .trailing)
                    .contentTransition(.numericText()).animation(.easeOut(duration: 0.18), value: volume)
                MuteButton(muted: muted, symbol: "speaker.slash.fill", diameter: 22,
                           help: muted ? "Ligar o som" : "Silenciar \(app.owner.name)") { mixer.toggleMute(app: app.id) }
            }
            .frame(height: 36)
            if mixer.states[app.id] == .noSound {
                HStack(spacing: 6) {
                    Text("O som não chegou ao Orbe. Permita em Gravação de Áudio do Sistema.")
                        .font(NotchFont.micro()).foregroundStyle(NotchColors.yellow).lineLimit(1)
                    Spacer(minLength: 0)
                    PillButton(title: "Abrir Ajustes") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(url) }
                    }
                    PillButton(title: "Tentar de novo") { mixer.retry(app: app.id) }
                }
                .padding(.leading, 33).padding(.bottom, 4)
            }
        }
        .padding(.horizontal, 6)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: app.playing)
    }
}
