import Foundation

/// Mede o quanto uma música é agitada a partir das amostras de áudio: batidas por minuto (pelos graves)
/// e o quanto o volume varia. Não guarda nem grava nada; cada bloco de som é descartado depois da conta.
struct RhythmAnalyzer {
    /// 0 = bem calma, 1 = bem agitada.
    private(set) var energy: Double = 0.5
    private(set) var bpm: Double = 0
    /// Verdadeiro se já passou som de verdade por aqui (falso = só silêncio).
    private(set) var heardSound = false

    private var low: Float = 0
    private var lowAverage: Float = 0
    private var level: Float = 0
    private var lastLevel: Float = 0
    private var flux: Float = 0
    private var time: Double = 0
    private var lastBeat: Double = -1
    private var beats: [Double] = []

    /// Processa um bloco em mono. Devolve true quando o bloco contém uma batida.
    mutating func process(_ samples: UnsafeBufferPointer<Float>, sampleRate: Double) -> Bool {
        guard !samples.isEmpty, sampleRate > 0 else { return false }
        let alpha = Float(min(1, 2 * Double.pi * 140 / sampleRate))
        var lowSum: Float = 0, sum: Float = 0
        for x in samples {
            low += alpha * (x - low)
            lowSum += low * low
            sum += x * x
        }
        let n = Float(samples.count)
        let lowRMS = (lowSum / n).squareRoot(), rms = (sum / n).squareRoot()
        let dt = Double(samples.count) / sampleRate
        time += dt
        if rms > 0.0005 { heardSound = true }

        // Variação do volume, em relação ao volume médio: música parada varia pouco, música agitada varia muito.
        let k = Float(min(1, dt / 0.05))
        level += k * (rms - level)
        let rise = max(0, level - lastLevel) / max(level, 0.002)
        lastLevel = level
        flux += Float(min(1, dt / 4)) * (rise - flux)

        var beat = false
        let slow = Float(min(1, dt / 0.45))
        if lowRMS > lowAverage * 1.45 + 0.004, time - lastBeat > 0.27 {
            beat = true
            lastBeat = time
            beats.append(time)
        }
        lowAverage += slow * (lowRMS - lowAverage)
        beats.removeAll { time - $0 > 10 }

        if beats.count >= 4, let first = beats.first, time - first > 2 {
            bpm = Double(beats.count - 1) / (time - first) * 60
        } else if time - lastBeat > 6 {
            bpm = 0
        }
        let tempo = min(1, max(0, (bpm - 60) / 80))
        let busy = min(1, max(0, Double(flux) / 0.09))
        let target = rms < 0.0005 ? energy : 0.6 * tempo + 0.4 * busy
        energy += min(1, dt / 2.5) * (target - energy)
        return beat
    }
}
