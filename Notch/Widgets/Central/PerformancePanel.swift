import SwiftUI

/// O que está usando o processador e a memória, por aplicativo.
struct PerformancePanel: View {
    enum Measure { case cpu, memory }

    @ObservedObject private var system = AppEnvironment.shared.system
    @ObservedObject private var usage = AppEnvironment.shared.processes
    @State private var measure = PerformancePanel.start.measure
    @State private var opened = PerformancePanel.start.opened
    /// Como a tela abre. Só os testes mudam.
    static var start: (measure: Measure, opened: String?) = (.cpu, nil)

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: 10) {
                summary(.cpu, title: "Processador", value: system.metrics.cpu, tint: NotchColors.blue) {
                    HStack(alignment: .bottom, spacing: 10) {
                        OrbeTreadmill(cpu: system.metrics.cpu).frame(width: 74, height: 56)
                        VStack(alignment: .leading, spacing: 5) {
                            Sparkline(values: system.metrics.cpuHistory, tint: NotchColors.blue).frame(maxHeight: .infinity)
                            Text(heat).font(NotchFont.micro()).foregroundStyle(NotchColors.textSecondary).lineLimit(1)
                        }
                    }
                    .frame(height: 60)
                }
                .staggeredEntrance(0)
                summary(.memory, title: "Memória", value: system.metrics.memory, tint: NotchColors.purple) {
                    MemoryBlocks(used: system.metrics.memory, totalGB: system.metrics.memoryTotalGB / 1.073741824, groups: usage.groups)
                        .frame(height: 34)
                    Text(memoryText).font(NotchFont.micro()).foregroundStyle(NotchColors.textSecondary).lineLimit(1).padding(.top, 3)
                    Text(pressureText).font(NotchFont.micro()).foregroundStyle(pressureTint).lineLimit(1)
                }
                .staggeredEntrance(1)
            }
            .frame(width: 290)
            CentralCard(padding: 0) { list }.staggeredEntrance(2)
        }
        .onAppear { system.beginViewing(); usage.beginViewing() }
        .onDisappear { system.endViewing(); usage.endViewing() }
    }

    private func summary<C: View>(_ m: Measure, title: String, value: Double, tint: Color, @ViewBuilder detail: () -> C) -> some View {
        let selected = measure == m
        return Button { withAnimation(NetworkUsageService.listAnimation) { measure = m; opened = nil } } label: {
            CentralCard {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(title).font(NotchFont.title(0.95)).foregroundStyle(.white)
                        Spacer()
                        Text(value.percentText).font(NotchFont.digits(20)).foregroundStyle(tint).contentTransition(.numericText())
                    }
                    Spacer(minLength: 0)
                    detail()
                }
            }
            .overlay(RoundedRectangle(cornerRadius: NotchSpacing.cardRadius, style: .continuous)
                .strokeBorder(selected ? tint.opacity(0.75) : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.98))
        .help("Ver o que mais usa: \(title.lowercased())")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var sorted: [ProcessUsageService.Group] {
        let list = usage.groups.sorted { measure == .cpu ? $0.cpu > $1.cpu : $0.memory > $1.memory }
        return Array(list.prefix(14))
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(measure == .cpu ? "O que mais usa o processador" : "O que mais usa a memória")
                    .font(NotchFont.title(0.95)).foregroundStyle(.white)
                Spacer()
                PillButton(title: "Monitor de Atividade") { AppIdentity.open(bundleID: "com.apple.ActivityMonitor") }
            }
            .frame(height: 22)
            .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 4)
            if usage.groups.isEmpty || (measure == .cpu && !usage.hasCPU) {
                CentralSkeleton()
            } else {
                let groups = sorted
                let top = max(measure == .cpu ? groups.first?.cpu ?? 0 : groups.first?.memory ?? 0, 0.000_1)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(groups) { g in
                            ProcessGroupRow(group: g, measure: measure, top: top, open: opened == g.id) {
                                withAnimation(NetworkUsageService.listAnimation) { opened = opened == g.id ? nil : g.id }
                            }
                        }
                    }
                    .padding(.horizontal, 6).padding(.bottom, 8)
                }
                .scrollIndicators(.never)
            }
        }
    }

    private var heat: String {
        switch ProcessInfo.processInfo.thermalState {
        case .fair: return "Um pouco quente"
        case .serious: return "Quente, o Mac está segurando a velocidade"
        case .critical: return "Quente demais"
        default: return "Temperatura normal"
        }
    }

    private var memoryText: String {
        let m = system.metrics
        var text = String(format: "%.1f de %.0f GB em uso", locale: .current, m.memoryUsedGB, m.memoryTotalGB / 1.073741824)
        if usage.swapGB >= 0.1 { text += String(format: ", %.1f GB no disco", locale: .current, usage.swapGB) }
        return text
    }

    private var pressureText: String {
        switch usage.pressure {
        case .normal: return "Memória suficiente agora"
        case .warning: return "A memória está apertada"
        case .critical: return "Falta memória: feche algum aplicativo"
        }
    }

    private var pressureTint: Color {
        switch usage.pressure {
        case .normal: return NotchColors.green
        case .warning: return NotchColors.yellow
        case .critical: return NotchColors.red
        }
    }
}

private struct ProcessGroupRow: View {
    let group: ProcessUsageService.Group
    let measure: PerformancePanel.Measure
    let top: Double
    let open: Bool
    let toggle: () -> Void
    @State private var hovering = false

    private var tint: Color { group.owner.color }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 9) {
                    OwnerIcon(owner: group.owner)
                    Text(group.owner.name).font(NotchFont.body()).foregroundStyle(.white).lineLimit(1).frame(width: 170, alignment: .leading)
                    BarGauge(progress: value(group.cpu, group.memory) / top, tint: tint, height: 8)
                    Text(text(group.cpu, group.memory)).font(NotchFont.digits(11, weight: .medium)).foregroundStyle(.white)
                        .contentTransition(.numericText()).frame(width: 62, alignment: .trailing)
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(NotchColors.textSecondary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .padding(.horizontal, 6)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(hovering || open ? 0.07 : 0)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .accessibilityLabel("\(group.owner.name), \(text(group.cpu, group.memory))")
            .accessibilityHint(open ? "Esconder processos" : "Mostrar processos")
            if open {
                VStack(spacing: 0) {
                    ForEach(details) { item in
                        HStack {
                            Text(item.name).lineLimit(1)
                            Spacer()
                            Text("\(item.cpu.cpuText) de CPU").frame(width: 84, alignment: .trailing)
                            Text(ProcessUsageService.size(item.memory)).frame(width: 62, alignment: .trailing)
                        }
                        .font(NotchFont.digits(10, weight: .regular))
                        .foregroundStyle(NotchColors.textSecondary)
                        .frame(height: 18)
                    }
                    if group.items.count > details.count {
                        Text("e mais \(group.items.count - details.count) processos").font(NotchFont.micro())
                            .foregroundStyle(NotchColors.textSecondary).frame(maxWidth: .infinity, alignment: .leading).frame(height: 18)
                    }
                }
                .padding(.leading, 37).padding(.trailing, 24).padding(.bottom, 4)
                .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
    }

    private var details: [ProcessUsageService.Item] {
        Array(group.items.sorted { value($0.cpu, $0.memory) > value($1.cpu, $1.memory) }.prefix(5))
    }

    private func value(_ cpu: Double, _ memory: Double) -> Double { measure == .cpu ? cpu : memory }
    private func text(_ cpu: Double, _ memory: Double) -> String { measure == .cpu ? cpu.cpuText : ProcessUsageService.size(memory) }
}

private extension Double {
    var cpuText: String { String(format: "%.1f%%", locale: .current, self * 100) }
}
