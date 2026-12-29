import Foundation
import Testing
@testable import OrbeCore

/// Runs the engine in this process, without isolation, to test the JavaScript API.
private final class Probe {
    private(set) var messages: [PluginMessage] = []
    private var engine: PluginEngine!

    init(_ source: String, storage: [String: String] = [:]) {
        engine = PluginEngine { [unowned self] in messages.append($0) }
        engine.handle(.load(source: source, storage: storage))
    }

    func send(_ command: PluginCommand) { engine.handle(command) }
    func all(_ kind: PluginMessage.Kind) -> [PluginMessage] { messages.filter { $0.kind == kind } }
    var lastTree: PluginNode? { all(.tree).last?.tree.flatMap { try? PluginNode.parse($0) } }
    var failures: [String] { all(.failure).compactMap(\.text) }
}

@Suite struct PluginEngineTests {
    @Test func drawsTheRequestedSize() {
        let probe = Probe("orbe.render(({ size }) => orbe.ui.text(size))")
        probe.send(.render(size: "small"))
        #expect(probe.lastTree?.text == "small")
        #expect(probe.failures.isEmpty)
    }

    @Test func eventsRedrawEverySize() {
        let probe = Probe("let n = 0; orbe.on('add', (v) => { n += v }); orbe.render(() => orbe.ui.text(n))")
        probe.send(.render(size: "small"))
        probe.send(.render(size: "medium"))
        probe.send(.event("add", value: "5"))
        #expect(probe.lastTree?.text == "5")
        #expect(probe.all(.tree).suffix(2).map(\.size) == ["small", "medium"])
    }

    @Test func storageReadsWritesAndRemoves() {
        let probe = Probe("""
        orbe.storage.set('b', { x: orbe.storage.get('a') + 1 });
        orbe.storage.remove('a');
        orbe.render(() => orbe.ui.text(`${orbe.storage.get('b').x} ${orbe.storage.get('a', 'none')}`))
        """, storage: ["a": "1"])
        probe.send(.render(size: "small"))
        #expect(probe.lastTree?.text == "2 none")
        #expect(probe.all(.store).map(\.value) == [#"{"x":2}"#, nil])
    }

    @Test func storageHasALimit() {
        let probe = Probe("orbe.storage.set('a', 'x'.repeat(\(PluginStorage.limit)))")
        #expect(probe.failures.count == 1)
        #expect(probe.all(.store).isEmpty)
    }

    @Test func fetchResolvesAndRedraws() throws {
        let probe = Probe("""
        let t = '-';
        orbe.on('refresh', async () => { const r = await orbe.fetch('https://example.com/a', { method: 'POST', body: { q: 1 } }); t = r.json().t + r.status; });
        orbe.render(() => orbe.ui.text(t));
        """)
        probe.send(.render(size: "small"))
        probe.send(.event("refresh"))
        let request = try #require(probe.all(.fetch).first)
        #expect(request.method == "POST")
        #expect(request.body == #"{"q":1}"#)
        probe.send(.response(id: try #require(request.id), status: 200, body: #"{"t":21}"#))
        #expect(probe.lastTree?.text == "221")
    }

    @Test func rejectedFetchBecomesAFailure() throws {
        let probe = Probe("orbe.on('go', async () => { await orbe.fetch('https://example.com') }); orbe.render(() => orbe.ui.spacer())")
        probe.send(.event("go"))
        probe.send(.response(id: try #require(probe.all(.fetch).first?.id), error: "denied"))
        #expect(probe.failures.contains { $0.contains("denied") })
    }

    @Test func reportsErrorsWithTheLine() {
        let probe = Probe("orbe.render(() => {\n  return missing.value;\n})")
        probe.send(.render(size: "small"))
        #expect(probe.failures.last?.contains("linha 2") == true)
        #expect(probe.all(.tree).isEmpty)
        #expect(Probe("this is not javascript").failures.count == 1)
    }

    @Test func missingRenderIsReported() {
        let probe = Probe("1")
        probe.send(.render(size: "small"))
        #expect(probe.failures.last?.contains("orbe.render") == true)
    }

    @Test func scriptsOnlySeeTheOrbeAPI() {
        let probe = Probe("""
        const names = ['require', 'process', 'fetch', 'XMLHttpRequest', 'WebSocket', 'Deno', 'ObjC', 'send', 'post'];
        orbe.render(() => orbe.ui.text(names.filter((n) => typeof globalThis[n] !== 'undefined').join(',') || 'none'));
        """)
        probe.send(.render(size: "small"))
        #expect(probe.lastTree?.text == "none")
    }

    @Test func exampleCountsGlasses() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let package = try PluginPackage.read(at: root.appendingPathComponent("Examples/Plugins/copos-de-agua.orbeplugin"))
        let probe = Probe(package.source)
        for size in package.manifest.sizes { probe.send(.render(size: size)) }
        probe.send(.event("change", value: "1"))
        probe.send(.event("change", value: "1"))
        #expect(probe.lastTree?.children.first?.text == "2/8")
        for _ in 0..<3 { probe.send(.event("change", value: "-1")) }
        #expect(probe.lastTree?.children.first?.text == "0/8")
        #expect(probe.failures.isEmpty)
    }
}

@Suite struct PluginNetworkTests {
    private let policy = PluginNetworkPolicy(hosts: ["api.example.com"])

    @Test(arguments: ["http://api.example.com", "https://example.com", "https://evil.api.example.com", "https://api.example.com.evil.com",
                      "https://api.example.com:8443", "https://user:pass@api.example.com", "https://api.example.com@evil.com", "file:///etc/hosts"])
    func refusesOtherAddresses(_ text: String) throws {
        #expect(!policy.allows(try #require(URL(string: text))))
        #expect(throws: PluginError.self) { try policy.request(for: PluginMessage(kind: .fetch, url: text)) }
    }

    @Test func buildsAllowedRequestWithoutBlockedHeaders() throws {
        let request = try policy.request(for: PluginMessage(kind: .fetch, url: "https://API.example.com/v1?q=1", method: "post",
                                                            headers: ["Host": "evil.com", "Cookie": "a", "X-Key": "k"], body: "{}"))
        #expect(request.httpMethod == "POST")
        #expect(request.allHTTPHeaderFields == ["X-Key": "k"])
        #expect(request.httpBody == Data("{}".utf8))
    }

    @Test func refusesOtherMethodsAndLargeBodies() {
        let url = "https://api.example.com"
        #expect(throws: PluginError.self) { try policy.request(for: PluginMessage(kind: .fetch, url: url, method: "CONNECT")) }
        let body = String(repeating: "a", count: PluginNetworkPolicy.bodyLimit + 1)
        #expect(throws: PluginError.self) { try policy.request(for: PluginMessage(kind: .fetch, url: url, method: "POST", body: body)) }
    }

    @MainActor @Test func redirectsOutsideTheListAreRefused() throws {
        let fetcher = PluginFetcher(policy: policy)
        let origin = try #require(URL(string: "https://api.example.com"))
        // Never resumed: nothing goes to the network.
        let task = URLSession.shared.dataTask(with: origin)
        let response = try #require(HTTPURLResponse(url: origin, statusCode: 302, httpVersion: nil, headerFields: nil))
        func follow(_ text: String) -> URLRequest? {
            var result: URLRequest?
            fetcher.urlSession(.shared, task: task, willPerformHTTPRedirection: response, newRequest: URLRequest(url: URL(string: text)!)) { result = $0 }
            return result
        }
        #expect(follow("https://api.example.com/next") != nil)
        #expect(follow("https://evil.com") == nil)
        #expect(follow("http://api.example.com") == nil)
    }
}
