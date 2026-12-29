import Foundation

/// A status line que a pessoa já usava vira o último argumento do script, que continua rodando ela.
struct ClaudeStatusLine {
    private static let field = "statusLine"

    let scriptPath: String
    let accountID: String

    func isConnected(in settings: Data) -> Bool {
        guard let command = try? Self.statusLine(in: settings)?["command"] as? String else { return false }
        return command.hasPrefix(ownCommand)
    }

    func connect(to settings: Data) throws -> Data {
        guard !isConnected(in: settings) else { return settings }
        var statusLine = try Self.statusLine(in: settings) ?? [:]
        let previous = statusLine["command"] as? String
        statusLine["type"] = "command"
        statusLine["command"] = [ownCommand, previous?.shellQuoted].compactMap { $0 }.joined(separator: " ")
        return try JSONFieldEditor.set(Self.field, to: statusLine, in: settings)
    }

    func disconnect(from settings: Data) throws -> Data {
        guard isConnected(in: settings), var statusLine = try Self.statusLine(in: settings),
              let command = statusLine["command"] as? String else { return settings }
        let previous = command.dropFirst(ownCommand.count).trimmingCharacters(in: .whitespaces)
        guard !previous.isEmpty else { return try JSONFieldEditor.set(Self.field, to: nil, in: settings) }
        statusLine["command"] = previous.shellUnquoted
        return try JSONFieldEditor.set(Self.field, to: statusLine, in: settings)
    }

    private var ownCommand: String { "\(scriptPath.shellQuoted) \(accountID.shellQuoted)" }

    private static func statusLine(in settings: Data) throws -> [String: Any]? {
        try JSONFieldEditor.object(in: settings)[field] as? [String: Any]
    }
}

private extension String {
    var shellQuoted: String { "'" + replacingOccurrences(of: "'", with: "'\\''") + "'" }
    var shellUnquoted: String { dropFirst().dropLast().replacingOccurrences(of: "'\\''", with: "'") }
}
