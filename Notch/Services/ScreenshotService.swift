import AppKit
import CoreGraphics
import ScreenCaptureKit
import SwiftUI

/// Print rápido: o atalho congela e escurece as telas, a pessoa arrasta a área e a imagem vai para a área de transferência.
/// A tela só é lida no instante em que o atalho é usado. Nada é gravado em disco sem a pessoa pedir.
final class ScreenshotService {
    private let activities: ActivityManager
    private var overlays: [CaptureOverlay] = []
    /// Janela em que a miniatura ainda está voando até o notch.
    private var leaving: CaptureOverlay?
    /// Programa que estava na frente, para devolver o foco no fim.
    private var previousApp: NSRunningApplication?
    /// Avisa o notch para não reagir ao cursor enquanto a seleção está na tela.
    var onActiveChange: ((Bool) -> Void)?
    /// Trocada nos testes, para não mexer no que a pessoa copiou.
    var pasteboard = NSPasteboard.general

    init(activities: ActivityManager) { self.activities = activities }

    var isActive: Bool { !overlays.isEmpty }

    static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    func start() {
        // Apertar o atalho de novo cancela.
        if isActive { cancel(); return }
        guard Self.allowed else { askPermission(); return }
        leaving?.orderOut(nil); leaving = nil
        let windows = Self.visibleWindows()
        // As telas escurecem na hora; a imagem congelada entra por baixo assim que fica pronta.
        present(NSScreen.screens, windows: windows)
        let mine = overlays
        Task { @MainActor in
            let shots = await Self.freeze(excluding: Set(mine.map { CGWindowID($0.windowNumber) }))
            guard self.overlays.first === mine.first, self.isActive else { return }
            guard !shots.isEmpty else { self.cancel(); self.askPermission(); return }
            for shot in shots { mine.first { $0.target == shot.screen }?.capture.setStill(shot.image) }
            self.takeFocus()
        }
    }

    private func askPermission() {
        // Na primeira vez o próprio macOS pergunta; depois disso, só pelos Ajustes.
        CGRequestScreenCaptureAccess()
        activities.post(TemporaryActivity(
            symbol: "camera.viewfinder", tint: NotchColors.orange,
            title: "Falta permitir o print",
            subtitle: "Ligue o Mac Orbe em Gravação de Tela",
            actionTitle: "Ajustes", action: { PermissionManager.openSettings(.screen) }, duration: 8))
    }

    // MARK: - Captura

    struct Shot { let screen: NSScreen; let image: CGImage }

    @MainActor static func freeze(excluding ids: Set<CGWindowID> = []) async -> [Shot] {
        var content: SCShareableContent?
        // A própria camada escura não pode sair na foto: espera o sistema listar as janelas dela.
        for _ in 0..<6 {
            content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let listed = content?.windows.map(\.windowID) else { return [] }
            if ids.isSubset(of: Set(listed)) { break }
            try? await Task.sleep(for: .milliseconds(12))
        }
        guard let content else { return [] }
        let mine = content.windows.filter { ids.contains($0.windowID) }
        guard mine.count == ids.count else { return [] }
        // Todas as telas ao mesmo tempo, para três monitores não demorarem três vezes mais.
        return await withTaskGroup(of: Shot?.self) { group in
            for screen in NSScreen.screens {
                guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                      let display = content.displays.first(where: { $0.displayID == id }) else { continue }
                let config = SCStreamConfiguration()
                config.width = Int(screen.frame.width * screen.backingScaleFactor)
                config.height = Int(screen.frame.height * screen.backingScaleFactor)
                config.showsCursor = false
                config.captureResolution = .best
                config.colorSpaceName = CGColorSpace.sRGB
                let filter = SCContentFilter(display: display, excludingWindows: mine)
                group.addTask {
                    (try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)).map { Shot(screen: screen, image: $0) }
                }
            }
            var shots: [Shot] = []
            for await shot in group { if let shot { shots.append(shot) } }
            return shots
        }
    }

    /// Janelas comuns, da frente para trás, nas coordenadas do AppKit. Só a posição é lida, nunca o título.
    private static func visibleWindows() -> [CGRect] {
        guard let primary = NSScreen.screens.first,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0, (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: dict), r.width >= 60, r.height >= 40 else { return nil }
            return CGRect(x: r.minX, y: primary.frame.maxY - r.maxY, width: r.width, height: r.height)
        }
    }

    // MARK: - Seleção

    private func present(_ screens: [NSScreen], windows: [CGRect], backstage: Bool = false) {
        onActiveChange?(true)
        previousApp = NSWorkspace.shared.frontmostApplication
        overlays = screens.map { screen in
            let origin = screen.frame.origin
            let overlay = CaptureOverlay(screen: screen, windows: windows.map { $0.offsetBy(dx: -origin.x, dy: -origin.y) }, backstage: backstage)
            overlay.capture.onPick = { [weak self, weak overlay] rect, image in if let overlay { self?.pick(rect, image, on: overlay) } }
            overlay.capture.onCancel = { [weak self] in self?.cancel() }
            overlay.orderFrontRegardless()
            overlay.capture.begin()
            return overlay
        }
    }

    /// Com o foco, Esc e Espaço funcionam e o cursor vira a mira. O programa de antes recebe o foco de volta no fim.
    private func takeFocus() {
        let mouse = NSEvent.mouseLocation
        guard let front = overlays.first(where: { $0.frame.contains(mouse) }) ?? overlays.first else { return }
        // Com as Configurações abertas em outra Mesa, ativar o app levaria a pessoa para lá: nesse caso, só o teclado muda.
        let elsewhere = NSApp.windows.contains { $0.isVisible && $0.level == .normal && !$0.isOnActiveSpace }
        if !elsewhere { NSApp.activate(ignoringOtherApps: true) }
        front.makeKeyAndOrderFront(nil)
        front.makeFirstResponder(front.capture)
        CaptureCursor.cross.set()
    }

    private func release() {
        overlays = []
        NSCursor.arrow.set()
        if let app = previousApp, app != .current, NSApp.isActive {
            NSApp.yieldActivation(to: app)
            app.activate()
        }
        previousApp = nil
        onActiveChange?(false)
    }

    private func cancel() {
        let closing = overlays
        closing.forEach { o in o.capture.fadeOut { o.orderOut(nil) } }
        release()
    }

    private func pick(_ rect: CGRect, _ image: CGImage, on overlay: CaptureOverlay) {
        guard isActive else { return }
        let size = overlay.target.frame.size, board = pasteboard
        let crop = Self.crop(image, to: rect, in: size)
        overlays.filter { $0 !== overlay }.forEach { o in o.capture.fadeOut { o.orderOut(nil) } }
        leaving = overlay
        release()
        guard let crop else { overlay.orderOut(nil); return }
        // A imagem é copiada na hora; a animação corre em paralelo.
        let copied = DispatchGroup()
        var png: Data?
        copied.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let rep = NSBitmapImageRep(cgImage: crop)
            // Tamanho em pontos: assim a imagem colada sai do tamanho que estava na tela, sem perder a resolução.
            rep.size = NSSize(width: rect.width, height: rect.height)
            let data = rep.representation(using: .png, properties: [:]), tiff = rep.tiffRepresentation
            DispatchQueue.main.async {
                png = data
                if let data {
                    let item = NSPasteboardItem()
                    item.setData(data, forType: .png)
                    if let tiff { item.setData(tiff, forType: .tiff) }
                    board.clearContents()
                    board.writeObjects([item])
                }
                copied.leave()
            }
        }
        copied.enter()
        overlay.capture.fly(rect, crop, arrived: { copied.leave() }) { [weak self] in
            overlay.orderOut(nil)
            if self?.leaving === overlay { self?.leaving = nil }
        }
        copied.notify(queue: .main) { [weak self] in
            guard let png else { NSSound.beep(); return }
            self?.announce(crop, png, NSSize(width: rect.width, height: rect.height))
        }
    }

    private func announce(_ crop: CGImage, _ png: Data, _ size: NSSize) {
        SoundService.play(.done)
        let thumb = NSImage(cgImage: crop, size: size)
        activities.post(TemporaryActivity(
            symbol: "camera.viewfinder", tint: NotchColors.green,
            title: "Print copiado",
            subtitle: "\(crop.width) × \(crop.height) · cole com ⌘V",
            actionTitle: "Salvar", action: { Self.save(png) }, duration: 4,
            art: AnyView(Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill)
                .frame(width: 34, height: 34).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)))))
    }

    /// `rect` em pontos, com a origem embaixo; a imagem tem a origem em cima.
    static func crop(_ image: CGImage, to rect: CGRect, in size: CGSize) -> CGImage? {
        let sx = CGFloat(image.width) / size.width, sy = CGFloat(image.height) / size.height
        let px = CGRect(x: rect.minX * sx, y: (size.height - rect.maxY) * sy, width: rect.width * sx, height: rect.height * sy).integral
        return image.cropping(to: px)
    }

    /// Só quando a pessoa clica em Salvar: vai para a pasta Imagens e aparece no Finder.
    private static func save(_ png: Data) {
        guard let folder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first else { return }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd 'às' HH.mm.ss"
        let url = folder.appendingPathComponent("Print \(f.string(from: Date())).png")
        guard (try? png.write(to: url, options: .withoutOverwriting)) != nil else { NSSound.beep(); return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    #if DEBUG
    private static func sample(_ w: Int, _ h: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.45, blue: 0.9, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 400, y: 400, width: 600, height: 400))
        ctx.setFillColor(CGColor(red: 1, green: 0.8, blue: 0.2, alpha: 1)); ctx.fill(CGRect(x: 1400, y: 700, width: 1200, height: 800))
        return ctx.makeImage()!
    }

    /// Seleção de teste atrás do papel de parede, com uma imagem gerada e uma área de transferência separada.
    /// Devolve o número da janela, para fotografar só ela.
    func stage() -> String {
        guard let screen = NSScreen.main, !isActive else { return "ocupado" }
        pasteboard = NSPasteboard(name: NSPasteboard.Name("macorbe.teste")); pasteboard.clearContents()
        let o = screen.frame.origin
        present([screen], windows: [CGRect(x: o.x + 200, y: o.y + 200, width: 300, height: 200), CGRect(x: o.x + 700, y: o.y + 350, width: 600, height: 400)], backstage: true)
        overlays.first?.capture.pointer = { CGPoint(x: 1, y: 1) }
        overlays.first?.capture.setStill(Self.sample(Int(screen.frame.width * 2), Int(screen.frame.height * 2)))
        return "\(overlays.first?.windowNumber ?? 0)"
    }

    /// Gestos no palco: mover=x,y | apertar=x,y | arrastar=x,y | soltar=x,y | tecla=49 | medir | ler | fim
    func act(_ gesture: String) -> String {
        let parts = gesture.split(separator: ":").map(String.init), n = parts.dropFirst().compactMap { Double($0) }
        if parts.first == "ler" {
            guard let d = pasteboard.data(forType: .png), let rep = NSBitmapImageRep(data: d) else { return "nada copiado, aberta=\(isActive)" }
            let c = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)
            return "copiado \(rep.pixelsWide)x\(rep.pixelsHigh) px, \(Int(rep.size.width))x\(Int(rep.size.height)) pt, aberta=\(isActive), centro r=\(c?.redComponent ?? -1) b=\(c?.blueComponent ?? -1)"
        }
        if parts.first == "fim" { cancel(); pasteboard = .general; return "ok" }
        guard let o = overlays.first else { return "sem janela" }
        let p = n.count == 2 ? CGPoint(x: n[0], y: n[1]) : .zero
        func mouse(_ t: NSEvent.EventType) {
            o.capture.pointer = { p }
            if let e = NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: o.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { o.sendEvent(e) }
        }
        switch parts.first {
        case "mover": o.capture.pointer = { p }
        case "apertar": mouse(.leftMouseDown)
        case "arrastar": mouse(.leftMouseDragged)
        case "soltar": mouse(.leftMouseUp)
        case "tecla":
            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: o.windowNumber, context: nil,
                                        characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: UInt16(n.first ?? 49)) { o.capture.keyDown(with: e) }
        case "girar": let t0 = CACurrentMediaTime()
            o.capture.pointer = { let t = CACurrentMediaTime() - t0; return CGPoint(x: 850 + cos(t * 9) * 600, y: 550 + sin(t * 11) * 400) }
            o.capture.meter = []
        case "medir": let m = o.capture.meter ?? []; o.capture.meter = nil
            guard m.count > 2 else { return "sem quadros" }
            let gaps = zip(m.dropFirst(), m).map { ($0.at - $1.at) * 1000 }.sorted(), work = m.map { $0.work * 1000 }.sorted()
            return String(format: "quadros=%d intervalo mediano=%.1f p99=%.1f max=%.1f ms | trabalho mediano=%.2f max=%.2f ms", m.count, gaps[gaps.count / 2], gaps[gaps.count * 99 / 100], gaps.last!, work[work.count / 2], work.last!)
        default: return "gesto desconhecido"
        }
        return "ok"
    }

    /// Captura real, devolvendo só tamanho, tempo e brilho médio (para saber se a camada escura saiu na foto).
    @MainActor func measure() async -> String {
        func light(_ i: CGImage) -> Int {
            var px = [UInt8](repeating: 0, count: 4)
            let c = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            c?.interpolationQuality = .medium; c?.draw(i, in: CGRect(x: 0, y: 0, width: 1, height: 1)); return Int(px[0]) + Int(px[1]) + Int(px[2])
        }
        let before = await Self.freeze()
        let t = Date(); start()
        while isActive, overlays.first?.capture.hasStill != true, Date().timeIntervalSince(t) < 2 { try? await Task.sleep(for: .milliseconds(4)) }
        let ms = Int(Date().timeIntervalSince(t) * 1000), during = overlays.compactMap { $0.capture.stillImage }
        try? await Task.sleep(for: .milliseconds(350))
        let state = "ativo=\(NSApp.isActive) teclado=\(overlays.first?.isKeyWindow ?? false) cursorMira=\(NSCursor.currentSystem?.image.size == CaptureCursor.cross.image.size)"
        cancel()
        return "telas=\(during.count) congelou em \(ms) ms, brilho antes=\(before.map { light($0.image) }) durante=\(during.map(light)) \(state)"
    }
    #endif
}
