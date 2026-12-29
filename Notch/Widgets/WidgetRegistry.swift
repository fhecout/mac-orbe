import SwiftUI

/// Ponto único que liga cada tipo de widget à sua view.
/// Para criar um widget novo: acrescente um caso em WidgetKind (Core/WidgetLayout.swift),
/// crie a view em Widgets/<Nome>/ e adicione uma linha aqui.
enum WidgetRegistry {
    @ViewBuilder
    static func view(for instance: WidgetInstance) -> some View {
        switch instance.kind {
        case .music: MusicWidget(size: instance.size)
        case .calendar: CalendarWidget(size: instance.size)
        case .fileTray: FileTrayWidget(size: instance.size)
        case .clipboard: ClipboardWidget(size: instance.size)
        case .mirror: MirrorWidget(size: instance.size, instanceID: instance.id)
        case .shortcuts: ShortcutsWidget(size: instance.size)
        case .system: SystemWidget(size: instance.size)
        case .timer: TimerWidget(size: instance.size)
        case .notes: NotesWidget(size: instance.size)
        case .agents: AgentsWidget(size: instance.size)
        case .usage: UsageWidget(size: instance.size)
        case .claude: ClaudeCard(size: instance.size)
        case .chatgpt: ChatGPTCard(size: instance.size)
        case .whatsapp: WhatsAppCard(size: instance.size)
        case .discord: DiscordCard(size: instance.size)
        case .prompter: PrompterWidget(size: instance.size)
        case .plugin: PluginWidget(pluginID: instance.pluginID, size: instance.size)
        }
    }
}
