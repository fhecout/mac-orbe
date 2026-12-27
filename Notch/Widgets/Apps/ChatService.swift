import AppKit
import SwiftUI

/// Pergunta ao ChatGPT sem sair do notch, pelo Codex (a ferramenta oficial de linha de comando da OpenAI),
/// que usa o login que a própria pessoa fez nele. O Mac Orbe não lê esse login nem guarda as conversas:
/// só entrega a pergunta ao Codex e mostra a resposta. Sem o Codex instalado, vale o jeito antigo (copiar e abrir o app).
final class ChatService: ObservableObject {
    enum Phase: Equatable { case idle, thinking, answer(String), failed(String) }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var question = ""
    /// Caminho do Codex neste Mac, quando existe.
    @Published private(set) var codexPath: String?

    private let settings: AppSettings
    private let activities: ActivityManager
    private var process: Process?
    private var searchPath = ""
    private var timeout: DispatchWorkItem?
    /// Avisa o painel de que a altura mudou.
    var onLayout: (() -> Void)?

    init(settings: AppSettings, activities: ActivityManager) {
        self.settings = settings
        self.activities = activities
    }

    var expanded: Bool { phase != .idle }
    var available: Bool { codexPath != nil }

    /// Procura o Codex nas pastas do PATH do terminal da pessoa. Não executa o Codex.
    func locate() {
        DispatchQueue.global(qos: .utility).async {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            var dirs = ["\(home)/.npm-global/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin",
                        "\(home)/.bun/bin", "\(home)/.volta/bin", "/usr/bin", "/bin"]
            if let shell = Self.loginPath() { dirs = shell.split(separator: ":").map(String.init) + dirs }
            var seen = Set<String>()
            dirs = dirs.filter { !$0.isEmpty && seen.insert($0).inserted }
            let found = dirs.map { $0 + "/codex" }.first { FileManager.default.isExecutableFile(atPath: $0) }
            DispatchQueue.main.async {
                self.searchPath = dirs.joined(separator: ":")
                self.codexPath = found
            }
        }
    }

    /// PATH do shell de login, para achar o Codex e o Node instalados pelo npm, Homebrew ou nvm.
    private static func loginPath() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lic", "printf '\\n__ORBE__%s\\n' \"$PATH\""]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 6, execute: killer)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        let text = String(data: data, encoding: .utf8) ?? ""
        return text.components(separatedBy: "\n").last { $0.hasPrefix("__ORBE__") }.map { String($0.dropFirst(8)) }
    }

    func ask(_ text: String) {
        guard let codex = codexPath else { return }
        cancel()
        question = text
        set(.thinking)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("orbe-chat-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let answerFile = dir.appendingPathComponent("resposta.txt")
        let prompt = """
        Você está respondendo dentro de um painel pequeno no topo da tela de um Mac. Responda no idioma da pergunta, \
        em texto simples, sem markdown e sem títulos, direto ao ponto e em poucas frases. Não rode comandos e não leia arquivos.

        Pergunta: \(text)
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: codex)
        // Pasta vazia e modo somente leitura: o Codex não tem o que alterar. "--ephemeral" não guarda a sessão em disco.
        p.arguments = ["exec", "--skip-git-repo-check", "--ephemeral", "--sandbox", "read-only", "--color", "never",
                       "-C", dir.path, "-o", answerFile.path, prompt]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = searchPath
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { [weak self] proc in
            let answer = (try? String(contentsOf: answerFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            try? FileManager.default.removeItem(at: dir)
            DispatchQueue.main.async {
                guard let self, self.process === proc else { return }
                self.process = nil
                self.timeout?.cancel()
                if proc.terminationStatus == 0, !answer.isEmpty {
                    self.set(.answer(String(answer.prefix(6000))))
                    self.announce()
                } else {
                    self.set(.failed("O Codex não respondeu. Abra o Codex uma vez e confira se a sua conta está conectada."))
                }
            }
        }
        do {
            try p.run()
            process = p
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.process === p else { return }
                self.process = nil
                p.terminate()
                self.set(.failed("Demorou mais de dois minutos e eu parei de esperar."))
            }
            timeout = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 120, execute: work)
        } catch {
            try? FileManager.default.removeItem(at: dir)
            set(.failed("Não consegui iniciar o Codex."))
        }
    }

    /// Se a pessoa fechou o painel enquanto esperava, a resposta chega como um aviso.
    private func announce() {
        guard !AppEnvironment.shared.manager.state.isOpenFamily else { return }
        activities.post(TemporaryActivity(
            symbol: "bubble.left.fill", tint: .white, title: "ChatGPT respondeu", subtitle: question,
            actionTitle: "Ler", action: { AppEnvironment.shared.manager.open(pin: true) },
            duration: 8, icon: AppIdentity.icon(bundleID: ChatGPTCard.bundle)))
    }

    func cancel() {
        timeout?.cancel(); timeout = nil
        let p = process
        process = nil
        p?.terminate()
    }

    func dismiss() {
        cancel()
        question = ""
        set(.idle)
    }

    private func set(_ new: Phase) {
        let resize = (new == .idle) != (phase == .idle)
        if resize {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) { phase = new; onLayout?() }
        } else {
            withAnimation(.easeOut(duration: 0.2)) { phase = new }
        }
    }
}

/// Resposta do ChatGPT, por cima da página de widgets, para caber um texto de verdade.
struct ChatAnswerSheet: View {
    @ObservedObject private var chat = AppEnvironment.shared.chat
    @State private var copied = false
    @State private var followUp = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                if let icon = AppIdentity.icon(bundleID: ChatGPTCard.bundle) {
                    Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit).frame(width: 18, height: 18)
                }
                Text(chat.question).font(NotchFont.title(0.95)).foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 6)
                if case .answer(let text) = chat.phase {
                    PillButton(title: copied ? "Copiado" : "Copiar", symbol: copied ? "checkmark" : "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
                    }
                }
                IconButton(symbol: "xmark", size: 10, diameter: 22, help: chat.phase == .thinking ? "Cancelar" : "Fechar a resposta") {
                    chat.dismiss()
                }
            }
            Group {
                switch chat.phase {
                case .thinking:
                    HStack(spacing: 8) {
                        OrbeFigure(width: 22, mood: .busy)
                        ThinkingDots()
                        Text("Pensando").font(NotchFont.body()).foregroundStyle(NotchColors.textSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                case .answer(let text):
                    ScrollView(.vertical, showsIndicators: true) {
                        Text(text)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.white.opacity(0.92))
                            .lineSpacing(2.5)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.trailing, 6)
                    }
                case .failed(let reason):
                    Text(reason).font(NotchFont.body()).foregroundStyle(NotchColors.orange)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                case .idle:
                    EmptyView()
                }
            }
            if chat.phase != .thinking {
                HStack(spacing: 4) {
                    TextField("Outra pergunta", text: $followUp)
                        .textFieldStyle(.plain).font(NotchFont.caption()).focused($focused)
                        .onSubmit(send)
                    if !followUp.isEmpty {
                        Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 15)).foregroundStyle(.white) }
                            .buttonStyle(PressableStyle(scale: 0.85))
                    }
                }
                .padding(.leading, 10).padding(.trailing, 5).frame(height: 26)
                .background(Capsule().fill(Color.white.opacity(focused ? 0.14 : 0.08)))
                .onTapGesture {
                    AppEnvironment.shared.manager.panel?.makeKey()
                    focused = true
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: NotchSpacing.cardRadius, style: .continuous).fill(NotchColors.widget))
        .overlay(RoundedRectangle(cornerRadius: NotchSpacing.cardRadius, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.75))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Resposta do ChatGPT")
    }

    private func send() {
        let text = followUp.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        followUp = ""
        chat.ask(text)
    }
}

private struct ThinkingDots: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.4)) { ctx in
            let step = Int(ctx.date.timeIntervalSinceReferenceDate / 0.4) % 3
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(Color.white.opacity(i == step ? 0.95 : 0.3)).frame(width: 4, height: 4)
                }
            }
        }
    }
}
