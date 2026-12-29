import Foundation

/// Entry point of the plugin process. It is the Mac Orbe executable itself, started with `--plugin-host`:
/// it never creates a window and talks to the app only through standard input and output.
enum PluginHost {
    static let argument = "--plugin-host"

    static func run() -> Never {
        let engine = PluginEngine(send: write)
        // Without isolation the plugin does not run at all.
        guard isolate() else {
            write(PluginMessage(kind: .failure, text: "O macOS não permitiu isolar o plugin, então ele não foi executado."))
            exit(2)
        }

        let inbox = Inbox()
        // Reading on another thread lets the process leave when Mac Orbe quits, even if the script is stuck in a loop.
        Thread.detachNewThread {
            while let line = readLine() {
                guard let command = try? JSONDecoder().decode(PluginCommand.self, from: Data(line.utf8)) else { continue }
                inbox.push(command)
            }
            _exit(0)
        }
        while true {
            let command = inbox.pop()
            autoreleasepool { engine.handle(command) }
            write(PluginMessage(kind: .done, seq: command.seq))
        }
    }

    private static func write(_ message: PluginMessage) {
        guard var data = try? JSONEncoder().encode(message) else { return }
        data.append(0x0A)
        do { try FileHandle.standardOutput.write(contentsOf: data) } catch { _exit(0) }
    }

    /// Applies Apple's "pure-computation" profile: no files and no network, only the pipes already open.
    /// `sandbox_init` is declared in the public <sandbox.h>, which has no Swift module, hence the lookup by name.
    private static func isolate() -> Bool {
        typealias SandboxInit = @convention(c) (UnsafePointer<CChar>, UInt64, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32
        let anyImage = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let symbol = dlsym(anyImage, "sandbox_init") else { return false }
        let namedProfile: UInt64 = 1 // SANDBOX_NAMED
        guard unsafeBitCast(symbol, to: SandboxInit.self)("pure-computation", namedProfile, nil) == 0 else { return false }
        // Checks the effect instead of trusting the return value alone.
        let probe = open("/etc/hosts", O_RDONLY)
        guard probe >= 0 else { return true }
        close(probe)
        return false
    }

    private final class Inbox: @unchecked Sendable {
        private let lock = NSLock()
        private let available = DispatchSemaphore(value: 0)
        private var items: [PluginCommand] = []

        func push(_ command: PluginCommand) {
            lock.withLock { items.append(command) }
            available.signal()
        }

        func pop() -> PluginCommand {
            available.wait()
            return lock.withLock { items.removeFirst() }
        }
    }
}
