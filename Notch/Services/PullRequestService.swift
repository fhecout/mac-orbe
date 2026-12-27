import AppKit
import SwiftUI

/// Avisa quando chega um pull request novo num repositório público do GitHub que a pessoa cadastrou.
/// Usa a API pública do GitHub, sem conta e sem token: a única coisa enviada é o nome do repositório.
/// Sem nenhum repositório cadastrado, não faz nenhuma consulta.
final class PullRequestService: ObservableObject {
    @Published private(set) var status: [String: String] = [:]

    private let settings: AppSettings
    private let activities: ActivityManager
    private var timer: Timer?
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.httpAdditionalHeaders = ["User-Agent": "MacOrbe", "Accept": "application/vnd.github+json"]
        return URLSession(configuration: c)
    }()
    /// Maior número de pull request já visto em cada repositório.
    private var seen: [String: Int] {
        get { UserDefaults.standard.dictionary(forKey: "seenPullRequests") as? [String: Int] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "seenPullRequests") }
    }

    init(settings: AppSettings, activities: ActivityManager) {
        self.settings = settings
        self.activities = activities
    }

    static func isValid(_ repo: String) -> Bool {
        repo.range(of: #"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"#, options: .regularExpression) != nil
    }

    func start() {
        timer?.invalidate(); timer = nil
        let repos = settings.watchedRepos
        status = status.filter { repos.contains($0.key) }
        seen = seen.filter { repos.contains($0.key) }
        guard !repos.isEmpty else { return }
        // A cada 5 minutos: bem abaixo do limite de 60 consultas por hora da API sem login.
        let t = Timer(timeInterval: 300, repeats: true) { [weak self] _ in self?.checkAll() }
        t.tolerance = 30
        RunLoop.main.add(t, forMode: .common)
        timer = t
        checkAll()
    }

    func checkAll() {
        for repo in settings.watchedRepos.prefix(6) where Self.isValid(repo) { check(repo) }
    }

    private func check(_ repo: String) {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/pulls?state=open&sort=created&direction=desc&per_page=10") else { return }
        session.dataTask(with: url) { [weak self] data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let list = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] }
            DispatchQueue.main.async { self?.handle(repo, code: code, list: list) }
        }.resume()
    }

    private func handle(_ repo: String, code: Int, list: [[String: Any]]?) {
        guard code == 200, let list else {
            status[repo] = code == 404 ? "Não encontrado ou privado" : (code == 403 || code == 429 ? "Limite do GitHub, tento de novo depois" : "Sem conexão")
            return
        }
        let numbers = list.compactMap { $0["number"] as? Int }
        status[repo] = numbers.isEmpty ? "Nenhum pull request aberto" : (numbers.count == 1 ? "1 pull request aberto" : "\(numbers.count) pull requests abertos")
        var table = seen
        // Primeira consulta: só marca o ponto de partida, para não avisar de pull request antigo.
        guard let last = table[repo] else {
            table[repo] = numbers.max() ?? 0
            seen = table
            return
        }
        let fresh = list.filter { ($0["number"] as? Int ?? 0) > last }
        guard let newest = fresh.first, let number = newest["number"] as? Int else { return }
        table[repo] = numbers.max() ?? last
        seen = table
        announce(repo: repo, number: number, title: newest["title"] as? String ?? "",
                 author: (newest["user"] as? [String: Any])?["login"] as? String,
                 link: (newest["html_url"] as? String).flatMap(URL.init(string:)), more: fresh.count - 1)
    }

    func announce(repo: String, number: Int, title: String, author: String?, link: URL?, more: Int = 0) {
        SoundService.play(.done)
        OrbeState.shared.cheer()
        let name = repo.split(separator: "/").last.map(String.init) ?? repo
        var sub = "#\(number) \(title)".trimmingCharacters(in: .whitespaces)
        if let author { sub += " · \(author)" }
        if more > 0 { sub += " (e mais \(more))" }
        activities.post(TemporaryActivity(
            symbol: "arrow.triangle.pull", tint: NotchColors.purple,
            title: "Pull request novo em \(name)", subtitle: String(sub.prefix(90)),
            actionTitle: link == nil ? nil : "Abrir", action: link.map { url in { NSWorkspace.shared.open(url) } },
            duration: 9, art: AnyView(OrbeBadge(mood: .happy))))
    }
}
