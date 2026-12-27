import Foundation

/// Keeps one plugin running while any of its widgets is on screen, and publishes what it draws.
/// Used on the main thread only.
final class PluginRuntime: ObservableObject {
    /// Last interface of each size. It stays after the process ends, so reopening the panel never flashes empty.
    @Published private(set) var trees: [String: PluginNode] = [:]
    @Published private(set) var failure: String?
    /// The process crashed or froze. It only starts again when the user asks.
    @Published private(set) var halted = false

    let manifest: PluginManifest
    private let source: String
    private let policy: PluginNetworkPolicy
    private let executable: URL
    private let timeout: TimeInterval
    private let grace: TimeInterval
    private let save: ([String: String]) -> Void
    private var storage: PluginStorage
    private var process: PluginProcess?
    private var fetcher: PluginFetcher?
    private var viewers: [String: Int] = [:]
    private var refresh: Timer?
    private var stopWork: DispatchWorkItem?

    /// - Parameters:
    ///   - approvedHosts: domains accepted by the user. A domain must also be in the manifest to be reachable.
    ///   - executable: binary that enters `PluginHost.run()` when it receives `PluginHost.argument`.
    ///   - grace: how long the process survives after the last widget leaves the screen.
    init(package: PluginPackage, approvedHosts: [String], storage: [String: String], executable: URL,
         timeout: TimeInterval = 3, grace: TimeInterval = 2, save: @escaping ([String: String]) -> Void) {
        manifest = package.manifest
        source = package.source
        policy = PluginNetworkPolicy(hosts: Set(package.manifest.hosts).intersection(approvedHosts))
        self.executable = executable
        self.timeout = timeout
        self.grace = grace
        self.save = save
        self.storage = PluginStorage(storage)
    }

    deinit { shutDown() }

    var isRunning: Bool { process != nil }
    var stored: [String: String] { storage.values }

    // MARK: - Widget life cycle

    func show(size: String) {
        stopWork?.cancel()
        viewers[size, default: 0] += 1
        if process == nil { start() } else if viewers[size] == 1 { process?.send(.render(size: size)) }
    }

    func hide(size: String) {
        guard let count = viewers[size] else { return }
        viewers[size] = count > 1 ? count - 1 : nil
        guard viewers.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in self?.shutDown() }
        stopWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + grace, execute: work)
    }

    func perform(action: String, payload: String?) {
        process?.send(.event(action, value: payload))
    }

    func retry() {
        shutDown()
        halted = false
        failure = nil
        if !viewers.isEmpty { start() }
    }

    func shutDown() {
        stopWork?.cancel()
        refresh?.invalidate()
        refresh = nil
        fetcher?.cancel()
        fetcher = nil
        process?.stop()
        process = nil
    }

    // MARK: - Process

    private func start() {
        guard !halted else { return }
        let process = PluginProcess(executable: executable, arguments: [PluginHost.argument], timeout: timeout)
        process.onMessage = { [weak self, weak process] message in
            guard let self, let process, self.process === process else { return }
            self.receive(message)
        }
        process.onEnd = { [weak self, weak process] ending in
            guard let self, let process, self.process === process else { return }
            self.ended(ending)
        }
        self.process = process
        fetcher = PluginFetcher(policy: policy)
        failure = nil
        process.start()
        process.send(.load(source: source, storage: storage.values))
        for size in viewers.keys.sorted() { process.send(.render(size: size)) }
        process.send(.event("refresh"))

        if let seconds = manifest.refreshSeconds {
            let timer = Timer(timeInterval: TimeInterval(seconds), repeats: true) { [weak self] _ in self?.process?.send(.event("refresh")) }
            timer.tolerance = TimeInterval(seconds) * 0.1
            RunLoop.main.add(timer, forMode: .common)
            refresh = timer
        }
    }

    private func ended(_ ending: PluginProcess.Ending) {
        shutDown()
        halted = true
        switch ending {
        case .timedOut: failure = "O plugin travou e foi encerrado."
        case .flooded: failure = "O plugin enviou dados demais e foi encerrado."
        // Keeps a more specific message when the plugin process sent one before leaving.
        case .crashed, .stopped: failure = failure ?? "O plugin parou de funcionar."
        }
    }

    private func receive(_ message: PluginMessage) {
        switch message.kind {
        case .tree:
            guard let size = message.size, manifest.sizes.contains(size), let json = message.tree else { return }
            do {
                let node = try PluginNode.parse(json)
                if trees[size] != node { trees[size] = node }
                if failure != nil { failure = nil }
            } catch {
                failure = error.localizedDescription
            }
        case .store:
            guard let key = message.key else { return }
            if storage.apply(key: key, value: message.value) { save(storage.values) }
        case .fetch:
            guard let id = message.id else { return }
            let target = process
            fetcher?.fetch(message) { result in
                switch result {
                case .success(let response): target?.send(.response(id: id, status: response.status, body: response.body))
                case .failure(let error): target?.send(.response(id: id, error: error.message))
                }
            }
        case .failure:
            failure = String((message.text ?? "Erro desconhecido.").prefix(300))
        case .log:
            #if DEBUG
            NSLog("[plugin %@] %@", manifest.id, message.text ?? "")
            #endif
            break
        case .done:
            break
        }
    }
}
