import Foundation

/// Acha ferramentas de linha de comando nas pastas do PATH do terminal da pessoa. Não executa nenhuma delas.
struct CommandLocator {
    let folders: [String]

    var searchPath: String { folders.joined(separator: ":") }

    /// Abre o shell de login para ler o PATH, então demora. Chame fora da thread principal.
    static func load() -> CommandLocator {
        let home = NSHomeDirectory()
        var folders = ["\(home)/.npm-global/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin",
                       "\(home)/.bun/bin", "\(home)/.volta/bin", "/usr/bin", "/bin"]
        if let shell = loginPath() { folders = shell.split(separator: ":").map(String.init) + folders }
        var seen = Set<String>()
        return CommandLocator(folders: folders.filter { !$0.isEmpty && seen.insert($0).inserted })
    }

    func find(_ name: String) -> String? {
        folders.map { $0 + "/" + name }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// PATH do shell de login, para achar o Codex e o Node instalados pelo npm, Homebrew ou nvm.
    private static func loginPath() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lic", "printf '\\n__ORBE__%s\\n' \"$PATH\""]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 6, execute: killer)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        let text = String(data: data, encoding: .utf8) ?? ""
        return text.components(separatedBy: "\n").last { $0.hasPrefix("__ORBE__") }.map { String($0.dropFirst(8)) }
    }
}
