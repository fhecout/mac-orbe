import AppKit
import AVFoundation
import EventKit

/// Permissões são pedidas só quando o usuário liga o recurso correspondente.
enum PermissionManager {
    enum Pane: String {
        case automation = "Privacy_Automation"
        case calendars = "Privacy_Calendars"
        case camera = "Privacy_Camera"
        case accessibility = "Privacy_Accessibility"
        case screen = "Privacy_ScreenCapture"
        case loginItems = "LoginItems"
    }

    static func openSettings(_ pane: Pane) {
        let urlString = pane == .loginItems
            ? "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
            : "x-apple.systempreferences:com.apple.preference.security?\(pane.rawValue)"
        if let url = URL(string: urlString) { NSWorkspace.shared.open(url) }
    }

    static var cameraStatus: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .video) }

    static func requestCamera(_ done: @escaping (Bool) -> Void) {
        switch cameraStatus {
        case .authorized: done(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in DispatchQueue.main.async { done(ok) } }
        default: done(false)
        }
    }

    static var calendarStatus: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .event) }

    static func describe(_ granted: Bool, undetermined: Bool) -> String {
        undetermined ? "Ainda não pedida" : (granted ? "Permitida" : "Negada")
    }
}
