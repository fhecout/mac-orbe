import CoreAudio
import Foundation

/// Muda o volume de um único aplicativo. O macOS não tem esse controle, então o Orbe recebe o som do app
/// (process tap, API pública do macOS 14.2+), multiplica pelo volume e toca na mesma saída.
/// O som passa direto: nada é gravado, guardado ou enviado.
///
/// O app só é silenciado depois que o Orbe comprova que está ouvindo o som dele. Sem a permissão,
/// o som continua saindo normalmente em vez de sumir.
final class AppVolumeTap {
    /// Chamado na thread principal quando o som do app começa a chegar.
    var onHeard: (() -> Void)?
    private(set) var controlling = false

    /// O que a thread de áudio usa. Fica em memória própria: lá não se pode alocar nem esperar.
    struct Shared {
        var target: Float
        var current: Float
        var playing: Bool
        var heard: Bool
    }

    let processes: [AudioObjectID]
    let output: String
    private let shared: UnsafeMutablePointer<Shared>
    private let description: CATapDescription
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var watch: Timer?

    /// `trusted`: a permissão já foi comprovada nesta execução, então pode controlar desde o começo.
    init?(processes: [AudioObjectID], output: String, volume: Float, trusted: Bool) {
        self.processes = processes
        self.output = output
        shared = .allocate(capacity: 1)
        shared.initialize(to: Shared(target: volume, current: volume, playing: trusted, heard: false))
        description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.name = "Mac Orbe (volume)"
        description.isPrivate = true
        description.muteBehavior = trusted ? .mutedWhenTapped : .unmuted
        controlling = trusted
        guard start() else { stop(); return nil }
        if !trusted {
            let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.check() }
            RunLoop.main.add(t, forMode: .common)
            watch = t
        }
    }

    deinit {
        stop()
        shared.deallocate()
    }

    func set(volume: Float) { shared.pointee.target = volume }

    private func start() -> Bool {
        guard AudioHardwareCreateProcessTap(description, &tapID) == noErr else { return false }
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Mac Orbe (volume)",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceMainSubDeviceKey: output,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output]],
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &deviceID) == noErr else { return false }
        let shared = shared
        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, nil) { _, input, _, output, _ in
            AppVolumeTap.render(input, output, shared)
        }
        guard status == noErr, let procID else { return false }
        ignoreMicrophone(procID)
        return AudioDeviceStart(deviceID, procID) == noErr
    }

    /// Um fone com microfone no mesmo aparelho também traria a entrada dele. O Orbe só precisa do som do app,
    /// que é sempre a última entrada, então desliga as outras.
    private func ignoreMicrophone(_ procID: AudioDeviceIOProcID) {
        let streams = AudioObject.ids(deviceID, AudioObject.address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput)).count
        guard streams > 1 else { return }
        let base = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn) ?? 12
        let size = base + streams * MemoryLayout<UInt32>.size
        let raw = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
        defer { raw.deallocate() }
        raw.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        raw.storeBytes(of: unsafeBitCast(procID, to: UnsafeMutableRawPointer.self), as: UnsafeMutableRawPointer.self)
        raw.storeBytes(of: UInt32(streams), toByteOffset: MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mNumberStreams) ?? 8, as: UInt32.self)
        raw.storeBytes(of: 1, toByteOffset: base + (streams - 1) * 4, as: UInt32.self)
        var a = AudioObject.address(kAudioDevicePropertyIOProcStreamUsage, kAudioObjectPropertyScopeInput)
        AudioObjectSetPropertyData(deviceID, &a, 0, nil, UInt32(size), raw)
    }

    /// Roda na thread de áudio.
    static func render(_ input: UnsafePointer<AudioBufferList>, _ output: UnsafeMutablePointer<AudioBufferList>,
                               _ shared: UnsafeMutablePointer<Shared>) {
        let outs = UnsafeMutableAudioBufferListPointer(output)
        for b in outs { if let d = b.mData { memset(d, 0, Int(b.mDataByteSize)) } }
        let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let source = ins.last, let raw = source.mData, source.mNumberChannels > 0 else { return }
        let samples = raw.assumingMemoryBound(to: Float.self)
        let channels = Int(source.mNumberChannels)
        let frames = Int(source.mDataByteSize) / MemoryLayout<Float>.size / channels
        guard frames > 0 else { return }

        if !shared.pointee.heard {
            for i in 0..<(frames * channels) where abs(samples[i]) > 0.000_01 { shared.pointee.heard = true; break }
        }
        guard shared.pointee.playing else { return }

        // O volume desliza dentro do bloco, para não estalar enquanto a pessoa arrasta.
        let from = shared.pointee.current, to = shared.pointee.target
        let step = (to - from) / Float(frames)
        shared.pointee.current = to
        var totalChannels = 0
        for b in outs { totalChannels += Int(b.mNumberChannels) }
        var first = 0
        for b in outs {
            let n = Int(b.mNumberChannels)
            defer { first += n }
            guard n > 0, let d = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let count = min(frames, Int(b.mDataByteSize) / MemoryLayout<Float>.size / n)
            for f in 0..<count {
                let gain = from + step * Float(f)
                let left = samples[f * channels] * gain
                let right = (channels > 1 ? samples[f * channels + 1] : samples[f * channels]) * gain
                if totalChannels == 1 {
                    d[f] = max(-1, min(1, (left + right) / 2))
                } else {
                    if first == 0 { d[f * n] = max(-1, min(1, left)) }
                    if first <= 1, first + n > 1 { d[f * n + (1 - first)] = max(-1, min(1, right)) }
                }
            }
        }
    }

    /// Ouviu o som do app: agora sim silencia o original e assume o volume.
    private func check() {
        guard shared.pointee.heard else { return }
        watch?.invalidate(); watch = nil
        description.muteBehavior = .mutedWhenTapped
        var a = AudioObject.address(kAudioTapPropertyDescription)
        var ref = Unmanaged.passUnretained(description)
        guard AudioObjectSetPropertyData(tapID, &a, 0, nil, UInt32(MemoryLayout<Unmanaged<CATapDescription>>.size), &ref) == noErr else {
            // Não conseguiu trocar ao vivo: quem criou refaz a ligação, já com a permissão comprovada.
            onHeard?()
            return
        }
        shared.pointee.playing = true
        controlling = true
        onHeard?()
    }

    func stop() {
        watch?.invalidate(); watch = nil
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
}
