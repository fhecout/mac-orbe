import AppKit
import SwiftUI

/// Lembretes de água e de pausa. A ideia do copinho é do Matheus Alcantara.
/// Usa só o tempo desde a última tecla ou movimento do mouse, que o macOS informa sem dizer o que foi digitado.
final class WellbeingService: ObservableObject {
    @Published private(set) var glasses = 0

    private let settings: AppSettings
    private let activities: ActivityManager
    private var timer: Timer?
    private var nextWater = Date.distantFuture
    private var activeSince = Date()
    /// Acima disso sem tocar no Mac, a pessoa já está numa pausa.
    private static let away: TimeInterval = 300

    init(settings: AppSettings, activities: ActivityManager) {
        self.settings = settings
        self.activities = activities
        loadGlasses()
    }

    func start() {
        timer?.invalidate(); timer = nil
        guard settings.waterReminders || settings.breakReminders else { return }
        nextWater = Date().addingTimeInterval(Double(settings.waterInterval) * 60)
        activeSince = Date()
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 10
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = Date()
        // rawValue ~0 é "qualquer tipo de entrada" (kCGAnyInputEventType).
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        if idle > Self.away {
            activeSince = now
            return
        }
        if settings.waterReminders, now >= nextWater {
            nextWater = now.addingTimeInterval(Double(settings.waterInterval) * 60)
            remindWater()
        } else if settings.breakReminders, now.timeIntervalSince(activeSince) >= Double(settings.breakInterval) * 60 {
            activeSince = now
            remindBreak()
        }
    }

    func remindWater() {
        loadGlasses()
        let sub = glasses == 0 ? "Primeiro copo do dia" : (glasses == 1 ? "1 copo hoje" : "\(glasses) copos hoje")
        activities.post(TemporaryActivity(
            symbol: "drop.fill", tint: Color(hex: 0x4FC3F7),
            title: "Hora de beber água", subtitle: sub,
            actionTitle: "Bebi", action: { [weak self] in self?.drank() },
            secondaryTitle: "Depois", secondaryAction: { [weak self] in self?.nextWater = Date().addingTimeInterval(600) },
            duration: 12, art: AnyView(OrbeBadge(mood: .idle, prop: .cup))))
    }

    func remindBreak() {
        let minutes = settings.breakInterval
        activities.post(TemporaryActivity(
            symbol: "figure.walk", tint: NotchColors.orange,
            title: "\(minutes) min direto no Mac", subtitle: "Levanta, estica e olha para longe",
            actionTitle: "Pausa de 5 min", action: {
                let env = AppEnvironment.shared
                env.timer.start(minutes: 5)
            },
            secondaryTitle: "Agora não", secondaryAction: {},
            duration: 12, art: AnyView(OrbeBadge(mood: .idle, prop: .coffee))))
    }

    func drank() {
        loadGlasses()
        glasses += 1
        UserDefaults.standard.set(glasses, forKey: "waterCount")
        OrbeState.shared.cheer(for: 4)
    }

    private func loadGlasses() {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let today = f.string(from: Date())
        let d = UserDefaults.standard
        if d.string(forKey: "waterDay") != today {
            d.set(today, forKey: "waterDay")
            d.set(0, forKey: "waterCount")
        }
        let n = d.integer(forKey: "waterCount")
        if n != glasses { glasses = n }
    }
}
