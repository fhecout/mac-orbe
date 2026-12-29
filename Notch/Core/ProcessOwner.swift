import AppKit
import SwiftUI
import Darwin

/// Descobre a qual aplicativo um processo pertence, só pelo caminho do executável (libproc, API pública).
/// Os ajudantes do Chrome, por exemplo, ficam dentro do Chrome.app e contam como Chrome.
struct ProcessOwner: Hashable {
    enum Kind { case app, web, virtualMachine, system, tool }
    var id: String
    var name: String
    var kind: Kind
    /// Pasta do aplicativo, para o ícone.
    var path: String?

    static func == (a: ProcessOwner, b: ProcessOwner) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    static let system = ProcessOwner(id: "macos", name: "macOS", kind: .system)
    static let web = ProcessOwner(id: "webkit", name: "Safari e páginas da web", kind: .web,
                                  path: "/Applications/Safari.app")

    static let claudeCode = ProcessOwner(id: "claude-code", name: "Claude Code", kind: .tool, path: "/Applications/Claude.app")

    static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    static func name(of pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        return proc_name(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : "Processo \(pid)"
    }

    static func of(_ pid: pid_t) -> ProcessOwner {
        guard let path = path(of: pid) else { return system }
        return of(path: path, fallbackName: name(of: pid))
    }

    static func of(path: String, fallbackName: String) -> ProcessOwner {
        if path.contains("com.apple.Virtualization.VirtualMachine") {
            return ProcessOwner(id: "vm", name: "Máquina virtual", kind: .virtualMachine)
        }
        if path.contains("/WebKit.framework/") || path.contains("com.apple.WebKit.") { return web }
        if let end = path.range(of: ".app/") {
            // O primeiro ".app" do caminho é o aplicativo de fora; os ajudantes vêm dentro dele.
            let bundle = String(path[..<end.lowerBound]) + ".app"
            // Serviços internos do macOS que também são ".app" (Dock, Central de Controle) contam como sistema.
            // O Claude Code roda dentro de um "claude.app" próprio, sem ícone.
            if bundle.hasSuffix("/claude.app") { return claudeCode }
            if !bundle.hasPrefix("/System/") || bundle.hasPrefix("/System/Applications/") || bundle.hasPrefix("/System/Volumes/Preboot/Cryptexes/App/") {
                return ProcessOwner(id: bundle, name: appName(bundle), kind: .app, path: bundle)
            }
            return system
        }
        for prefix in ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"] where path.hasPrefix(prefix) { return system }
        if fallbackName == "claude" { return claudeCode }
        if fallbackName == "networkQuality" { return ProcessOwner(id: "networkQuality", name: "Teste de velocidade", kind: .tool, path: nil) }
        return ProcessOwner(id: "cmd:" + fallbackName, name: fallbackName, kind: .tool)
    }

    private static let lock = NSLock()
    private static var names: [String: String] = [:]
    private static var icons: [String: NSImage] = [:]

    private static func appName(_ bundle: String) -> String {
        lock.lock(); defer { lock.unlock() }
        if let hit = names[bundle] { return hit }
        var name = FileManager.default.displayName(atPath: bundle)
        if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        names[bundle] = name
        return name
    }

    /// Ícone do próprio macOS. Chamar na thread principal.
    var icon: NSImage? {
        guard let path else { return nil }
        if let hit = Self.icons[path] { return hit }
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: path)
        Self.icons[path] = image
        return image
    }

    private static var colors: [String: Color] = [:]

    /// Cor do aplicativo, tirada do ícone dele. Chamar na thread principal.
    var color: Color {
        switch kind {
        case .system: return Color(hex: 0x98989F)
        case .virtualMachine: return Color(hex: 0x40C8E0)
        case .web: return NotchColors.blue
        case .app, .tool: break
        }
        if let hit = Self.colors[id] { return hit }
        let color = icon.flatMap(Self.vivid) ?? Color(hex: 0xC7C7CC)
        Self.colors[id] = color
        return color
    }

    /// Média das partes mais coloridas do ícone, clareada para ler bem no fundo escuro.
    /// Um ícone preto e branco fica cinza claro.
    private static func vivid(_ image: NSImage) -> Color? {
        let n = 24
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
        NSGraphicsContext.restoreGraphicsState()
        // Junta por faixa de matiz e fica com a faixa mais forte: a média de um ícone de várias cores daria marrom.
        var bins = [(weight: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
        for x in 0..<n {
            for y in 0..<n {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), c.alphaComponent > 0.6 else { continue }
                let w = Double(c.saturationComponent * c.brightnessComponent)
                guard w > 0.25 else { continue }
                let i = min(11, Int(c.hueComponent * 12))
                bins[i].weight += w
                bins[i].r += Double(c.redComponent) * w
                bins[i].g += Double(c.greenComponent) * w
                bins[i].b += Double(c.blueComponent) * w
            }
        }
        guard let best = bins.max(by: { $0.weight < $1.weight }), best.weight > 12 else { return nil }
        let base = NSColor(deviceRed: best.r / best.weight, green: best.g / best.weight, blue: best.b / best.weight, alpha: 1)
        return Color(nsColor: NSColor(deviceHue: base.hueComponent, saturation: min(0.82, base.saturationComponent),
                                      brightness: max(0.88, base.brightnessComponent), alpha: 1))
    }

    var symbol: String {
        switch kind {
        case .app: return "app.fill"
        case .web: return "safari"
        case .virtualMachine: return "shippingbox.fill"
        case .system: return "apple.logo"
        case .tool: return "terminal.fill"
        }
    }
}
