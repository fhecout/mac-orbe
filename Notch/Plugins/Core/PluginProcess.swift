import Foundation

/// App side of one plugin process. Kills the process if it stops answering.
final class PluginProcess: @unchecked Sendable {
    enum Ending: Equatable { case stopped, crashed, timedOut, flooded }

    /// Largest line accepted from the plugin.
    static let lineLimit = 2 * 1024 * 1024

    /// Both are called on the main queue. Set them before `start()`.
    var onMessage: ((PluginMessage) -> Void)?
    var onEnd: ((Ending) -> Void)?

    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let timeout: TimeInterval
    private let queue = DispatchQueue(label: "notch.plugin.process", qos: .userInitiated)

    // Everything below is only touched on `queue`.
    private var buffer = Data()
    private var pending = Set<Int>()
    private var lastSeq = 0
    private var ending: Ending?
    private var outputClosed = false
    private var exited = false

    init(executable: URL, arguments: [String], timeout: TimeInterval) {
        self.timeout = timeout
        process.executableURL = executable
        process.arguments = arguments
        // The plugin must not see tokens or paths from the user's environment.
        process.environment = [:]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
    }

    func start() {
        queue.async { [self] in
            // Writing to a process that already left must fail, not raise SIGPIPE and take the app down.
            _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            output.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                if data.isEmpty { handle.readabilityHandler = nil }
                self?.queue.async { self?.receive(data) }
            }
            process.terminationHandler = { [weak self] _ in
                self?.queue.async { self?.exited = true; self?.finishIfNeeded() }
            }
            do {
                try process.run()
            } catch {
                output.fileHandleForReading.readabilityHandler = nil
                outputClosed = true
                exited = true
                finishIfNeeded()
            }
        }
    }

    func send(_ command: PluginCommand) {
        queue.async { [self] in
            guard ending == nil, !exited else { return }
            lastSeq += 1
            let seq = lastSeq
            var command = command
            command.seq = seq
            guard var data = try? JSONEncoder().encode(command) else { return }
            data.append(0x0A)
            pending.insert(seq)
            // Loading also covers the time to launch the process.
            let limit = command.kind == .load ? timeout + 5 : timeout
            queue.asyncAfter(deadline: .now() + limit) { [weak self] in
                guard let self, self.pending.contains(seq) else { return }
                self.kill(.timedOut)
            }
            try? input.fileHandleForWriting.write(contentsOf: data)
        }
    }

    func stop() {
        queue.async { self.kill(.stopped) }
    }

    private func kill(_ reason: Ending) {
        guard ending == nil, !exited else { return }
        ending = reason
        if process.isRunning { Darwin.kill(process.processIdentifier, SIGKILL) }
    }

    private func receive(_ data: Data) {
        guard !data.isEmpty else {
            outputClosed = true
            finishIfNeeded()
            return
        }
        guard ending == nil else { return }
        buffer.append(data)
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<end]
            if let message = try? JSONDecoder().decode(PluginMessage.self, from: line) { deliver(message) }
            buffer = Data(buffer[buffer.index(after: end)...])
        }
        if buffer.count > Self.lineLimit { kill(.flooded) }
    }

    private func deliver(_ message: PluginMessage) {
        if message.kind == .done {
            if let seq = message.seq { pending.remove(seq) }
            return
        }
        DispatchQueue.main.async { self.onMessage?(message) }
    }

    /// Waits for both the exit and the end of the output, so the last message is never lost.
    private func finishIfNeeded() {
        guard exited, outputClosed else { return }
        pending.removeAll()
        let result = ending ?? .crashed
        DispatchQueue.main.async {
            self.onEnd?(result)
            self.onEnd = nil
            self.onMessage = nil
        }
    }
}
