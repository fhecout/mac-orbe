import SwiftUI

/// Cada pasta de configuração do Claude Code (~/.claude, ~/.claude-pessoal…) tem o próprio limite.
struct UsageAccount: Identifiable, Equatable {
    let folder: URL

    var id: String { String(folder.lastPathComponent.dropFirst()) }
    var label: String { id == "claude" ? "padrão" : String(id.dropFirst("claude-".count)) }
    var settingsFile: URL { folder.appendingPathComponent("settings.json").resolvingSymlinksInPath() }
}

/// O que o notch e o widget mostram, venha de uma conta do Claude Code ou de outro agente.
struct UsageSource: Identifiable, Equatable {
    let id: String
    let name: String
    let label: String?
    let logo: String

    init(_ account: UsageAccount) {
        id = account.id
        name = "Claude Code"
        label = account.label
        logo = "logo-claude"
    }

    init(_ agent: UsageAgent) {
        id = agent.id
        name = agent.name
        label = nil
        logo = "logo-\(agent.id)"
    }

    var fullName: String { [name, label].compactMap { $0 }.joined(separator: " ") }
}

final class UsageService: ObservableObject {
    @Published private(set) var accounts: [UsageAccount] = []
    @Published private(set) var visible: [UsageSource] = []
    @Published private(set) var readings: [String: UsageReading] = [:]
    @Published private(set) var errors: [String: String] = [:]
    @Published private(set) var missingAgents: Set<UsageAgent> = []
    /// Quando cada leitura chegou.
    @Published private(set) var updatedAt: [String: Date] = [:]
    var onVisible: (() -> Void)?
    private var clock: Timer?

    private static let refreshInterval: TimeInterval = 15 * 60
    /// O Claude responde sem gastar limite, então dá para perguntar mais vezes.
    private static let claudeInterval: TimeInterval = 5 * 60

    private let settings: AppSettings
    private let folder = AppPaths.folder("uso")
    private var connected: [UsageAccount] = []
    private var locator: CommandLocator?
    private var lastAttempt: [UsageAgent: Date] = [:]
    private var running: Set<UsageAgent> = []
    private var claudeAttempt: [String: Date] = [:]
    private var claudeRunning: Set<String> = []
    private var refreshTimer: Timer?
    private var watcher: DispatchSourceFileSystemObject?
    private var expiry: Timer?
    private var scriptURL: URL { folder.appendingPathComponent("claude-statusline.sh") }

    init(settings: AppSettings) { self.settings = settings }

    func start() {
        // Antes do sync: anel criado vazio pode travar em zero durante o ensaio do painel.
        load()
        sync()
        locateAgents()
        // Sem leitura nova nada muda sozinho: o relógio faz a idade do número aparecer.
        let tick = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            guard let self, !self.visible.isEmpty else { return }
            self.objectWillChange.send()
        }
        tick.tolerance = 10
        RunLoop.main.add(tick, forMode: .common)
        clock = tick
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in self?.load() }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
        watcher = source
    }

    func setEnabled(_ account: UsageAccount, _ on: Bool) {
        settings.usageAccounts.removeAll { $0 == account.id }
        if on { settings.usageAccounts.append(account.id) }
        sync()
    }

    func setEnabled(_ agent: UsageAgent, _ on: Bool) {
        settings.usageAgents.removeAll { $0 == agent.id }
        if on { settings.usageAgents.append(agent.id) }
        lastAttempt[agent] = nil
        sync()
    }

    func sync() {
        syncAccounts()
        for agent in UsageAgent.allCases where !isEnabled(agent) {
            readings[agent.id] = nil
            errors[agent.id] = nil
        }
        visible = connected.map(UsageSource.init) + enabledAgents.map(UsageSource.init)
        onVisible?()
        scheduleRefresh()
        refreshAgents(olderThan: Self.refreshInterval)
        refreshClaude(olderThan: Self.claudeInterval)
    }

    private func syncAccounts() {
        accounts = Self.discover()
        let chosen = accounts.filter { settings.usageAccounts.contains($0.id) }
        let turnedOff = connected.filter { !chosen.contains($0) }
        // O settings.json pode ter chave de API: só abre o das contas ligadas e o das que acabaram de ser desligadas.
        for account in chosen + turnedOff {
            errors[account.id] = nil
            do { try apply(account, on: chosen.contains(account)) } catch { errors[account.id] = Self.message(for: error) }
        }
        connected = chosen
    }

    // MARK: - Agentes consultados por comando

    private var enabledAgents: [UsageAgent] {
        UsageAgent.allCases.filter { isEnabled($0) && !missingAgents.contains($0) }
    }

    func isEnabled(_ agent: UsageAgent) -> Bool { settings.usageAgents.contains(agent.id) }

    func locateAgents() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let locator = CommandLocator.load()
            let missing = Set(UsageAgent.allCases.filter { locator.find($0.executable) == nil })
            DispatchQueue.main.async {
                guard let self else { return }
                self.locator = locator
                self.missingAgents = missing
                self.sync()
            }
        }
    }

    /// Pergunta o total de cada conta ligada, para o número não depender de usar o terminal.
    func refreshClaude(olderThan age: TimeInterval) {
        guard let locator, let path = locator.find("claude") else { return }
        for account in connected where !claudeRunning.contains(account.id)
            && Date().timeIntervalSince(claudeAttempt[account.id] ?? .distantPast) >= age {
            claudeRunning.insert(account.id)
            claudeAttempt[account.id] = Date()
            var command = AgentCommand(executable: URL(fileURLWithPath: path), arguments: ClaudeUsageAnswer.arguments,
                                       searchPath: locator.searchPath, input: ClaudeUsageAnswer.input,
                                       isAnswer: ClaudeUsageAnswer.isAnswer, timeout: 40)
            // Na conta padrão a variável fica de fora: com ela o Claude Code procura outro login.
            if account.id != "claude" { command.environment = ["CLAUDE_CONFIG_DIR": account.folder.path] }
            let request = command
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let result = Result { try ClaudeUsageAnswer.reading(from: request.run()) }
                DispatchQueue.main.async { self?.finish(account, result) }
            }
        }
    }

    private func finish(_ account: UsageAccount, _ result: Result<UsageReading, Error>) {
        claudeRunning.remove(account.id)
        guard connected.contains(account) else { return }
        // Se falhar, fica valendo o que a status line entregar.
        guard case .success(let reading) = result else { return }
        readings[account.id] = reading
        updatedAt[account.id] = Date()
        scheduleExpiry()
    }

    func refreshAgents(olderThan age: TimeInterval) {
        for agent in enabledAgents where Date().timeIntervalSince(lastAttempt[agent] ?? .distantPast) >= age { refresh(agent) }
    }

    private func refresh(_ agent: UsageAgent) {
        guard !running.contains(agent), let locator, let path = locator.find(agent.executable) else { return }
        running.insert(agent)
        lastAttempt[agent] = Date()
        let command = AgentCommand(executable: URL(fileURLWithPath: path), arguments: agent.arguments,
                                   searchPath: locator.searchPath, input: agent.input, isAnswer: agent.isAnswer)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Result { try agent.reading(from: command.run()) }
            DispatchQueue.main.async { self?.finish(agent, result) }
        }
    }

    private func finish(_ agent: UsageAgent, _ result: Result<UsageReading, Error>) {
        running.remove(agent)
        guard isEnabled(agent) else { return }
        switch result {
        case .success(let reading):
            readings[agent.id] = reading
            updatedAt[agent.id] = Date()
            errors[agent.id] = nil
            scheduleExpiry()
        case .failure(let error):
            errors[agent.id] = Self.message(for: error, agent: agent)
        }
    }

    private func scheduleRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        guard !enabledAgents.isEmpty || !connected.isEmpty else { return }
        let timer = Timer(timeInterval: Self.claudeInterval, repeats: true) { [weak self] _ in
            self?.refreshAgents(olderThan: Self.refreshInterval - 60)
            self?.refreshClaude(olderThan: Self.claudeInterval - 60)
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private static func message(for error: Error, agent: UsageAgent) -> String {
        switch error {
        case AgentCommand.Failure.timedOut: return "Demorou para responder. O Mac Orbe tenta de novo mais tarde."
        case is AgentCommand.Failure: return "Não respondeu. Abra o \(agent.name) no terminal e confira se a sua conta está conectada."
        default: return "Não informou o limite do plano. Confira se a sua conta está conectada no \(agent.name)."
        }
    }

    // MARK: - Leituras

    func eraseReadings() {
        for url in files() { try? FileManager.default.removeItem(at: url) }
        readings = [:]
        updatedAt = [:]
    }

    /// Vazia depois da renovação, porque o número antigo deixa de valer.
    func window(_ source: UsageSource, _ kind: UsageWindow.Kind) -> UsageWindow? {
        readings[source.id]?[kind].flatMap { $0.resetsAt > Date() ? $0 : nil }
    }

    /// O Claude Code omite a janela que renovou. Sem a lista fixa, o anel passaria a mostrar a semana no lugar das 5 horas.
    func kinds(of source: UsageSource) -> [UsageWindow.Kind] {
        if UsageAgent(rawValue: source.id) == nil { return [.fiveHours, .week] }
        return readings[source.id]?.windows.map(\.kind) ?? [.week]
    }

    func mainKind(of source: UsageSource) -> UsageWindow.Kind { kinds(of: source).first ?? .week }

    var itemWidth: CGFloat { NotchSpacing.usageRing + (settings.usagePercent ? NotchSpacing.usagePercent : 0) }

    var sideWidth: CGFloat { CGFloat((visible.count + 1) / 2) * itemWidth }

    // MARK: - Idade do número

    /// Os outros agentes são consultados a cada 15 minutos; o Claude Code avisa enquanto é usado.
    func isStale(_ source: UsageSource) -> Bool {
        guard let date = updatedAt[source.id] else { return false }
        return Date().timeIntervalSince(date) > (UsageAgent(rawValue: source.id) == nil ? 10 * 60 : 20 * 60)
    }

    func ageText(_ source: UsageSource) -> String? {
        guard let date = updatedAt[source.id] else { return nil }
        let minutes = max(0, Int(Date().timeIntervalSince(date) / 60))
        if minutes < 1 { return "Atualizado agora" }
        return minutes < 60 ? "Atualizado há \(minutes) min" : "Atualizado há \(minutes / 60) h"
    }

    /// Cinza quando o número está velho, para não parecer o atual.
    func tint(_ source: UsageSource, _ window: UsageWindow) -> Color {
        isStale(source) ? Color.gray : window.tint
    }

    private static func message(for error: Error) -> String {
        error is JSONFieldEditor.Failure ? "O settings.json desta conta não pôde ser lido. Confira o arquivo e tente de novo." : error.localizedDescription
    }

    private static func discover() -> [UsageAccount] {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let names = (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []
        return names.filter { $0 == ".claude" || $0.hasPrefix(".claude-") }.sorted()
            .map { UsageAccount(folder: home.appendingPathComponent($0, isDirectory: true)) }
            // "projects" só existe em pasta de configuração que o Claude Code já usou.
            .filter { FileManager.default.fileExists(atPath: $0.folder.appendingPathComponent("projects").path) }
    }

    private func apply(_ account: UsageAccount, on: Bool) throws {
        let statusLine = ClaudeStatusLine(scriptPath: scriptURL.path, accountID: account.id)
        let file = account.settingsFile
        let exists = FileManager.default.fileExists(atPath: file.path)
        let current = exists ? try Data(contentsOf: file) : Data("{}\n".utf8)

        if on { try installScript() }
        let updated = on ? try statusLine.connect(to: current) : try statusLine.disconnect(from: current)
        guard updated != current else { return }

        let permissions = exists ? try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] : nil
        if on, exists {
            try write(current, to: account.folder.appendingPathComponent("settings.json.antes-do-orbe"), permissions: permissions)
        }
        try write(updated, to: file, permissions: permissions)
    }

    /// O script fica fora do app para a status line continuar funcionando se o Mac Orbe mudar de pasta.
    private func installScript() throws {
        guard let source = Bundle.main.url(forResource: "claude-statusline", withExtension: "sh") else { throw CocoaError(.fileNoSuchFile) }
        try write(Data(contentsOf: source), to: scriptURL, permissions: 0o755)
    }

    private func write(_ data: Data, to url: URL, permissions: Any?) throws {
        try data.write(to: url, options: .atomic)
        if let permissions { try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path) }
    }

    private func files() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasPrefix(".") }
    }

    private func load() {
        var next = readings
        for url in files() {
            guard let data = try? Data(contentsOf: url), let reading = try? ClaudeRateLimits.reading(from: data) else { continue }
            let id = url.deletingPathExtension().lastPathComponent
            next[id] = readings[id].map(reading.merged) ?? reading
            // O script grava o arquivo a cada status line, então a data dele é a da última notícia.
            if let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               date > (updatedAt[id] ?? .distantPast) {
                updatedAt[id] = date
            }
        }
        if next != readings { readings = next }
        scheduleExpiry()
    }

    private func scheduleExpiry() {
        expiry?.invalidate()
        let resets = readings.values.flatMap(\.windows).map(\.resetsAt)
        guard let next = resets.filter({ $0 > Date() }).min() else { return }
        let timer = Timer(fire: next.addingTimeInterval(1), interval: 0, repeats: false) { [weak self] _ in
            self?.objectWillChange.send()
            self?.scheduleExpiry()
        }
        RunLoop.main.add(timer, forMode: .common)
        expiry = timer
    }
}
