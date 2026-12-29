import AppKit
import Combine

/// Avisa quando há uma versão nova em Releases. Só consulta e mostra o link: não baixa nem instala nada.
final class UpdateService: ObservableObject {
    struct Release: Equatable {
        let version: String
        let url: URL
    }

    enum Status: Equatable {
        case idle, checking, upToDate, failed
        case available(Release)
    }

    @Published private(set) var status: Status = .idle

    private let settings: AppSettings
    private let activities: ActivityManager
    /// Versão já anunciada no notch, para a verificação diária não repetir o aviso.
    private var announced: String?
    private var scheduler: NSBackgroundActivityScheduler?
    private static let latestURL = URL(string: "https://api.github.com/repos/fhecout/mac-orbe/releases/latest")!

    init(settings: AppSettings, activities: ActivityManager) {
        self.settings = settings
        self.activities = activities
    }

    var available: Release? {
        if case .available(let release) = status { return release }
        return nil
    }

    /// Com a opção ligada, verifica agora e depois uma vez por dia. Desligada, não há conexão nenhuma.
    func start() {
        scheduler?.invalidate()
        scheduler = nil
        guard settings.checkForUpdates else {
            status = .idle
            return
        }
        let s = NSBackgroundActivityScheduler(identifier: "local.felipe.notch.update")
        s.repeats = true
        s.interval = 24 * 60 * 60
        s.schedule { [weak self] completion in
            DispatchQueue.main.async { self?.check() }
            completion(.finished)
        }
        scheduler = s
        check()
    }

    func check() {
        guard status != .checking else { return }
        let previous = status
        status = .checking
        var request = URLRequest(url: Self.latestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            let latest = (response as? HTTPURLResponse)?.statusCode == 200 ? data.flatMap(Self.parse) : nil
            DispatchQueue.main.async {
                guard let self else { return }
                guard let latest else {
                    // Sem rede ou limite do GitHub: um aviso já encontrado continua valendo.
                    if case .available = previous { self.status = previous } else { self.status = .failed }
                    return
                }
                let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
                guard Self.isNewer(latest.version, than: current) else {
                    self.status = .upToDate
                    return
                }
                self.status = .available(latest)
                self.announce(latest)
            }
        }.resume()
    }

    private func announce(_ release: Release) {
        guard announced != release.version else { return }
        announced = release.version
        activities.post(TemporaryActivity(symbol: "arrow.down.circle.fill", tint: NotchColors.green,
                                          title: "Mac Orbe \(release.version) saiu", subtitle: "Versão nova disponível",
                                          actionTitle: "Baixar", action: { NSWorkspace.shared.open(release.url) },
                                          duration: 8))
    }

    private static func parse(_ data: Data) -> Release? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let link = json["html_url"] as? String,
              let url = URL(string: link), url.scheme == "https", url.host == "github.com"
        else { return nil }
        return Release(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag, url: url)
    }

    /// Compara número a número, para 0.10.0 ser mais nova que 0.9.0.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        func numbers(_ version: String) -> [Int] {
            let core = version.split(separator: "-").first ?? ""
            return core.split(separator: ".").map { Int($0) ?? 0 }
        }
        let a = numbers(candidate), b = numbers(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}
