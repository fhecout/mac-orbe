import AppKit
import SwiftUI
import CoreAudio

/// Avisa quando o som passa a sair por um fone Bluetooth e mostra a bateria dele, quando o macOS informa.
/// O nome e o tipo da saída vêm do Core Audio. A bateria vem do relatório de Bluetooth do próprio macOS
/// (system_profiler), consultado só no momento em que o fone conecta.
final class HeadphoneService {
    private let settings: AppSettings
    private let activities: ActivityManager
    private var current: AudioDeviceID = 0
    private var listening = false
    private var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                     mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    init(settings: AppSettings, activities: ActivityManager) {
        self.settings = settings
        self.activities = activities
    }

    func start() {
        current = Self.defaultOutput()
        guard !listening else { return }
        listening = true
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            self?.changed()
        }
    }

    private func changed() {
        let device = Self.defaultOutput()
        guard device != current else { return }
        current = device
        guard settings.headphoneAlerts, Self.isBluetooth(device), let name = Self.name(of: device) else { return }
        announce(name)
    }

    func announce(_ name: String) {
        DispatchQueue.global(qos: .utility).async {
            let battery = Self.battery(named: name)
            DispatchQueue.main.async {
                self.activities.post(TemporaryActivity(
                    symbol: Self.symbol(for: name), tint: .white,
                    title: name, subtitle: battery ?? "Conectado. O som sai por aqui.", duration: 5))
            }
        }
    }

    static func symbol(for name: String) -> String {
        let n = name.lowercased()
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("beats") { return "beats.headphones" }
        return "headphones"
    }

    private static func defaultOutput() -> AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    private static func isBluetooth(_ device: AudioDeviceID) -> Bool {
        var transport = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &transport) == noErr else { return false }
        return transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    private static func name(of device: AudioDeviceID) -> String? {
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &name) == noErr, let name else { return nil }
        return name.takeRetainedValue() as String
    }

    /// "E 80% · D 85% · Estojo 60%", ou nil quando o macOS não informa a bateria desse aparelho.
    static func battery(named name: String) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPBluetoothDataType", "-json"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard let json = try? JSONSerialization.jsonObject(with: data), let info = find(name, in: json) else { return nil }
        func level(_ key: String) -> String? { (info[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        var parts: [String] = []
        if let l = level("device_batteryLevelLeft") { parts.append("E \(l)") }
        if let r = level("device_batteryLevelRight") { parts.append("D \(r)") }
        if let c = level("device_batteryLevelCase") { parts.append("Estojo \(c)") }
        if parts.isEmpty, let m = level("device_batteryLevelMain") ?? level("device_batteryLevel") { parts.append("Bateria em \(m)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func find(_ name: String, in value: Any) -> [String: Any]? {
        if let dict = value as? [String: Any] {
            if let hit = dict[name] as? [String: Any] { return hit }
            for v in dict.values { if let hit = find(name, in: v) { return hit } }
        } else if let list = value as? [Any] {
            for v in list { if let hit = find(name, in: v) { return hit } }
        }
        return nil
    }
}
