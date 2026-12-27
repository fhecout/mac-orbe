import Foundation
import Testing
@testable import OrbeCore

private final class BundleMarker {}

/// Uses real, isolated processes. macOS does not allow a sandbox inside another one,
/// so these tests fail when the terminal itself is sandboxed.
@MainActor @Suite(.serialized) struct PluginRuntimeTests {
    private nonisolated static let tool = Bundle(for: BundleMarker.self).bundleURL.deletingLastPathComponent().appendingPathComponent("PluginHostTool")

    private final class Saved { var values: [String: String] = [:] }

    private func makeRuntime(_ source: String, changes: [String: Any] = [:], approved: [String] = [], executable: URL = tool,
                             saved: Saved = Saved(), timeout: TimeInterval = 1) -> PluginRuntime {
        PluginRuntime(package: makePackage(source, changes), approvedHosts: approved, storage: saved.values,
                      executable: executable, timeout: timeout, grace: 0.1) { saved.values = $0 }
    }

    private func wait(_ seconds: Double = 10, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    @Test func drawsAndAnswersActions() async {
        let saved = Saved()
        let runtime = makeRuntime("""
        orbe.on('add', (v) => orbe.storage.set('n', orbe.storage.get('n', 0) + v));
        orbe.render(() => orbe.ui.text(orbe.storage.get('n', 0)));
        """, saved: saved)
        runtime.show(size: "small")
        #expect(await wait { runtime.trees["small"]?.text == "0" }, "\(runtime.failure ?? "")")
        runtime.perform(action: "add", payload: "3")
        #expect(await wait { runtime.trees["small"]?.text == "3" })
        #expect(saved.values == ["n": "3"])
        runtime.shutDown()
    }

    @Test func stopsWhenHiddenAndKeepsDataWhenShownAgain() async {
        let runtime = makeRuntime("""
        orbe.on('add', () => orbe.storage.set('n', orbe.storage.get('n', 0) + 1));
        orbe.render(({ size }) => orbe.ui.text(size + orbe.storage.get('n', 0)));
        """)
        runtime.show(size: "small")
        #expect(await wait { runtime.trees["small"] != nil })
        runtime.perform(action: "add", payload: nil)
        #expect(await wait { runtime.trees["small"]?.text == "small1" })
        runtime.hide(size: "small")
        #expect(await wait { !runtime.isRunning })
        #expect(!runtime.halted)
        runtime.show(size: "medium")
        #expect(await wait { runtime.trees["medium"]?.text == "medium1" })
        runtime.shutDown()
    }

    @Test func infiniteLoopIsKilledAndOnlyRestartsOnRequest() async {
        let runtime = makeRuntime("orbe.on('hang', () => { while (true) {} }); orbe.render(() => orbe.ui.text('ok'))")
        runtime.show(size: "small")
        #expect(await wait { runtime.trees["small"] != nil })
        runtime.perform(action: "hang", payload: nil)
        #expect(await wait { runtime.halted })
        #expect(runtime.failure == "O plugin travou e foi encerrado.")
        runtime.show(size: "medium")
        #expect(!runtime.isRunning)
        runtime.retry()
        #expect(await wait { runtime.trees["medium"] != nil })
        #expect(runtime.failure == nil)
        runtime.shutDown()
    }

    @Test func stuckProcessLeavesWhenTheAppIsGone() async throws {
        let process = Process()
        let input = Pipe(), output = Pipe()
        process.executableURL = Self.tool
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        // The first command proves the process is ready; the second one never returns.
        for (seq, source) in ["1", "while (true) {}"].enumerated() {
            var command = PluginCommand.load(source: source, storage: [:])
            command.seq = seq
            try input.fileHandleForWriting.write(contentsOf: JSONEncoder().encode(command) + Data("\n".utf8))
        }
        #expect(!output.fileHandleForReading.availableData.isEmpty)
        #expect(process.isRunning)
        // Same effect as the app quitting or crashing.
        try input.fileHandleForWriting.close()
        let left = await wait(5) { !process.isRunning }
        #expect(left)
        if !left { kill(process.processIdentifier, SIGKILL) }
    }

    @Test func missingExecutableIsReported() async {
        let runtime = makeRuntime("1", executable: URL(fileURLWithPath: "/nonexistent"))
        runtime.show(size: "small")
        #expect(await wait { runtime.halted })
        #expect(runtime.failure != nil)
    }

    @Test func domainOutsideTheApprovedListIsRefused() async {
        // Declared in the manifest, but the user never approved it.
        let runtime = makeRuntime("""
        let t = '-';
        orbe.on('go', async () => { try { await orbe.fetch('https://example.com') } catch (e) { t = e.message } });
        orbe.render(() => orbe.ui.text(t));
        """, changes: ["permissions": ["network": ["example.com"]]])
        runtime.show(size: "small")
        #expect(await wait { runtime.trees["small"] != nil })
        runtime.perform(action: "go", payload: nil)
        #expect(await wait { runtime.trees["small"]?.text.contains("não tem permissão") == true })
        runtime.shutDown()
    }

    @Test func dateLocaleAndRegexWorkInsideTheSandbox() async {
        let runtime = makeRuntime("""
        orbe.render(() => orbe.ui.text([new Date(2026, 0, 5).toLocaleDateString('pt-BR'), (1234.5).toLocaleString('pt-BR'),
          new Intl.DateTimeFormat('ja-JP', { timeZone: 'Asia/Tokyo' }).format(new Date(0)), 'ção'.replace(/ç/u, 'c')].join(' ')))
        """)
        runtime.show(size: "small")
        #expect(await wait { runtime.trees["small"] != nil }, "\(runtime.failure ?? "")")
        #expect(runtime.trees["small"]?.text == "05/01/2026 1.234,5 1970/1/1 cão")
        runtime.shutDown()
    }
}
