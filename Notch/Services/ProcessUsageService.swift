import AppKit
import SwiftUI
import Darwin

/// Quanto cada aplicativo usa de processador e memória. Só mede com a tela de desempenho aberta.
final class ProcessUsageService: ObservableObject {
    struct Item: Identifiable, Equatable {
        var pid: pid_t
        var name: String
        /// Fração do Mac inteiro: 1 é o processador todo ocupado.
        var cpu: Double
        var memory: Double
        var id: pid_t { pid }
    }

    struct Group: Identifiable, Equatable {
        var owner: ProcessOwner
        var cpu: Double
        var memory: Double
        var items: [Item]
        var id: String { owner.id }
    }

    enum Pressure: Int32 { case normal = 1, warning = 2, critical = 4 }

    @Published private(set) var groups: [Group] = []
    /// A primeira medida de CPU precisa de duas leituras; antes disso não há número para mostrar.
    @Published private(set) var hasCPU = false
    @Published private(set) var pressure = Pressure.normal
    @Published private(set) var swapGB = 0.0

    private let settings: AppSettings
    private let queue = DispatchQueue(label: "notch.processos", qos: .utility)
    private var timer: Timer?
    private var viewers = 0
    private var busy = false
    // Usados só na fila.
    private var lastCPU: [pid_t: Double] = [:]
    private var lastDate: Date?
    private var owners: [pid_t: (path: String, owner: ProcessOwner)] = [:]

    init(settings: AppSettings) { self.settings = settings }

    func beginViewing() {
        viewers += 1
        guard timer == nil else { return }
        hasCPU = false
        queue.async { self.lastCPU = [:]; self.lastDate = nil }
        sample()
        // A segunda leitura vem logo, para a lista de CPU não demorar a aparecer.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in if self?.timer != nil { self?.sample() } }
        let interval = settings.ecoMode ? 5 : max(2, settings.refreshInterval)
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.sample() }
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func endViewing() {
        viewers = max(0, viewers - 1)
        guard viewers == 0 else { return }
        timer?.invalidate()
        timer = nil
    }

    private func sample() {
        guard !busy else { return }
        busy = true
        queue.async { [weak self] in
            guard let self else { return }
            let result = self.read()
            let pressure = Self.readPressure(), swap = Self.readSwap()
            DispatchQueue.main.async {
                self.busy = false
                guard let result else { return }
                withAnimation(NetworkUsageService.listAnimation) {
                    self.groups = result.groups
                    if result.hasCPU { self.hasCPU = true }
                }
                if pressure != self.pressure { self.pressure = pressure }
                if swap != self.swapGB { self.swapGB = swap }
            }
        }
    }

    private func read() -> (groups: [Group], hasCPU: Bool)? {
        // O `ps` do macOS enxerga também os processos do sistema, que um app comum não pode medir direto.
        guard let text = Self.run("/bin/ps", ["-Axo", "pid=,time=,rss="]) else { return nil }
        let now = Date()
        let elapsed = lastDate.map { now.timeIntervalSince($0) } ?? 0
        let cores = Double(max(1, ProcessInfo.processInfo.activeProcessorCount))
        var cpuNow: [pid_t: Double] = [:]
        var groups: [String: Group] = [:]
        var seen: [pid_t: (path: String, owner: ProcessOwner)] = [:]

        for line in text.split(separator: "\n") {
            let f = line.split(separator: " ", omittingEmptySubsequences: true)
            guard f.count >= 3, let pid = pid_t(f[0]), let rss = Double(f[2]) else { continue }
            let total = Self.seconds(String(f[1]))
            cpuNow[pid] = total
            var cpu = 0.0
            if elapsed > 0.2, let before = lastCPU[pid] { cpu = max(0, total - before) / elapsed / cores }

            let path = ProcessOwner.path(of: pid) ?? ""
            let owner: ProcessOwner
            if let known = owners[pid], known.path == path { owner = known.owner } else { owner = ProcessOwner.of(pid) }
            seen[pid] = (path, owner)

            let item = Item(pid: pid, name: path.isEmpty ? ProcessOwner.name(of: pid) : (path as NSString).lastPathComponent, cpu: cpu, memory: Self.footprint(pid) ?? rss * 1024)
            var g = groups[owner.id] ?? Group(owner: owner, cpu: 0, memory: 0, items: [])
            g.cpu += item.cpu
            g.memory += item.memory
            g.items.append(item)
            groups[owner.id] = g
        }
        let hasCPU = elapsed > 0.2 && !lastCPU.isEmpty
        lastCPU = cpuNow
        lastDate = now
        owners = seen
        return (Array(groups.values), hasCPU)
    }

    /// Memória como o Monitor de Atividade mostra. Só vale para processos da própria pessoa.
    private static func footprint(_ pid: pid_t) -> Double? {
        var info = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return ok == 0 ? Double(info.ri_phys_footprint) : nil
    }

    /// "1-02:03:04.05", "98:18.22" ou "0:00.07" em segundos.
    static func seconds(_ text: String) -> Double {
        var rest = text, days = 0.0
        if let dash = rest.firstIndex(of: "-") {
            days = Double(rest[..<dash]) ?? 0
            rest = String(rest[rest.index(after: dash)...])
        }
        return days * 86_400 + rest.split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
    }

    private static func readPressure() -> Pressure {
        var value: Int32 = 1
        var size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &value, &size, nil, 0)
        return Pressure(rawValue: value) ?? .normal
    }

    private static func readSwap() -> Double {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 ? Double(usage.xsu_used) / 1e9 : 0
    }

    static func run(_ tool: String, _ arguments: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        // Com o Mac em português, o ps escreveria os segundos com vírgula.
        p.environment = ["LC_ALL": "C"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    static func size(_ bytes: Double) -> String {
        bytes >= 1e9 ? String(format: "%.1f GB", locale: .current, bytes / 1e9) : String(format: "%.0f MB", bytes / 1e6)
    }
}
