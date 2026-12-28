import AppKit
import Carbon.HIToolbox

enum HotKeyAction: String, CaseIterable, Codable, Identifiable {
    case toggle, music, calendar, tray, note, timer, pin, screenshot
    var id: String { rawValue }

    var title: String {
        switch self {
        case .toggle: return "Abrir notch"
        case .music: return "Mostrar música"
        case .calendar: return "Mostrar calendário"
        case .tray: return "Abrir bandeja"
        case .note: return "Criar nota"
        case .timer: return "Iniciar temporizador"
        case .pin: return "Fixar painel"
        case .screenshot: return "Tirar print da tela"
        }
    }

    var fourCC: UInt32 { UInt32(HotKeyAction.allCases.firstIndex(of: self)! + 1) }
}

struct KeyCombo: Codable, Equatable {
    var keyCode: UInt32
    /// Modificadores no formato do Carbon.
    var modifiers: UInt32
    var label: String

    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + label
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        return m
    }
}

/// Atalhos globais pela API pública do Carbon (RegisterEventHotKey).
/// Não captura o teclado nem exige permissão de Acessibilidade.
final class HotKeyManager: ObservableObject {
    @Published private(set) var combos: [HotKeyAction: KeyCombo] = [:]
    var onAction: ((HotKeyAction) -> Void)?
    private var refs: [HotKeyAction: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    fileprivate static weak var current: HotKeyManager?

    static let defaults: [HotKeyAction: KeyCombo] = {
        let m = UInt32(controlKey | optionKey)
        return [
            .toggle: KeyCombo(keyCode: UInt32(kVK_ANSI_N), modifiers: m, label: "N"),
            .music: KeyCombo(keyCode: UInt32(kVK_ANSI_M), modifiers: m, label: "M"),
            .calendar: KeyCombo(keyCode: UInt32(kVK_ANSI_C), modifiers: m, label: "C"),
            .tray: KeyCombo(keyCode: UInt32(kVK_ANSI_B), modifiers: m, label: "B"),
            .note: KeyCombo(keyCode: UInt32(kVK_ANSI_O), modifiers: m, label: "O"),
            .timer: KeyCombo(keyCode: UInt32(kVK_ANSI_T), modifiers: m, label: "T"),
            .pin: KeyCombo(keyCode: UInt32(kVK_ANSI_P), modifiers: m, label: "P"),
            .screenshot: KeyCombo(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(cmdKey | shiftKey), label: "S"),
        ]
    }()

    private static let knownKey = "hotkeysKnown"

    init() {
        if let data = UserDefaults.standard.data(forKey: "hotkeys"),
           let saved = try? JSONDecoder().decode([String: KeyCombo].self, from: data) {
            for (k, v) in saved { if let a = HotKeyAction(rawValue: k) { combos[a] = v } }
            // Ação que chegou numa atualização: ganha o atalho padrão uma vez, se ninguém estiver usando a combinação.
            let known = Set(UserDefaults.standard.stringArray(forKey: Self.knownKey) ?? ["toggle", "music", "calendar", "tray", "note", "timer", "pin"])
            for (action, combo) in HotKeyManager.defaults where !known.contains(action.rawValue) && combos[action] == nil {
                if !combos.values.contains(where: { $0.keyCode == combo.keyCode && $0.modifiers == combo.modifiers }) { combos[action] = combo }
            }
        } else {
            combos = HotKeyManager.defaults
        }
    }

    func start() {
        HotKeyManager.current = self
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            if let action = HotKeyAction.allCases.first(where: { $0.fourCC == id.id }) {
                DispatchQueue.main.async { HotKeyManager.current?.onAction?(action) }
            }
            return noErr
        }, 1, &spec, nil, &handler)
        registerAll()
    }

    private func registerAll() {
        refs.values.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        for (action, combo) in combos {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x4E544348), id: action.fourCC) // 'NTCH'
            if RegisterEventHotKey(combo.keyCode, combo.modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                refs[action] = ref
            }
        }
    }

    func set(_ combo: KeyCombo?, for action: HotKeyAction) {
        if let combo {
            // Um atalho só pode pertencer a uma ação.
            for (a, c) in combos where c.keyCode == combo.keyCode && c.modifiers == combo.modifiers && a != action { combos[a] = nil }
            combos[action] = combo
        } else {
            combos[action] = nil
        }
        persist()
        registerAll()
    }

    func resetDefaults() {
        combos = HotKeyManager.defaults
        persist()
        registerAll()
    }

    private func persist() {
        let dict = Dictionary(uniqueKeysWithValues: combos.map { ($0.key.rawValue, $0.value) })
        UserDefaults.standard.set(try? JSONEncoder().encode(dict), forKey: "hotkeys")
        UserDefaults.standard.set(HotKeyAction.allCases.map(\.rawValue), forKey: Self.knownKey)
    }
}
