import Foundation
import Testing
@testable import OrbeCore

func manifestJSON(_ changes: [String: Any] = [:]) -> Data {
    var fields: [String: Any] = ["id": "com.example.demo", "name": "Demo", "version": "1.0", "apiVersion": 1, "sizes": ["small", "medium"]]
    fields.merge(changes) { $1 }
    return try! JSONSerialization.data(withJSONObject: fields)
}

func makePackage(_ source: String, _ changes: [String: Any] = [:]) -> PluginPackage {
    let data = manifestJSON(changes)
    return PluginPackage(manifest: try! PluginManifest.decode(data), manifestData: data, source: source)
}

/// Temporary folder removed at the end of the test.
final class Sandbox {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("orbe-tests-" + UUID().uuidString, isDirectory: true)
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    func plugin(_ name: String, manifest: Data = manifestJSON(), source: String = "1") throws -> URL {
        let folder = url.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try manifest.write(to: folder.appendingPathComponent("manifest.json"))
        try Data(source.utf8).write(to: folder.appendingPathComponent("main.js"))
        return folder
    }
}

@Suite struct PluginManifestTests {
    @Test func acceptsMinimalManifest() throws {
        let manifest = try PluginManifest.decode(manifestJSON())
        #expect(manifest.id == "com.example.demo")
        #expect(manifest.hosts.isEmpty)
    }

    @Test(arguments: ["demo", "../evil.app", "com.example/evil", "com..example", "COM.Example.App", "com.example.demo\n", ""])
    func rejectsUnsafeIDs(_ id: String) {
        #expect(throws: PluginError.self) { try PluginManifest.decode(manifestJSON(["id": id])) }
    }

    @Test(arguments: ["*.example.com", "https://example.com", "example.com:8080", "127.0.0.1", "localhost", "printer.local", "example.com/path", "EXAMPLE.com", "[::1]"])
    func rejectsUnsafeHosts(_ host: String) {
        #expect(throws: PluginError.self) { try PluginManifest.decode(manifestJSON(["permissions": ["network": [host]]])) }
    }

    @Test(arguments: ["example.com", "api.open-meteo.com", "xn--bcher-kva.example"])
    func acceptsPublicHosts(_ host: String) throws {
        #expect(try PluginManifest.decode(manifestJSON(["permissions": ["network": [host]]])).hosts == [host])
    }

    @Test func rejectsOtherInvalidFields() {
        let invalid: [[String: Any]] = [
            ["apiVersion": 2], ["sizes": [String]()], ["sizes": ["huge"]], ["sizes": ["small", "small"]],
            ["refreshSeconds": 1], ["name": "  "], ["name": "Two\nlines"], ["name": "Demo\u{202E}"],
            ["description": String(repeating: "a", count: 201)],
        ]
        for changes in invalid {
            #expect(throws: PluginError.self, "\(changes)") { try PluginManifest.decode(manifestJSON(changes)) }
        }
    }

    @Test func namesTheMissingField() {
        #expect(throws: PluginError("Falta o campo \"id\" no manifest.json.")) { try PluginManifest.decode(Data("{}".utf8)) }
    }
}

@Suite struct PluginLibraryTests {
    @Test func installsUpdatesAndRemoves() throws {
        let box = try Sandbox()
        let library = PluginLibrary(root: box.url.appendingPathComponent("installed"))
        try library.install(PluginPackage.read(at: box.plugin("v1", source: "1")))
        #expect(try library.load("com.example.demo").source == "1")

        try library.install(PluginPackage.read(at: box.plugin("v2", manifest: manifestJSON(["version": "2.0"]), source: "2")))
        #expect(try library.load("com.example.demo").source == "2")
        #expect(try library.load("com.example.demo").manifest.version == "2.0")
        #expect(try FileManager.default.contentsOfDirectory(atPath: library.root.path) == ["com.example.demo.orbeplugin"])

        library.remove("com.example.demo")
        #expect(throws: PluginError.self) { try library.load("com.example.demo") }
    }

    @Test func copiesOnlyKnownFiles() throws {
        let box = try Sandbox()
        let folder = try box.plugin("demo")
        try Data("x".utf8).write(to: folder.appendingPathComponent("extra.sh"))
        let library = PluginLibrary(root: box.url.appendingPathComponent("installed"))
        try library.install(PluginPackage.read(at: folder))
        let files = try FileManager.default.contentsOfDirectory(atPath: library.folder(for: "com.example.demo").path)
        #expect(Set(files) == ["manifest.json", "main.js"])
    }

    @Test func rejectsSymbolicLinks() throws {
        let box = try Sandbox()
        let folder = try box.plugin("demo")
        let script = folder.appendingPathComponent("main.js")
        try FileManager.default.removeItem(at: script)
        try FileManager.default.createSymbolicLink(at: script, withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        #expect(throws: PluginError.self) { try PluginPackage.read(at: folder) }
    }

    @Test func rejectsHugeAndMissingFiles() throws {
        let box = try Sandbox()
        let huge = try box.plugin("huge", source: String(repeating: "a", count: PluginPackage.sourceLimit + 1))
        #expect(throws: PluginError.self) { try PluginPackage.read(at: huge) }
        #expect(throws: PluginError.self) { try PluginPackage.read(at: box.url) }
    }

    @Test func rejectsSwappedPlugin() throws {
        let box = try Sandbox()
        _ = try box.plugin("com.example.other.orbeplugin")
        #expect(throws: PluginError.self) { try PluginLibrary(root: box.url).load("com.example.other") }
    }
}

@Suite struct PluginNodeTests {
    @Test func parsesTree() throws {
        let node = try PluginNode.parse(#"{"type":"row","children":[{"type":"text","text":"Oi"},{"type":"button","text":"+","action":"add","value":{"n":1}}]}"#)
        #expect(node.kind == .row)
        #expect(node.children.map(\.kind) == [.text, .button])
        #expect(node.children[1].payload == #"{"n":1}"#)
    }

    @Test func clampsNumbersAndText() throws {
        let node = try PluginNode.parse("{\"type\":\"ring\",\"progress\":9,\"spacing\":-5,\"text\":\"\(String(repeating: "a", count: 900))\"}")
        #expect(node.progress == 1)
        #expect(node.spacing == 0)
        #expect(node.text.count == PluginNode.maxText)
    }

    @Test func rejectsInvalidDeepAndLargeTrees() {
        var deep = #"{"type":"text"}"#
        for _ in 0..<PluginNode.maxDepth { deep = "{\"type\":\"row\",\"children\":[\(deep)]}" }
        let many = Array(repeating: #"{"type":"text"}"#, count: PluginNode.maxNodes).joined(separator: ",")
        for json in ["", "null", "[]", #"{"type":"webview"}"#, deep, "{\"type\":\"row\",\"children\":[\(many)]}"] {
            #expect(throws: PluginError.self) { try PluginNode.parse(json) }
        }
    }
}

@Suite struct PluginStorageTests {
    @Test func replacesRemovesAndLimits() {
        var storage = PluginStorage()
        let half = String(repeating: "a", count: PluginStorage.limit / 2 + 1)
        // #expect cannot call mutating functions directly.
        let results = [("a", half), ("a", half), ("b", half), ("a", nil), ("b", half)].map { storage.apply(key: $0.0, value: $0.1) }
        #expect(results == [true, true, false, true, true])
        #expect(Array(storage.values.keys) == ["b"])
    }
}

@Suite struct LayoutTests {
    @Test func unknownWidgetsDoNotDiscardThePage() throws {
        let json = """
        {"id":"\(UUID())","name":"P","symbol":"s","columns":14,"widgets":[
          {"id":"\(UUID())","kind":"music","size":"wide"},
          {"id":"\(UUID())","kind":"from-the-future","size":"wide"}]}
        """
        let page = try JSONDecoder().decode(WidgetPage.self, from: Data(json.utf8))
        #expect(page.widgets.map(\.kind) == [.music])
        #expect(page.columns == 14)
    }

    @Test func pluginWidgetsSurviveARoundTrip() throws {
        let page = WidgetPage(name: "P", symbol: "s", widgets: [WidgetInstance(kind: .plugin, size: .small, pluginID: "com.example.demo")])
        #expect(try JSONDecoder().decode(WidgetPage.self, from: JSONEncoder().encode(page)) == page)
        #expect(!WidgetKind.builtIn.contains(.plugin))
    }
}
