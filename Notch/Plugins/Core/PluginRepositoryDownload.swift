import Foundation

/// Downloads the zip of a public repository. Redirects may only stay on the same hosting site.
final class PluginRepositoryDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let hosts: Set<String>
    private var data = Data()
    private var failure: PluginError?
    private var finished: CheckedContinuation<Data, Error>?
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 40
        configuration.httpAdditionalHeaders = ["Accept": "application/zip", "User-Agent": "MacOrbe"]
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()

    init(hosts: Set<String>) { self.hosts = hosts }

    func fetch(_ url: URL) async throws -> Data {
        guard url.scheme == "https", let host = url.host?.lowercased(), hosts.contains(host) else {
            throw PluginError("O endereço de download não é aceito.")
        }
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            finished = continuation
            session.dataTask(with: url).resume()
        }
        session.finishTasksAndInvalidate()
        try PluginArchive.inspect(data)
        return data
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        if let url = request.url, url.scheme == "https", let host = url.host?.lowercased(), hosts.contains(host),
           url.user == nil, url.password == nil {
            completionHandler(request)
        } else {
            failure = PluginError("O site redirecionou o download para um endereço que não é aceito.")
            completionHandler(nil)
            task.cancel()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        self.data.append(data)
        if self.data.count > PluginArchive.downloadLimit {
            failure = PluginError("O repositório é grande demais (máximo de 8 MB).")
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let continuation = finished
        finished = nil
        if let failure {
            continuation?.resume(throwing: failure)
        } else if let error {
            continuation?.resume(throwing: PluginError(Self.message(for: error, response: task.response)))
        } else if let http = task.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            continuation?.resume(throwing: PluginError(http.statusCode == 404
                ? "Não encontrei esse repositório público."
                : "O site recusou o download (\(http.statusCode))."))
        } else {
            continuation?.resume(returning: data)
        }
    }

    private static func message(for error: Error, response: URLResponse?) -> String {
        if (response as? HTTPURLResponse)?.statusCode == 404 { return "Não encontrei esse repositório público." }
        return "Não consegui baixar o repositório. Confira a conexão e se ele é público."
    }
}
