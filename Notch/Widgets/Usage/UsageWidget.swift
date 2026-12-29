import SwiftUI

extension UsageWindow.Kind {
    var title: String {
        switch self {
        case .fiveHours: return "5 horas"
        case .week: return "Semana"
        case .month: return "Mês"
        }
    }
}

extension UsageWindow {
    private static let locale = Locale(identifier: "pt_BR")

    var text: String { "\(Int(usedPercentage.rounded()))%" }

    var tint: Color { usedPercentage >= 95 ? NotchColors.red : usedPercentage >= 80 ? NotchColors.yellow : .white }

    var resetMoment: String {
        let day: TimeInterval = 86_400
        let remaining = resetsAt.timeIntervalSinceNow
        if remaining < day { return resetsAt.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Self.locale)) }
        if remaining > 7 * day { return resetsAt.formatted(.dateTime.day(.twoDigits).month(.twoDigits).locale(Self.locale)) }
        return resetsAt.formatted(.dateTime.weekday(.wide).locale(Self.locale)).replacingOccurrences(of: "-feira", with: "")
    }

    var resetText: String {
        let moment = resetMoment
        let preposition = moment.contains(":") ? "às" : moment.contains("/") ? "em" : ["sábado", "domingo"].contains(moment) ? "no" : "na"
        return "Renova \(preposition) \(moment)"
    }
}

private struct UsageLogo: View {
    let name: String
    let side: CGFloat
    private static var cache: [String: NSImage] = [:]

    var body: some View {
        Image(nsImage: Self.image(name)).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(width: side, height: side)
    }

    private static func image(_ name: String) -> NSImage {
        if let image = cache[name] { return image }
        guard let url = Bundle.main.url(forResource: name, withExtension: "svg"), let image = NSImage(contentsOf: url) else { return NSImage() }
        // O SwiftUI rasteriza o SVG no tamanho da imagem; pequena, ela sairia borrada.
        image.size = NSSize(width: 128, height: 128)
        cache[name] = image
        return image
    }
}

struct UsageRing: View {
    let source: UsageSource
    let diameter: CGFloat
    let lineWidth: CGFloat
    @ObservedObject private var usage = AppEnvironment.shared.usage

    var body: some View {
        let kind = usage.mainKind(of: source)
        let window = usage.window(source, kind)
        RingGauge(progress: (window?.usedPercentage ?? 0) / 100, tint: window.map { usage.tint(source, $0) } ?? .clear, lineWidth: lineWidth)
            .padding(lineWidth / 2)
            .overlay { UsageLogo(name: source.logo, side: diameter * 0.52) }
            .frame(width: diameter, height: diameter)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(source.fullName)
            .accessibilityValue(window.map { "\($0.text), \(kind.title)" } ?? "Sem dados")
    }
}

struct UsageCompactSide: View {
    let leading: Bool
    let height: CGFloat
    @ObservedObject private var usage = AppEnvironment.shared.usage
    @ObservedObject private var settings = AppEnvironment.shared.settings

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(usage.visible.enumerated()).filter { $0.offset.isMultiple(of: 2) == leading }, id: \.element.id) { _, source in
                // O anel fica na ponta de fora e o número, voltado para a câmera.
                HStack(spacing: 0) {
                    if !leading, settings.usagePercent { percent(source) }
                    UsageRing(source: source, diameter: min(24, height - 8), lineWidth: 2)
                        .frame(width: NotchSpacing.usageRing)
                    if leading, settings.usagePercent { percent(source) }
                }
                .frame(width: usage.itemWidth)
            }
        }
        .frame(width: usage.sideWidth, alignment: leading ? .leading : .trailing)
    }

    private func percent(_ source: UsageSource) -> some View {
        let window = usage.window(source, usage.mainKind(of: source))
        return Text(window?.text ?? "–")
            .font(NotchFont.digits(11))
            .foregroundStyle(window.map { usage.tint(source, $0) } ?? NotchColors.textSecondary)
            .lineLimit(1)
            .frame(width: NotchSpacing.usagePercent, alignment: leading ? .leading : .trailing)
    }
}

struct UsageWidget: View {
    let size: WidgetSize
    @ObservedObject private var usage = AppEnvironment.shared.usage

    var body: some View {
        if usage.visible.isEmpty {
            EmptyState(symbol: WidgetKind.usage.symbol, text: "Nenhum agente escolhido.", actionTitle: "Escolher") {
                AppEnvironment.shared.showSettings(section: .widgets)
            }
        } else if size == .small {
            small
        } else if usage.visible.count == 1 {
            single(usage.visible[0])
        } else {
            let isDense = usage.visible.count > 2
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(usage.visible) { source in
                        if source != usage.visible.first, !isDense { NotchColors.separator.frame(height: 1) }
                        row(source, isDense: isDense)
                    }
                }
            }
        }
    }

    /// Só quando há outra conta com a mesma logo.
    private func distinctLabel(_ source: UsageSource) -> String? {
        usage.visible.filter { $0.logo == source.logo }.count > 1 ? source.label : nil
    }

    private func row(_ source: UsageSource, isDense: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(spacing: isDense ? 0 : 3) {
                UsageLogo(name: source.logo, side: isDense ? 16 : 20)
                if !isDense, let label = distinctLabel(source) {
                    Text(label).font(NotchFont.micro()).foregroundStyle(NotchColors.textSecondary).lineLimit(1)
                }
            }
            .frame(width: isDense ? 16 : 42)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(source.fullName)
            ForEach(usage.kinds(of: source), id: \.self) { kind in
                UsageBar(source: source, kind: kind, isDense: isDense)
            }
        }
        .frame(height: isDense ? 28 : 55)
        .help(source.fullName)
    }

    private func single(_ source: UsageSource) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                UsageLogo(name: source.logo, side: 16)
                Text(source.name).font(NotchFont.title()).foregroundStyle(.white)
                Spacer(minLength: 4)
                if let age = usage.ageText(source) {
                    Text(age).font(NotchFont.micro()).foregroundStyle(NotchColors.textSecondary).lineLimit(1)
                }
            }
            ForEach(usage.kinds(of: source), id: \.self) { kind in
                Spacer(minLength: 4)
                UsageBar(source: source, kind: kind, isDense: false)
            }
            if usage.kinds(of: source).count == 1 { Spacer(minLength: 4) }
        }
    }

    private var small: some View {
        let count = usage.visible.count
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: min(2, count))
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(usage.visible.prefix(4)) { source in
                let kind = usage.mainKind(of: source)
                let window = usage.window(source, kind)
                VStack(spacing: count > 2 ? 3 : 5) {
                    UsageRing(source: source, diameter: count == 1 ? 60 : count == 2 ? 48 : 30, lineWidth: count > 2 ? 2.5 : 3.5)
                    Text(window?.text ?? "–").font(NotchFont.digits(count > 2 ? 11.5 : 14)).foregroundStyle(window.map { usage.tint(source, $0) } ?? NotchColors.textSecondary)
                    if count <= 2 {
                        Text(usage.isStale(source) ? usage.ageText(source) ?? "" : count == 2 ? distinctLabel(source) ?? kind.title : window?.resetText ?? "Sem dados ainda")
                            .font(NotchFont.micro()).foregroundStyle(NotchColors.textSecondary).lineLimit(1)
                    }
                }
                .help([source.fullName, usage.ageText(source)].compactMap { $0 }.joined(separator: " · "))
            }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct UsageBar: View {
    let source: UsageSource
    let kind: UsageWindow.Kind
    let isDense: Bool
    @ObservedObject private var usage = AppEnvironment.shared.usage

    var body: some View {
        let window = usage.window(source, kind)
        VStack(alignment: .leading, spacing: isDense ? 3 : 4) {
            HStack(spacing: 5) {
                Text(kind.title).foregroundStyle(.white)
                if isDense, let window { detail(window.resetMoment) }
                Spacer(minLength: 0)
                Text(window?.text ?? "–").monospacedDigit().foregroundStyle(window.map { usage.tint(source, $0) } ?? NotchColors.textSecondary)
            }
            .font(NotchFont.label())
            .lineLimit(1)
            BarGauge(progress: (window?.usedPercentage ?? 0) / 100, tint: window.map { usage.tint(source, $0) } ?? .clear)
            if !isDense { detail(usage.isStale(source) ? usage.ageText(source) ?? "" : window?.resetText ?? "Sem dados ainda") }
        }
        .accessibilityElement(children: .combine)
        .help(usage.ageText(source) ?? "")
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(NotchFont.micro()).foregroundStyle(NotchColors.textSecondary).lineLimit(1)
    }
}
