import AppKit

/// Ponto de entrada. O aplicativo é AppKit puro com views em SwiftUI,
/// para ter controle total sobre a janela do notch.
@main
enum NotchApp {
    static func main() {
        // The same executable, started by PluginProcess, runs one plugin in isolation instead of the app.
        if CommandLine.arguments.dropFirst().first == PluginHost.argument { PluginHost.run() }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
