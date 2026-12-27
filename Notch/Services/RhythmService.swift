import AppKit
import CoreAudio
import SwiftUI

/// Sente o ritmo da música para o Orbe dançar de acordo: agitada, ele agita; calma, ele acalma.
/// Ouve só o som do próprio player (Spotify ou Apple Music), pela API pública do Core Audio para isso
/// (macOS 14.2+), e só enquanto o painel está aberto com música tocando. O som vira dois números
/// (batidas e agitação) e é descartado: nada é gravado, guardado ou enviado.
/// Fica desligado até a pessoa ligar, porque o macOS pede a permissão de gravação do áudio do sistema.
final class RhythmService: ObservableObject {
    /// 0 = bem calma, 1 = bem agitada.
    @Published private(set) var energy = 0.5
    @Published private(set) var bpm = 0.0
    /// Cresce a cada batida ouvida.
    @Published private(set) var beat = 0
    @Published private(set) var listening = false
    /// Está ouvindo, mas só chega silêncio: quase sempre é a permissão que falta.
    @Published private(set) var silent = false

    private let settings: AppSettings
    private let queue = DispatchQueue(label: "notch.ritmo", qos: .userInitiated)
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var analyzer = RhythmAnalyzer()
    private var mono = [Float]()
    private var sampleRate = 48_000.0
    private var lastReport = 0.0
    private var clock = 0.0
    private var silenceCheck: DispatchWorkItem?

    init(settings: AppSettings) { self.settings = settings }

    /// Liga enquanto o Orbe está à vista com música tocando; desliga no resto do tempo.
    func setActive(_ on: Bool, player: PlayerKind?) {
        if on, settings.danceToMusic, let player {
            if !listening { start(player) }
        } else if listening {
            stop()
        }
    }

    private func start(_ player: PlayerKind) {
        let processes = Self.processObjects(bundlePrefix: player.bundleID)
        guard !processes.isEmpty else { return }
        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.name = "Mac Orbe (ritmo)"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        var tap = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return }
        tapID = tap

        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        if AudioObjectGetPropertyData(tap, &addr, 0, nil, &size, &format) == noErr, format.mSampleRate > 0 { sampleRate = format.mSampleRate }
        let isFloat = format.mFormatFlags & kAudioFormatFlagIsFloat != 0 || format.mFormatID == 0

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Mac Orbe (ritmo)",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        var device = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device) == noErr else { teardown(); return }
        deviceID = device

        analyzer = RhythmAnalyzer()
        clock = 0; lastReport = 0
        let rate = sampleRate
        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, device, queue) { [weak self] _, input, _, _, _ in
            guard let self, isFloat else { return }
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let first = buffers.first, let data = first.mData else { return }
            let channels = max(1, Int(first.mNumberChannels))
            let frames = Int(first.mDataByteSize) / MemoryLayout<Float>.size / channels
            guard frames > 0 else { return }
            let samples = data.assumingMemoryBound(to: Float.self)
            if self.mono.count < frames { self.mono = [Float](repeating: 0, count: frames) }
            for i in 0..<frames { self.mono[i] = samples[i * channels] }
            let hit = self.mono.withUnsafeBufferPointer { self.analyzer.process(UnsafeBufferPointer(rebasing: $0[0..<frames]), sampleRate: rate) }
            self.clock += Double(frames) / rate
            let report = self.clock - self.lastReport > 0.5
            guard hit || report else { return }
            if report { self.lastReport = self.clock }
            let energy = self.analyzer.energy, bpm = self.analyzer.bpm, heard = self.analyzer.heardSound
            DispatchQueue.main.async {
                guard self.listening else { return }
                if hit { self.beat += 1 }
                if report {
                    if abs(energy - self.energy) > 0.02 { self.energy = energy }
                    if abs(bpm - self.bpm) > 2 { self.bpm = bpm }
                    if heard, self.silent { self.silent = false }
                }
            }
        }
        guard status == noErr, let procID, AudioDeviceStart(device, procID) == noErr else { teardown(); return }
        listening = true
        // Depois de alguns segundos só de silêncio com a música tocando, o mais provável é a permissão negada.
        let check = DispatchWorkItem { [weak self] in
            guard let self, self.listening else { return }
            self.queue.async {
                let heard = self.analyzer.heardSound
                DispatchQueue.main.async { if self.listening { self.silent = !heard } }
            }
        }
        silenceCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: check)
    }

    func stop() {
        silenceCheck?.cancel(); silenceCheck = nil
        listening = false
        teardown()
    }

    private func teardown() {
        if deviceID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(deviceID, procID)
                AudioDeviceDestroyIOProcID(deviceID, procID)
            }
            AudioHardwareDestroyAggregateDevice(deviceID)
        }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        procID = nil
        deviceID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    /// Processos de áudio que pertencem ao player (o próprio app e os ajudantes dele).
    private static func processObjects(bundlePrefix: String) -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.filter { id in
            var b = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID, mScope: kAudioObjectPropertyScopeGlobal,
                                               mElement: kAudioObjectPropertyElementMain)
            var cf: Unmanaged<CFString>?
            var s = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &b, 0, nil, &s, &cf) == noErr, let name = cf?.takeRetainedValue() as String? else { return false }
            return name.hasPrefix(bundlePrefix)
        }
    }

    #if DEBUG
    /// Só para testes: simula uma música com essa agitação e essas batidas por minuto.
    private var fake: Timer?
    func simulate(energy e: Double, bpm b: Double) {
        fake?.invalidate(); fake = nil
        guard b > 0 else { listening = false; return }
        listening = true; silent = false; energy = e; bpm = b
        let t = Timer(timeInterval: 60 / b, repeats: true) { [weak self] _ in self?.beat += 1 }
        RunLoop.main.add(t, forMode: .common)
        fake = t
    }
    #endif
}
