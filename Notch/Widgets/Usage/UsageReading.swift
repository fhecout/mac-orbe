import Foundation

struct UsageWindow: Equatable {
    enum Kind: Int, CaseIterable { case fiveHours, week, month }

    let kind: Kind
    let usedPercentage: Double
    let resetsAt: Date

    /// Uma sessão parada pode repetir um número antigo. Na mesma janela o uso só cresce, então vale o maior.
    static func newest(_ new: UsageWindow?, _ previous: UsageWindow?) -> UsageWindow? {
        guard let new, let previous else { return new ?? previous }
        let isSameWindow = abs(new.resetsAt.timeIntervalSince(previous.resetsAt)) <= 60
        if isSameWindow { return new.usedPercentage >= previous.usedPercentage ? new : previous }
        return new.resetsAt > previous.resetsAt ? new : previous
    }
}

struct UsageReading: Equatable {
    let windows: [UsageWindow]

    init(windows: [UsageWindow]) {
        self.windows = windows.sorted { $0.kind.rawValue < $1.kind.rawValue }
    }

    subscript(kind: UsageWindow.Kind) -> UsageWindow? { windows.first { $0.kind == kind } }

    func merged(with previous: UsageReading) -> UsageReading {
        UsageReading(windows: UsageWindow.Kind.allCases.compactMap { .newest(self[$0], previous[$0]) })
    }
}

/// Campo `rate_limits` que o Claude Code entrega à status line.
struct ClaudeRateLimits: Decodable {
    private struct Window: Decodable {
        let usedPercentage: Double
        let resetsAt: Date
    }

    private let fiveHour: Window?
    private let sevenDay: Window?

    static func reading(from data: Data) throws -> UsageReading {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .secondsSince1970
        let limits = try decoder.decode(ClaudeRateLimits.self, from: data)
        return UsageReading(windows: [
            limits.fiveHour.map { UsageWindow(kind: .fiveHours, usedPercentage: $0.usedPercentage, resetsAt: $0.resetsAt) },
            limits.sevenDay.map { UsageWindow(kind: .week, usedPercentage: $0.usedPercentage, resetsAt: $0.resetsAt) },
        ].compactMap { $0 })
    }
}
