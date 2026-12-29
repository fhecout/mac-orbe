import AppKit
import CoreAudio
import AudioToolbox

/// Saída, microfone e o volume de cada aplicativo.
/// Trocar aparelho e volume geral usa o próprio macOS e não pede permissão. O volume por aplicativo pede
/// a gravação do áudio do sistema na primeira vez que a pessoa mexe nele (veja AppVolumeTap).
final class AudioMixerService: ObservableObject {
    struct Device: Identifiable, Equatable {
        var id: AudioObjectID
        var uid: String
        var name: String
        var symbol: String
    }

    struct Side: Equatable {
        var devices: [Device] = []
        var current: AudioObjectID = 0
        /// Vazio quando o aparelho não deixa ajustar (algumas telas e interfaces de áudio).
        var volume: Double?
        var muted = false
        var canMute = false
        var device: Device? { devices.first { $0.id == current } }
    }

    struct App: Identifiable, Equatable {
        var owner: ProcessOwner
        var processes: [AudioObjectID]
        var playing: Bool
        var id: String { owner.id }
    }

    enum AppState { case normal, waiting, noSound, controlling }

    @Published private(set) var output = Side()
    @Published private(set) var input = Side()
    @Published private(set) var apps: [App] = []
    /// Aplicativos com o microfone aberto agora.
    @Published private(set) var listening: [ProcessOwner] = []
    /// Volume escolhido por aplicativo; quem não está aqui toca em 100%.
    @Published private(set) var volumes: [String: Double]
    /// Apps silenciados pelo botão, sem perder o volume escolhido.
    @Published private(set) var mutedApps: Set<String> = []
    @Published private(set) var states: [String: AppState] = [:]

    static let maximum = 1.5
    private static let key = "appVolumes"
    private var viewers = 0
    private var timer: Timer?
    private var systemListeners: [AudioListener] = []
    private var deviceListeners: [AudioListener] = []
    private var processListeners: [AudioObjectID: AudioListener] = [:]
    private var taps: [String: AppVolumeTap] = [:]
    /// O som de algum app já chegou nesta execução: a permissão existe.
    private var trusted = false
    private var stopWork: [String: DispatchWorkItem] = [:]

    init() {
        volumes = (UserDefaults.standard.dictionary(forKey: Self.key) as? [String: Double]) ?? [:]
    }

    /// Só fica de olho no sistema quando há algum volume escolhido para aplicar.
    func start() {
        if !volumes.isEmpty { watchSystem(); refreshApps() }
    }

    func beginViewing() {
        viewers += 1
        watchSystem()
        refreshDevices()
        refreshApps()
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refreshApps() }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func endViewing() {
        viewers = max(0, viewers - 1)
        guard viewers == 0 else { return }
        timer?.invalidate()
        timer = nil
        deviceListeners = []
        if volumes.isEmpty, mutedApps.isEmpty { systemListeners = [] }
    }

    private func watchSystem() {
        guard systemListeners.isEmpty else { return }
        systemListeners = [
            AudioListener(AudioObject.system, AudioObject.address(kAudioHardwarePropertyDevices)) { [weak self] in self?.devicesChanged() },
            AudioListener(AudioObject.system, AudioObject.address(kAudioHardwarePropertyDefaultOutputDevice)) { [weak self] in self?.devicesChanged() },
            AudioListener(AudioObject.system, AudioObject.address(kAudioHardwarePropertyDefaultInputDevice)) { [weak self] in self?.devicesChanged() },
            AudioListener(AudioObject.system, AudioObject.address(kAudioHardwarePropertyProcessObjectList)) { [weak self] in self?.refreshApps() },
        ]
    }

    private func devicesChanged() {
        if viewers > 0 { refreshDevices() }
        syncTaps()
    }

    // MARK: - Aparelhos

    private func refreshDevices() {
        output = side(kAudioDevicePropertyScopeOutput, kAudioHardwarePropertyDefaultOutputDevice)
        input = side(kAudioDevicePropertyScopeInput, kAudioHardwarePropertyDefaultInputDevice)
        var list: [AudioListener] = []
        for (side, scope) in [(output, kAudioDevicePropertyScopeOutput), (input, kAudioDevicePropertyScopeInput)] where side.current != 0 {
            for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
                let a = AudioObject.address(selector, scope)
                if AudioObject.has(side.current, a) { list.append(AudioListener(side.current, a) { [weak self] in self?.refreshLevels() }) }
            }
        }
        deviceListeners = list
    }

    private func refreshLevels() {
        var o = output, i = input
        readLevels(&o, kAudioDevicePropertyScopeOutput)
        readLevels(&i, kAudioDevicePropertyScopeInput)
        if o != output { output = o }
        if i != input { input = i }
    }

    private func side(_ scope: AudioObjectPropertyScope, _ selector: AudioObjectPropertySelector) -> Side {
        var s = Side()
        s.current = AudioObject.read(AudioObject.system, AudioObject.address(selector), AudioObjectID(0)) ?? 0
        for id in AudioObject.ids(AudioObject.system, AudioObject.address(kAudioHardwarePropertyDevices)) {
            guard !AudioObject.ids(id, AudioObject.address(kAudioDevicePropertyStreams, scope)).isEmpty,
                  let uid = AudioObject.string(id, kAudioDevicePropertyDeviceUID) else { continue }
            let transport = AudioObject.read(id, AudioObject.address(kAudioDevicePropertyTransportType), UInt32(0)) ?? 0
            let name = AudioObject.string(id, kAudioObjectPropertyName) ?? "Aparelho de som"
            // Aparelhos montados por programas (inclusive os do próprio Orbe) não são escolha de ninguém,
            // a não ser que já estejam em uso.
            if transport == kAudioDeviceTransportTypeAggregate, name.hasPrefix("Mac Orbe") { continue }
            let hidden = (AudioObject.read(id, AudioObject.address(kAudioDevicePropertyIsHidden), UInt32(0)) ?? 0) != 0
            if hidden, id != s.current { continue }
            s.devices.append(Device(id: id, uid: uid, name: name, symbol: Self.symbol(name, transport, input: scope == kAudioDevicePropertyScopeInput)))
        }
        readLevels(&s, scope)
        return s
    }

    private func readLevels(_ s: inout Side, _ scope: AudioObjectPropertyScope) {
        let volume = AudioObject.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope)
        s.volume = AudioObject.settable(s.current, volume) ? AudioObject.read(s.current, volume, Float32(0)).map(Double.init) : nil
        let mute = AudioObject.address(kAudioDevicePropertyMute, scope)
        s.canMute = AudioObject.settable(s.current, mute)
        s.muted = s.canMute && (AudioObject.read(s.current, mute, UInt32(0)) ?? 0) != 0
    }

    private static func symbol(_ name: String, _ transport: UInt32, input: Bool) -> String {
        let n = name.lowercased()
        if n.contains("airpods max") { return "airpods.max" }
        if n.contains("airpods pro") { return "airpods.pro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("iphone") { return "iphone" }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        default: return input ? "mic" : "hifispeaker"
        }
    }

    func select(_ device: Device, input isInput: Bool) {
        AudioObject.write(AudioObject.system, AudioObject.address(isInput ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice), device.id)
        refreshDevices()
    }

    func setVolume(_ value: Double, input isInput: Bool) {
        let scope = isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
        let id = isInput ? input.current : output.current
        AudioObject.write(id, AudioObject.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope), Float32(max(0, min(1, value))))
        // Mexer no volume com o som desligado liga de novo, como no teclado.
        if value > 0, isInput ? input.muted : output.muted { setMuted(false, input: isInput) }
        refreshLevels()
    }

    func setMuted(_ on: Bool, input isInput: Bool) {
        let scope = isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
        AudioObject.write(isInput ? input.current : output.current, AudioObject.address(kAudioDevicePropertyMute, scope), UInt32(on ? 1 : 0))
        refreshLevels()
    }

    // MARK: - Aplicativos

    func volume(of id: String) -> Double { volumes[id] ?? 1 }
    func isMuted(_ id: String) -> Bool { mutedApps.contains(id) }

    func setVolume(_ value: Double, app id: String) {
        // Perto de 100% encaixa em 100%, que é o som original, sem passar pelo Orbe.
        let v = abs(value - 1) < 0.03 ? 1 : max(0, min(Self.maximum, value))
        if v == 1 { volumes[id] = nil } else { volumes[id] = v }
        mutedApps.remove(id)
        UserDefaults.standard.set(volumes, forKey: Self.key)
        syncTaps()
    }

    func toggleMute(app id: String) {
        if mutedApps.remove(id) == nil { mutedApps.insert(id) }
        syncTaps()
    }

    /// Tenta de novo depois que a pessoa deu a permissão nos Ajustes.
    func retry(app id: String) {
        taps[id]?.stop()
        taps[id] = nil
        syncTaps()
    }

    private func refreshApps() {
        var found: [String: App] = [:]
        var mics: [ProcessOwner] = []
        // Só aplicativos com janela; ajudantes de menu e serviços entram se estiverem tocando.
        let windowed = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap { $0.bundleURL?.path })
        let me = ProcessInfo.processInfo.processIdentifier
        for id in AudioObject.ids(AudioObject.system, AudioObject.address(kAudioHardwarePropertyProcessObjectList)) {
            guard let pid = AudioObject.read(id, AudioObject.address(kAudioProcessPropertyPID), pid_t(0)), pid > 0, pid != me else { continue }
            let owner = ProcessOwner.of(pid)
            let playing = AudioObject.flag(id, kAudioProcessPropertyIsRunningOutput)
            if AudioObject.flag(id, kAudioProcessPropertyIsRunningInput), owner.kind != .system, !mics.contains(owner) { mics.append(owner) }
            // Ferramentas de linha de comando e a web só entram na lista enquanto tocam.
            guard windowed.contains(owner.id) || (playing && owner.kind != .system) || volumes[owner.id] != nil else { continue }
            var app = found[owner.id] ?? App(owner: owner, processes: [], playing: false)
            app.processes.append(id)
            app.playing = app.playing || playing
            found[owner.id] = app
        }
        let list = found.values.map { a in var a = a; a.processes.sort(); return a }
            .sorted { ($0.playing ? 0 : 1, $0.owner.name.lowercased()) < ($1.playing ? 0 : 1, $1.owner.name.lowercased()) }
        if list != apps { apps = list }
        if mics != listening { listening = mics }
        syncTaps()
    }

    /// Liga, atualiza e desliga o controle de cada app. Só há controle enquanto o app toca e o volume não é 100%.
    private func syncTaps() {
        let adjusted = Set(volumes.keys).union(mutedApps)
        // Avisa na hora quando um app ajustado começa ou para de tocar.
        let watched = Set(apps.filter { adjusted.contains($0.id) }.flatMap(\.processes))
        for id in processListeners.keys where !watched.contains(id) { processListeners[id] = nil }
        for id in watched where processListeners[id] == nil {
            processListeners[id] = AudioListener(id, AudioObject.address(kAudioProcessPropertyIsRunningOutput)) { [weak self] in self?.refreshApps() }
        }

        let device = AudioObject.read(AudioObject.system, AudioObject.address(kAudioHardwarePropertyDefaultOutputDevice), AudioObjectID(0)) ?? 0
        let outputUID = AudioObject.string(device, kAudioDevicePropertyDeviceUID)

        for id in taps.keys where !adjusted.contains(id) || !apps.contains(where: { $0.id == id }) { drop(id) }
        for app in apps where adjusted.contains(app.id) {
            let gain = Float(isMuted(app.id) ? 0 : volume(of: app.id))
            if app.playing { stopWork.removeValue(forKey: app.id)?.cancel() }
            if let tap = taps[app.id], tap.processes == app.processes, tap.output == outputUID {
                tap.set(volume: gain)
                if !app.playing, stopWork[app.id] == nil {
                    // Entre uma música e outra o som para por instantes; só desliga depois de um tempo.
                    let work = DispatchWorkItem { [weak self] in self?.drop(app.id) }
                    stopWork[app.id] = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
                }
                continue
            }
            drop(app.id)
            guard app.playing, let outputUID else { continue }
            guard let tap = AppVolumeTap(processes: app.processes, output: outputUID, volume: gain, trusted: trusted) else {
                states[app.id] = .noSound
                continue
            }
            taps[app.id] = tap
            states[app.id] = tap.controlling ? .controlling : .waiting
            tap.onHeard = { [weak self, weak tap] in
                guard let self, let tap, self.taps[app.id] === tap else { return }
                self.trusted = true
                if tap.controlling { self.states[app.id] = .controlling } else { self.retry(app: app.id) }
            }
            if !tap.controlling {
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self, weak tap] in
                    guard let self, let tap, self.taps[app.id] === tap, !tap.controlling else { return }
                    self.states[app.id] = .noSound
                }
            }
        }
    }

    private func drop(_ id: String) {
        stopWork.removeValue(forKey: id)?.cancel()
        taps[id]?.stop()
        taps[id] = nil
        if states[id] != nil { states[id] = nil }
    }

    /// Volta todos os aplicativos a 100%.
    func resetApps() {
        volumes = [:]
        mutedApps = []
        UserDefaults.standard.removeObject(forKey: Self.key)
        syncTaps()
    }

    func shutdown() { taps.values.forEach { $0.stop() }; taps = [:] }

    #if DEBUG
    var report: String {
        apps.map { "\($0.owner.name) tocando=\($0.playing) vol=\(volume(of: $0.id)) \(states[$0.id].map { "\($0)" } ?? "-")" }.joined(separator: " | ")
            + " || saida=\(output.device?.name ?? "-") \(output.volume ?? -1) mudo=\(output.muted) || mic=\(input.device?.name ?? "-") \(input.volume ?? -1) mudo=\(input.muted) uso=\(listening.map(\.name))"
    }
    #endif
}
