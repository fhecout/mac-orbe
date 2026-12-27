import AppKit
import SwiftUI

/// Estrutura comum dos cartões de aplicativos: ícone real do app, nome, estado à direita e uma linha de conteúdo.
struct AppCardScaffold<Status: View, Content: View>: View {
    let bundleID: String?
    let name: String
    let glow: Color
    var active = false
    @ViewBuilder var status: () -> Status
    @ViewBuilder var content: () -> Content
    @State private var appeared = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Group {
                    if let icon = AppIdentity.icon(bundleID: bundleID) {
                        Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
                    } else {
                        Image(systemName: "app.dashed").foregroundStyle(NotchColors.textTertiary)
                    }
                }
                .frame(width: 20, height: 20)
                Text(name).font(NotchFont.title(0.95)).foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 2)
                status()
            }
            content()
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .topLeading) { CardGlow(color: glow, strength: active ? 0.34 : 0.16) }
        .animation(.easeInOut(duration: 0.35), value: active)
    }
}

/// Selo de "não instalado" para um cartão cujo aplicativo não existe neste Mac.
private struct NotInstalled: View {
    var body: some View {
        Text("Não instalado neste Mac").font(NotchFont.caption(0.95)).foregroundStyle(NotchColors.textTertiary).lineLimit(1)
    }
}

private struct CountBadge: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .bold, design: .rounded)).monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 5).frame(minWidth: 16, minHeight: 16)
            .background(Capsule().fill(NotchColors.red))
            .contentTransition(.numericText())
            .transition(.scale(scale: 0.4).combined(with: .opacity))
    }
}

// MARK: - Claude

struct ClaudeCard: View {
    let size: WidgetSize
    @ObservedObject private var agents = AppEnvironment.shared.agents
    static let bundle = "com.anthropic.claudefordesktop"

    private var session: AgentSession? {
        let mine = agents.sessions.filter { $0.source.lowercased().contains("claude") }
        return mine.first { $0.status == .waiting } ?? mine.first { $0.status.isActive } ?? mine.first
    }

    var body: some View {
        let s = session
        let working = s?.status.isActive ?? false
        Button {
            if let s, s.status != .done { agents.open(s) } else { AppIdentity.open(bundleID: Self.bundle) }
        } label: {
            AppCardScaffold(bundleID: Self.bundle, name: "Claude", glow: NotchColors.claude, active: working) {
                if let s {
                    switch s.status {
                    case .running, .processing: PulseDot(color: NotchColors.claude)
                    case .waiting: Image(systemName: "hand.raised.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(NotchColors.orange)
                    case .done: Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(NotchColors.green)
                    case .error: Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(NotchColors.red)
                    }
                }
            } content: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(headline(s))
                        .font(NotchFont.caption()).fontWeight(.medium)
                        .foregroundStyle(working ? .white : NotchColors.textSecondary)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                    Text(detail(s))
                        .font(NotchFont.micro(1.05))
                        .foregroundStyle(NotchColors.textTertiary)
                        .lineLimit(1)
                        .id(detail(s))
                        .transition(.push(from: .bottom).combined(with: .opacity))
                }
                .animation(.spring(response: 0.3, dampingFraction: 0.85), value: s)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .contextMenu {
            Button("Abrir Claude") { AppIdentity.open(bundleID: Self.bundle) }
            Button("Nova conversa") { if let u = URL(string: "claude://claude.ai/new") { NSWorkspace.shared.open(u) } }
            if let s, s.path != nil { Button("Abrir a pasta do projeto") { agents.open(s) } }
            Divider()
            Button("Como funciona a integração") { AppEnvironment.shared.showSettings(section: .privacy) }
        }
        .accessibilityLabel("Claude. \(headline(s)). \(detail(s))")
    }

    private func headline(_ s: AgentSession?) -> String {
        guard let s else { return "Sem atividade agora" }
        let where_ = s.project.map { " em \($0)" } ?? ""
        switch s.status {
        case .running, .processing: return "Trabalhando" + where_
        case .waiting: return "Esperando você" + where_
        case .done: return "Terminou" + where_
        case .error: return "Erro" + where_
        }
    }

    private func detail(_ s: AgentSession?) -> String {
        guard let s else { return "Clique para abrir" }
        return s.status == .done ? "Clique para abrir o Claude" : s.title
    }
}

// MARK: - ChatGPT

struct ChatGPTCard: View {
    let size: WidgetSize
    @State private var question = ""
    @State private var confirmation: String?
    /// Pergunta esperando a pessoa escolher onde quer a resposta (só na primeira vez).
    @State private var pending: String?
    @ObservedObject private var chat = AppEnvironment.shared.chat
    @ObservedObject private var settings = AppEnvironment.shared.settings
    @FocusState private var focused: Bool
    static var bundle: String? { AppIdentity.firstInstalled(["com.openai.chat", "com.openai.codex"]) }

    var body: some View {
        AppCardScaffold(bundleID: Self.bundle, name: "ChatGPT", glow: .white, active: focused) {
            IconButton(symbol: "arrow.up.forward", size: 9, diameter: 18, tint: NotchColors.textSecondary, help: "Abrir o ChatGPT") { open() }
        } content: {
            if Self.bundle == nil, !chat.available {
                NotInstalled()
            } else if let asked = pending {
                HStack(spacing: 5) {
                    PillButton(title: "Aqui", symbol: "sparkles", tint: Color.white.opacity(0.24)) {
                        settings.chatMode = "inline"
                        pending = nil
                        chat.ask(asked)
                    }
                    .help("Responder dentro do Mac Orbe, pelo Codex com a sua conta do ChatGPT")
                    PillButton(title: "No app") {
                        settings.chatMode = "app"
                        pending = nil
                        handOff(asked)
                    }
                    .help("Copiar a pergunta e abrir o ChatGPT")
                }
                .frame(height: 26)
                .transition(.opacity)
            } else {
                HStack(spacing: 4) {
                    TextField(confirmation ?? "Pergunte alguma coisa", text: $question)
                        .textFieldStyle(.plain)
                        .font(NotchFont.caption())
                        .focused($focused)
                        .onSubmit(send)
                    if !question.isEmpty {
                        Button(action: send) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(PressableStyle(scale: 0.85))
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                        .help(chat.available && settings.chatMode == "inline" ? "Perguntar e ler a resposta aqui" : "Copiar a pergunta e abrir o ChatGPT")
                    }
                }
                .padding(.leading, 9).padding(.trailing, 5)
                .frame(height: 26)
                .background(Capsule().fill(Color.white.opacity(focused ? 0.14 : 0.08)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(focused ? 0.25 : 0.06), lineWidth: 0.75))
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: question.isEmpty)
                .animation(.easeOut(duration: 0.15), value: focused)
                .onTapGesture {
                    AppEnvironment.shared.manager.panel?.makeKey()
                    focused = true
                }
            }
        }
        .accessibilityLabel("ChatGPT")
    }

    private func open() {
        if let id = Self.bundle { AppIdentity.open(bundleID: id) }
    }

    private func send() {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { open(); return }
        guard chat.available, settings.chatMode != "app" else { handOff(text); return }
        question = ""
        focused = false
        if settings.chatMode == "inline" { chat.ask(text) } else { withAnimation { pending = text } }
    }

    /// O app do ChatGPT não oferece uma forma oficial de receber a pergunta de fora.
    /// Então a pergunta vai para a área de transferência e o app abre: basta colar.
    private func handOff(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        question = ""
        focused = false
        withAnimation { confirmation = "Copiado. Cole com ⌘V" }
        open()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { withAnimation { confirmation = nil } }
    }
}

// MARK: - WhatsApp

struct WhatsAppContact: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    /// Só dígitos, com o código do país (ex.: 5511999998888).
    var phone: String

    var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        return parts.compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
}

/// Conversas favoritas escolhidas à mão. O Notch não lê os contatos nem as mensagens do WhatsApp.
final class WhatsAppFavorites: ObservableObject {
    @Published var contacts: [WhatsAppContact] { didSet { JSONStore.save(contacts, "whatsapp") } }

    init() { contacts = JSONStore.load([WhatsAppContact].self, "whatsapp") ?? [] }

    func open(_ c: WhatsAppContact) {
        // Link oficial de conversa do WhatsApp.
        if let url = URL(string: "whatsapp://send?phone=\(c.phone)") { NSWorkspace.shared.open(url) }
    }

    func remove(_ c: WhatsAppContact) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { contacts.removeAll { $0.id == c.id } }
    }

    /// Pede nome e telefone numa janela padrão do macOS.
    func promptAdd() {
        let alert = NSAlert()
        alert.messageText = "Conversa favorita"
        alert.informativeText = "O número fica guardado só neste Mac. Use o código do país, por exemplo 55 11 99999 8888."
        let name = NSTextField(frame: NSRect(x: 0, y: 30, width: 260, height: 24))
        name.placeholderString = "Nome"
        let phone = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        phone.placeholderString = "Telefone com código do país"
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 54))
        box.addSubview(name)
        box.addSubview(phone)
        alert.accessoryView = box
        alert.addButton(withTitle: "Adicionar")
        alert.addButton(withTitle: "Cancelar")
        alert.window.initialFirstResponder = name
        name.nextKeyView = phone
        AppEnvironment.shared.manager.close(force: true)
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let digits = phone.stringValue.filter(\.isNumber)
        let label = name.stringValue.trimmingCharacters(in: .whitespaces)
        guard digits.count >= 8, !label.isEmpty else { return }
        contacts.append(WhatsAppContact(name: label, phone: digits))
    }
}

struct WhatsAppCard: View {
    let size: WidgetSize
    @ObservedObject private var favorites = AppEnvironment.shared.whatsapp
    @ObservedObject private var badges = AppEnvironment.shared.badges
    static let bundle = "net.whatsapp.WhatsApp"

    private var badge: String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundle).flatMap { badges.badge(forPath: $0.path) }
    }

    var body: some View {
        let limit = size == .small ? 3 : 6
        AppCardScaffold(bundleID: Self.bundle, name: "WhatsApp", glow: NotchColors.whatsapp, active: badge != nil) {
            if let badge { CountBadge(text: badge) }
            IconButton(symbol: "arrow.up.forward", size: 9, diameter: 18, tint: NotchColors.textSecondary, help: "Abrir o WhatsApp") {
                AppIdentity.open(bundleID: Self.bundle)
            }
        } content: {
            HStack(spacing: 5) {
                ForEach(favorites.contacts.prefix(limit)) { c in
                    ContactBubble(contact: c)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
                Button { favorites.promptAdd() } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(NotchColors.textSecondary)
                        .frame(width: 26, height: 26)
                        .background(Circle().strokeBorder(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [3, 2.5])))
                        .contentShape(Circle())
                }
                .buttonStyle(PressableStyle(scale: 0.85))
                .help("Adicionar conversa favorita")
                if favorites.contacts.isEmpty {
                    Text("Conversas favoritas").font(NotchFont.micro(1.05)).foregroundStyle(NotchColors.textTertiary).lineLimit(1)
                }
            }
        }
        .accessibilityLabel(badge.map { "WhatsApp, \($0) não lidas" } ?? "WhatsApp")
    }
}

private struct ContactBubble: View {
    let contact: WhatsAppContact
    @State private var hovering = false

    var body: some View {
        Button { AppEnvironment.shared.whatsapp.open(contact) } label: {
            Text(contact.initials)
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Circle().fill(LinearGradient(colors: [NotchColors.whatsapp.opacity(0.75), NotchColors.whatsapp.opacity(0.35)],
                                                         startPoint: .top, endPoint: .bottom)))
                .scaleEffect(hovering ? 1.15 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle(scale: 0.85))
        .onHover { h in withAnimation(.spring(response: 0.22, dampingFraction: 0.6)) { hovering = h } }
        .help("Conversar com \(contact.name)")
        .contextMenu { Button("Remover dos favoritos") { AppEnvironment.shared.whatsapp.remove(contact) } }
        .accessibilityLabel("Conversar com \(contact.name)")
    }
}

// MARK: - Discord

struct DiscordCard: View {
    let size: WidgetSize
    @ObservedObject private var audio = AppEnvironment.shared.audio
    @ObservedObject private var badges = AppEnvironment.shared.badges

    private var badge: String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: AudioActivityService.discordBundle).flatMap { badges.badge(forPath: $0.path) }
    }

    var body: some View {
        AppCardScaffold(bundleID: AudioActivityService.discordBundle, name: "Discord", glow: NotchColors.discord, active: audio.discordMicInUse) {
            if audio.discordMicInUse { PulseDot(color: NotchColors.green) }
            if let badge { CountBadge(text: badge) }
            IconButton(symbol: "arrow.up.forward", size: 9, diameter: 18, tint: NotchColors.textSecondary, help: "Abrir o Discord") {
                audio.openDiscord()
            }
        } content: {
            if !audio.discordRunning {
                Text("Fechado. Clique na seta para abrir.").font(NotchFont.micro(1.05)).foregroundStyle(NotchColors.textTertiary).lineLimit(1)
            } else {
                HStack(spacing: 5) {
                    ControlButton(symbol: "mic.fill", help: "Alternar o microfone (⌘⇧M do Discord)", pulse: audio.discordPulse) { audio.send(.mute) }
                    ControlButton(symbol: "headphones", help: "Alternar o áudio (⌘⇧D do Discord)", pulse: audio.discordPulse) { audio.send(.deafen) }
                    Text(audio.lastDiscordAction ?? (audio.discordMicInUse ? "Mic em uso" : "Sem chamada"))
                        .font(NotchFont.micro(1.05))
                        .foregroundStyle(audio.discordMicInUse ? NotchColors.green : NotchColors.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .contentTransition(.opacity)
                        .animation(.easeOut(duration: 0.2), value: audio.lastDiscordAction)
                }
            }
        }
        .accessibilityLabel(audio.discordMicInUse ? "Discord, microfone em uso" : "Discord")
    }
}
