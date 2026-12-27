import Foundation

/// Decides whether a plugin may reach an address. Only HTTPS, only approved domains, exact match.
struct PluginNetworkPolicy: Equatable {
    static let methods: Set<String> = ["GET", "HEAD", "POST", "PUT", "PATCH", "DELETE"]
    static let bodyLimit = 256 * 1024
    /// Headers controlled by the system or that could mislead the server about the destination.
    static let blockedHeaders: Set<String> = ["host", "content-length", "connection", "transfer-encoding", "upgrade", "cookie", "proxy-authorization"]

    let hosts: Set<String>

    func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        return hosts.contains(host)
    }

    func request(for message: PluginMessage) throws -> URLRequest {
        guard let text = message.url, let url = URL(string: text) else { throw PluginError("O endereço pedido pelo plugin é inválido.") }
        guard allows(url) else {
            throw PluginError("O plugin não tem permissão para acessar \(url.host.map { String($0.prefix(80)) } ?? "este endereço").")
        }
        let method = (message.method ?? "GET").uppercased()
        guard Self.methods.contains(method) else { throw PluginError("O método HTTP pedido pelo plugin não é aceito.") }
        let body = message.body.map { Data($0.utf8) }
        guard (body?.count ?? 0) <= Self.bodyLimit else { throw PluginError("O plugin tentou enviar dados demais.") }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = method
        request.httpBody = body
        for (name, value) in message.headers ?? [:] where !Self.blockedHeaders.contains(name.lowercased()) {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }
}

/// Makes requests on behalf of a plugin. No cookies, cache or saved credentials are shared with it.
/// Public methods and completions run on the main queue.
final class PluginFetcher: NSObject, URLSessionDataDelegate {
    static let responseLimit = 1024 * 1024
    static let maxConcurrent = 4

    typealias Completion = (Result<(status: Int, body: String), PluginError>) -> Void

    private struct Job {
        var data = Data()
        var refusal: PluginError?
        let completion: Completion
    }

    private let policy: PluginNetworkPolicy
    private var jobs: [Int: Job] = [:]
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    }()
    private var used = false

    init(policy: PluginNetworkPolicy) { self.policy = policy }

    func fetch(_ message: PluginMessage, completion: @escaping Completion) {
        do {
            let request = try policy.request(for: message)
            guard jobs.count < Self.maxConcurrent else { throw PluginError("O plugin fez pedidos demais ao mesmo tempo.") }
            used = true
            let task = session.dataTask(with: request)
            jobs[task.taskIdentifier] = Job(completion: completion)
            task.resume()
        } catch {
            completion(.failure(error as? PluginError ?? PluginError("O pedido do plugin falhou.")))
        }
    }

    /// Must be called when the fetcher is no longer needed: a session keeps its delegate alive until then.
    func cancel() {
        jobs.removeAll()
        if used { session.invalidateAndCancel() }
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        if let url = request.url, policy.allows(url) {
            completionHandler(request)
        } else {
            jobs[task.taskIdentifier]?.refusal = PluginError("O site redirecionou para um domínio que você não aprovou.")
            completionHandler(nil)
            task.cancel()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let id = dataTask.taskIdentifier
        guard jobs[id] != nil else { return }
        jobs[id]?.data.append(data)
        if (jobs[id]?.data.count ?? 0) > Self.responseLimit {
            jobs[id]?.refusal = PluginError("A resposta do site é grande demais (máximo de 1 MB).")
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let job = jobs.removeValue(forKey: task.taskIdentifier) else { return }
        if let refusal = job.refusal {
            job.completion(.failure(refusal))
        } else if let error {
            job.completion(.failure(PluginError(error.localizedDescription)))
        } else {
            let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
            job.completion(.success((status, String(decoding: job.data, as: UTF8.self))))
        }
    }
}
