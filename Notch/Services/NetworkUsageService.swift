import SwiftUI
import Darwin

/// Quem está usando a internet, ping e teste de velocidade, com as ferramentas que já vêm no macOS
/// (nettop, ping e networkQuality). Vê só a quantidade de dados de cada app, nunca o conteúdo.
/// O consumo é medido só com a tela aberta; ping e velocidade, só quando a pessoa pede.
final class NetworkUsageService: ObservableObject {
    struct Group: Identifiable, Equatable {
        var owner: ProcessOwner
        var down = 0.0
        var up = 0.0
        /// Bytes desde que a tela foi aberta.
        var total = 0.0
        var id: String { owner.id }
    }

    struct Ping: Equatable {
        var average: Double
        var jitter: Double
        var loss: Double
        /// Tempo de cada sinal; vazio quando ele se perdeu.
        var times: [Double?] = []
    }
    struct Speed: Equatable { var down: Double; var up: Double }
    enum Test<Value: Equatable>: Equatable { case idle, running, done(Value), failed(String) }

    @Published private(set) var groups: [Group] = []
    @Published private(set) var measuring = false
    @Published private(set) var down = 0.0
    @Published private(set) var up = 0.0
    @Published private(set) var history: [Double] = []
    @Published private(set) var ping = Test<Ping>.idle
    @Published private(set) var speed = Test<Speed>.idle

    /// Quem passa na frente desliza até o lugar novo.
    static var listAnimation: Animation {
        MotionSettings.current.reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.86)
    }

    static let pingHost = "1.1.1.1"
    static let speedSeconds = 20.0
    private static let interval = 2.0
    /// O nettop termina sozinho depois de uns 2 minutos e é aberto de novo se a tela continuar à vista.
    /// Assim, se o Orbe for encerrado à força, ele não fica rodando para sempre.
    private static let samples = 60

    private var viewers = 0
    private var process: Process?
    private var reader: FileHandle?
    private var speedProcess: Process?
    private let queue = DispatchQueue(label: "notch.rede", qos: .utility)
    // Usados só na fila.
    private var pending = ""
    private var block: [(pid: pid_t, down: Double, up: Double)] = []
    private var blocks = 0
    private var flush: DispatchWorkItem?
    private var generation = 0

    func beginViewing() {
        viewers += 1
        guard process == nil else { return }
        groups = []; history = []; down = 0; up = 0; measuring = false
        start()
    }

    func endViewing() {
        viewers = max(0, viewers - 1)
        if viewers == 0 { stop() }
    }

    private func start() {
        // Sem um terminal, o nettop segura a saída por minutos; o pseudoterminal faz cada medida chegar na hora.
        var master: Int32 = 0, slave: Int32 = 0
        var size = winsize(ws_row: 200, ws_col: 200, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&master, &slave, nil, nil, &size) == 0 else { return }
        // Sem isto, outros programas abertos pelo Orbe herdariam o terminal e o nettop nunca terminaria.
        _ = fcntl(master, F_SETFD, FD_CLOEXEC)
        let output = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        let input = FileHandle(fileDescriptor: master, closeOnDealloc: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        p.arguments = ["-P", "-L", "\(Self.samples)", "-s", "\(Int(Self.interval))", "-x", "-d", "-J", "bytes_in,bytes_out"]
        p.standardOutput = output
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        try? output.close()
        process = p
        reader = input
        generation += 1
        let current = generation
        queue.async { self.pending = ""; self.block = []; self.blocks = 0 }
        input.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard !data.isEmpty else {
                h.readabilityHandler = nil
                DispatchQueue.main.async { self?.restart(current) }
                return
            }
            self?.queue.async { self?.receive(String(decoding: data, as: UTF8.self), current) }
        }
    }

    private func restart(_ ended: Int) {
        guard ended == generation, viewers > 0 else { return }
        process = nil
        reader = nil
        // Uma pausa curta evita ficar abrindo sem parar se ele falhar logo de cara.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, ended == self.generation, self.viewers > 0, self.process == nil else { return }
            self.start()
        }
    }

    private func stop() {
        generation += 1
        reader?.readabilityHandler = nil
        reader = nil
        if process?.isRunning == true { process?.terminate() }
        process = nil
        measuring = false
    }

    private func receive(_ text: String, _ current: Int) {
        pending += text
        var lines = pending.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        pending = lines.popLast().map(String.init) ?? ""
        for line in lines where !line.isEmpty {
            if line.hasPrefix(",bytes_in") { blocks += 1; block = []; continue }
            // "Nome do processo.123,entrada,saída,": o nome pode ter pontos e vírgulas, então lê do fim.
            let f = line.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count >= 4, let dIn = Double(f[f.count - 3]), let dOut = Double(f[f.count - 2]) else { continue }
            let name = f[0..<(f.count - 3)].joined(separator: ",")
            guard let dot = name.lastIndex(of: "."), let pid = pid_t(name[name.index(after: dot)...]) else { continue }
            block.append((pid, dIn, dOut))
        }
        flush?.cancel()
        // O primeiro bloco traz o acumulado de cada conexão, não o consumo de agora.
        guard blocks > 1 else { return }
        let work = DispatchWorkItem { [weak self] in self?.publish(current) }
        flush = work
        queue.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func publish(_ current: Int) {
        var sum: [String: Group] = [:]
        for row in block where row.down + row.up > 0 {
            let owner = ProcessOwner.of(row.pid)
            var g = sum[owner.id] ?? Group(owner: owner)
            g.down += row.down / Self.interval
            g.up += row.up / Self.interval
            g.total += row.down + row.up
            sum[owner.id] = g
        }
        block = []
        DispatchQueue.main.async {
            guard current == self.generation else { return }
            // Quem parou de usar continua na lista, com o total, em vez de sumir e voltar.
            var next = sum
            for old in self.groups {
                var g = next[old.id] ?? Group(owner: old.owner)
                g.total += old.total
                next[old.id] = g
            }
            withAnimation(Self.listAnimation) { self.groups = Array(next.values) }
            self.down = sum.values.reduce(0) { $0 + $1.down }
            self.up = sum.values.reduce(0) { $0 + $1.up }
            self.history = Array((self.history + [self.down + self.up]).suffix(40))
            self.measuring = true
        }
    }

    // MARK: - Ping

    func runPing() {
        guard ping != .running else { return }
        withAnimation(.easeOut(duration: 0.2)) { ping = .running }
        DispatchQueue.global(qos: .userInitiated).async {
            let text = ProcessUsageService.run("/sbin/ping", ["-n", "-c", "10", "-i", "0.2", "-t", "6", Self.pingHost]) ?? ""
            let result = Self.parsePing(text)
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                    self.ping = result.map { .done($0) } ?? .failed("Sem resposta da internet.")
                }
            }
        }
    }

    static func parsePing(_ text: String) -> Ping? {
        var loss = 100.0, times: [Double] = []
        var each = [Double?](repeating: nil, count: 10)
        for line in text.split(whereSeparator: \.isNewline) {
            if let seq = value(after: "icmp_seq=", in: line), let ms = value(after: "time=", in: line), each.indices.contains(Int(seq)) {
                each[Int(seq)] = ms
            } else if line.contains("packet loss"), let part = line.split(separator: ",").first(where: { $0.contains("packet loss") }) {
                loss = Double(part.split(separator: "%")[0].trimmingCharacters(in: .whitespaces)) ?? 100
            } else if line.hasPrefix("round-trip"), let values = line.split(separator: "=").last {
                times = values.split(separator: "/").compactMap { Double($0.trimmingCharacters(in: CharacterSet(charactersIn: " ms"))) }
            }
        }
        guard times.count == 4, loss < 100 else { return nil }
        return Ping(average: times[1], jitter: times[3], loss: loss, times: each)
    }

    private static func value(after key: String, in line: Substring) -> Double? {
        guard let r = line.range(of: key) else { return nil }
        return Double(line[r.upperBound...].prefix { $0.isNumber || $0 == "." })
    }

    // MARK: - Velocidade

    func runSpeed() {
        guard speed != .running else { return }
        withAnimation(.easeOut(duration: 0.2)) { speed = .running }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/networkQuality")
        p.arguments = ["-c", "-M", "\(Int(Self.speedSeconds))"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { speed = .failed("O teste não abriu."); return }
        speedProcess = p
        DispatchQueue.global(qos: .userInitiated).async {
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let result = Self.parseSpeed(data)
            DispatchQueue.main.async {
                self.speedProcess = nil
                withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                    self.speed = result.map { .done($0) } ?? .failed("Não deu para medir. Confira a conexão.")
                }
                if result != nil { OrbeState.shared.cheer(for: 2.5) }
            }
        }
    }

    static func parseSpeed(_ data: Data) -> Speed? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let down = json["dl_throughput"] as? Double, down > 0 else { return nil }
        return Speed(down: down / 1e6, up: (json["ul_throughput"] as? Double ?? 0) / 1e6)
    }

    /// Não deixa nada rodando depois que o Orbe fecha.
    func shutdown() {
        stop()
        if speedProcess?.isRunning == true { speedProcess?.terminate() }
    }
}
