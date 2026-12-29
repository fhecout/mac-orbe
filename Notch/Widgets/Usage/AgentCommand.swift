import Foundation

/// Executa uma ferramenta de linha de comando e devolve a resposta. Bloqueia, então roda fora da thread principal.
struct AgentCommand {
    enum Failure: Error { case notStarted, timedOut, failed }

    let executable: URL
    let arguments: [String]
    let searchPath: String
    var input: [String] = []
    /// Variáveis a mais só para esta execução.
    var environment: [String: String] = [:]
    /// Reconhece a linha da resposta quando a ferramenta não termina sozinha.
    var isAnswer: ((Data) -> Bool)?
    var timeout: TimeInterval = 20

    func run() throws -> Data {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("orbe-uso-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let process = Process(), stdin = Pipe(), stdout = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.environment = ProcessInfo.processInfo.environment
            .merging(["PATH": searchPath]) { $1 }
            .merging(environment) { $1 }
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }

        let collector = OutputCollector(isAnswer: isAnswer)
        stdout.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil }
            collector.append(chunk)
        }
        defer { stdout.fileHandleForReading.readabilityHandler = nil }
        do { try process.run() } catch { throw Failure.notStarted }

        send(to: stdin.fileHandleForWriting)
        if isAnswer == nil { try? stdin.fileHandleForWriting.close() }
        let answered = collector.wait(timeout: timeout)
        if isAnswer != nil { try? stdin.fileHandleForWriting.close() }

        stop(process, exited: exited, grace: answered ? 5 : 0)
        guard answered else { throw Failure.timedOut }
        guard let answer = collector.answer, isAnswer != nil || process.terminationStatus == 0 else { throw Failure.failed }
        return answer
    }

    private func send(to handle: FileHandle) {
        // Sem isto, escrever para uma ferramenta que já fechou encerraria o Mac Orbe.
        _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
        for line in input { try? handle.write(contentsOf: Data((line + "\n").utf8)) }
    }

    private func stop(_ process: Process, exited: DispatchSemaphore, grace: TimeInterval) {
        if exited.wait(timeout: .now() + grace) == .success { return }
        process.terminate()
        if exited.wait(timeout: .now() + 2) == .success { return }
        kill(process.processIdentifier, SIGKILL)
        exited.wait()
    }
}

private final class OutputCollector {
    private let isAnswer: ((Data) -> Bool)?
    private let lock = NSLock()
    private let done = DispatchSemaphore(value: 0)
    private var output = Data()
    private var found: Data?
    private var isFinished = false

    init(isAnswer: ((Data) -> Bool)?) { self.isAnswer = isAnswer }

    var answer: Data? { lock.withLock { found } }

    func append(_ chunk: Data) {
        lock.withLock {
            guard !isFinished else { return }
            output.append(chunk)
            if let isAnswer {
                found = output.split(separator: UInt8(ascii: "\n")).map { Data($0) }.first(where: isAnswer)
            } else if chunk.isEmpty {
                found = output
            }
            guard found != nil || chunk.isEmpty else { return }
            isFinished = true
            done.signal()
        }
    }

    func wait(timeout: TimeInterval) -> Bool { done.wait(timeout: .now() + timeout) == .success }
}
