import Foundation

/// Ferramentas que informam o uso do plano por um comando próprio, com o login que a pessoa já fez nelas.
enum UsageAgent: String, CaseIterable, Identifiable {
    case codex, antigravity, grok

    var id: String { rawValue }

    var name: String {
        switch self {
        case .codex: return "Codex"
        case .antigravity: return "Antigravity"
        case .grok: return "Grok"
        }
    }

    var company: String {
        switch self {
        case .codex: return "a OpenAI"
        case .antigravity: return "o Google"
        case .grok: return "a xAI"
        }
    }

    var executable: String { self == .antigravity ? "agy" : rawValue }

    var arguments: [String] {
        switch self {
        // Com plugins ligados, o Codex baixa um repositório a cada consulta.
        case .codex: return ["app-server", "--disable", "plugins"]
        case .antigravity, .grok: return ["usage", "--json"]
        }
    }

    /// Mensagens do protocolo do `codex app-server`, uma por linha.
    var input: [String] {
        guard self == .codex else { return [] }
        return [
            #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"mac-orbe","title":"Mac Orbe","version":"1"}}}"#,
            #"{"method":"initialized"}"#,
            #"{"id":2,"method":"account/rateLimits/read"}"#,
        ]
    }

    /// O Codex continua aberto depois de responder; os outros terminam sozinhos.
    var isAnswer: ((Data) -> Bool)? {
        guard self == .codex else { return nil }
        return { (try? JSONDecoder().decode(CodexAnswer.Envelope.self, from: $0))?.id == 2 }
    }

    func reading(from answer: Data) throws -> UsageReading {
        let windows: [UsageWindow]
        switch self {
        case .codex: windows = try CodexAnswer.windows(in: answer)
        case .antigravity: windows = try AntigravityAnswer.windows(in: answer)
        case .grok: windows = try GrokAnswer.windows(in: answer)
        }
        guard !windows.isEmpty else { throw UsageAnswerError.noLimits }
        return UsageReading(windows: windows)
    }
}

enum UsageAnswerError: Error { case noLimits }

private struct CodexAnswer: Decodable {
    struct Envelope: Decodable { let id: Int? }
    struct Result: Decodable { let rateLimits: Limits }
    struct Limits: Decodable { let primary, secondary: Window? }
    struct Window: Decodable {
        let usedPercent: Double
        let windowDurationMins: Int?
        let resetsAt: Double?
    }

    let result: Result

    static func windows(in data: Data) throws -> [UsageWindow] {
        let limits = try JSONDecoder().decode(CodexAnswer.self, from: data).result.rateLimits
        return [limits.primary, limits.secondary].compactMap { window in
            guard let window, let kind = kind(minutes: window.windowDurationMins), let reset = window.resetsAt else { return nil }
            return UsageWindow(kind: kind, usedPercentage: window.usedPercent, resetsAt: Date(timeIntervalSince1970: reset))
        }
    }

    private static func kind(minutes: Int?) -> UsageWindow.Kind? {
        let day = 24 * 60
        switch minutes {
        case 5 * 60: return .fiveHours
        case 7 * day: return .week
        case .some(28 * day...31 * day): return .month
        default: return nil
        }
    }
}

private struct AntigravityAnswer: Decodable {
    struct Command: Decodable { let data: Usage }
    struct Usage: Decodable { let groups: [Group] }
    struct Group: Decodable { let buckets: [Bucket] }
    struct Bucket: Decodable {
        let window: String?
        let remainingFraction: Double?
        let resetTime: String?
    }

    let command: Command

    /// Cada grupo de modelos tem a própria cota. Vale a mais gasta, que é a que acaba primeiro.
    static func windows(in data: Data) throws -> [UsageWindow] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let buckets = try decoder.decode(AntigravityAnswer.self, from: data).command.data.groups.flatMap(\.buckets)
        let windows = buckets.compactMap { bucket -> UsageWindow? in
            guard let kind = UsageWindow.Kind(period: bucket.window), let remaining = bucket.remainingFraction,
                  let reset = Date(iso8601: bucket.resetTime) else { return nil }
            return UsageWindow(kind: kind, usedPercentage: (1 - remaining) * 100, resetsAt: reset)
        }
        return Dictionary(grouping: windows, by: \.kind).values.compactMap { sameKind in
            sameKind.max { $0.usedPercentage < $1.usedPercentage }
        }
    }
}

private struct GrokAnswer: Decodable {
    let status: String
    let period: String
    let usedPercent: Double
    let resetsAt: String

    static func windows(in data: Data) throws -> [UsageWindow] {
        let answer = try JSONDecoder().decode(GrokAnswer.self, from: data)
        guard answer.status == "ok", let kind = UsageWindow.Kind(period: answer.period), let reset = Date(iso8601: answer.resetsAt) else { return [] }
        return [UsageWindow(kind: kind, usedPercentage: answer.usedPercent, resetsAt: reset)]
    }
}

private extension UsageWindow.Kind {
    init?(period: String?) {
        guard let period = period?.lowercased() else { return nil }
        if period.contains("week") {
            self = .week
        } else if period.contains("month") {
            self = .month
        } else if period.contains("hour") || period == "5h" {
            self = .fiveHours
        } else {
            return nil
        }
    }
}

private extension Date {
    init?(iso8601 text: String?) {
        guard let text else { return nil }
        let withFraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        guard let date = (try? Date(text, strategy: .iso8601)) ?? (try? Date(text, strategy: withFraction)) else { return nil }
        self = date
    }
}
