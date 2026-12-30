import AppKit
import Combine

/// Avisa quando há uma versão nova em Releases. Só baixa e instala quando a pessoa clica em Atualizar ou liga a atualização automática.
final class UpdateService: ObservableObject {
    struct Release: Equatable {
        let version: String
        let url: URL
        /// O .zip publicado na versão. Sem ele, resta abrir a página de download.
        var package: Package?
    }

    struct Package: Equatable {
        let url: URL
        /// Soma de verificação que o GitHub calcula do arquivo publicado.
        let sha256: String
    }

    enum Install: Equatable {
        case none, installing
        case downloading(Double)
        case failed(String)

        var isRunning: Bool {
            switch self {
            case .installing, .downloading: return true
            case .none, .failed: return false
            }
        }
    }

    enum Status: Equatable {
        case idle, checking, upToDate, failed
        case available(Release)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var install: Install = .none
    /// Diz se a pessoa está no meio de algo, para a atualização automática esperar.
    var isBusy: () -> Bool = { false }

    private let settings: AppSettings
    private let activities: ActivityManager
    /// Versão já anunciada no notch, para a verificação diária não repetir o aviso.
    private var announced: String?
    private var scheduler: NSBackgroundActivityScheduler?
    private let installer = UpdateInstaller()
    private var waiting: Timer?
    /// Versão recém-instalada, para avisar quando o app reabrir.
    private static let updatedKey = "updatedTo"
    private static let brokenKey = "updateBroken"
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
        welcomeBack()
        scheduler?.invalidate()
        scheduler = nil
        waiting?.invalidate()
        waiting = nil
        guard settings.checkForUpdates || settings.autoUpdate else {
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
        guard status != .checking, !install.isRunning else { return }
        let previous = status
        status = .checking
        install = .none
        var request = URLRequest(url: Self.feedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            let latest = Self.succeeded(response) ? data.flatMap(Self.parse) : nil
            DispatchQueue.main.async {
                guard let self else { return }
                guard let latest else {
                    // Sem rede ou limite do GitHub: um aviso já encontrado continua valendo.
                    if case .available = previous { self.status = previous } else { self.status = .failed }
                    return
                }
                guard Self.isNewer(latest.version, than: Self.currentVersion) else {
                    self.status = .upToDate
                    return
                }
                self.status = .available(latest)
                let broken = UserDefaults.standard.string(forKey: Self.brokenKey) == latest.version
                if self.settings.autoUpdate, !broken, latest.package != nil, UpdateInstaller.canReplaceApp {
                    self.installWhenIdle()
                } else {
                    self.announce(latest)
                }
            }
        }.resume()
    }

    private func announce(_ release: Release) {
        guard announced != release.version else { return }
        announced = release.version
        activities.post(TemporaryActivity(symbol: "arrow.down.circle.fill", tint: NotchColors.green,
                                          title: "Mac Orbe \(release.version) saiu", subtitle: "Versão nova disponível",
                                          actionTitle: "Atualizar", action: { [weak self] in self?.update() },
                                          secondaryTitle: "Depois", secondaryAction: {},
                                          duration: 12))
    }

    // MARK: - Instalar

    /// Baixa, confere, troca o aplicativo e reabre na versão nova.
    func update(quiet: Bool = false) {
        guard let release = available, !install.isRunning else { return }
        waiting?.invalidate()
        waiting = nil
        guard release.package != nil else { NSWorkspace.shared.open(release.url); return }
        install = .downloading(0)
        if !quiet {
            activities.post(TemporaryActivity(symbol: "arrow.down.circle.fill", tint: NotchColors.green,
                                              title: "Baixando o Mac Orbe \(release.version)", subtitle: "Ele reabre sozinho em instantes", duration: 5))
        }
        installer.install(release, progress: { [weak self] fraction in
            guard let self, self.install.isRunning else { return }
            self.install = fraction < 1 ? .downloading(fraction) : .installing
        }, completion: { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                self.install = .installing
                UserDefaults.standard.set(release.version, forKey: Self.updatedKey)
                NSApp.terminate(nil)
            case .failure(let error):
                self.install = .failed(error.localizedDescription)
                self.activities.post(TemporaryActivity(symbol: "exclamationmark.triangle.fill", tint: NotchColors.orange,
                                                       title: "Não atualizei o Mac Orbe", subtitle: error.localizedDescription,
                                                       actionTitle: "Abrir página", action: { NSWorkspace.shared.open(release.url) }, duration: 10))
            }
        })
    }

    /// Espera a pessoa não estar usando o Orbe nem o Mac, porque atualizar fecha e abre o app.
    private func installWhenIdle() {
        waiting?.invalidate()
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            guard let self, self.settings.autoUpdate, !self.isBusy() else { return }
            self.update(quiet: true)
        }
        t.tolerance = 10
        RunLoop.main.add(t, forMode: .common)
        waiting = t
    }

    /// Na primeira abertura depois de atualizar, conta que deu certo.
    private func welcomeBack() {
        guard let version = UserDefaults.standard.string(forKey: Self.updatedKey) else { return }
        UserDefaults.standard.removeObject(forKey: Self.updatedKey)
        guard version == Self.currentVersion else {
            // A versão nova não abriu e a anterior voltou: o automático não insiste nela.
            UserDefaults.standard.set(version, forKey: Self.brokenKey)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            OrbeState.shared.cheer()
            self?.activities.post(TemporaryActivity(symbol: "checkmark.circle.fill", tint: NotchColors.green,
                                                    title: "Mac Orbe atualizado", subtitle: "Agora na versão \(version)", duration: 6))
        }
    }

    static var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    private static var feedURL: URL {
        #if DEBUG
        // Só para testes: uma pasta local no lugar do GitHub.
        if let path = UserDefaults.standard.string(forKey: "debugUpdateFeed") { return URL(fileURLWithPath: path) }
        #endif
        return latestURL
    }

    static func succeeded(_ response: URLResponse?) -> Bool {
        #if DEBUG
        if response?.url?.isFileURL == true { return true }
        #endif
        return (response as? HTTPURLResponse)?.statusCode == 200
    }

    /// Só aceita o .zip deste repositório e com a soma de verificação publicada.
    private static func package(in json: [String: Any]) -> Package? {
        guard let assets = json["assets"] as? [[String: Any]],
              let asset = assets.first(where: { $0["name"] as? String == "Mac-Orbe.zip" }),
              let link = asset["browser_download_url"] as? String, let url = URL(string: link),
              let digest = asset["digest"] as? String, digest.hasPrefix("sha256:")
        else { return nil }
        var trusted = link.hasPrefix("https://github.com/fhecout/mac-orbe/releases/download/")
        #if DEBUG
        if feedURL.isFileURL, url.isFileURL { trusted = true }
        #endif
        return trusted ? Package(url: url, sha256: String(digest.dropFirst(7)).lowercased()) : nil
    }

    private static func parse(_ data: Data) -> Release? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let link = json["html_url"] as? String,
              let url = URL(string: link), url.scheme == "https", url.host == "github.com"
        else { return nil }
        return Release(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag, url: url, package: package(in: json))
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
