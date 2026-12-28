import AppKit
import QuartzCore
import SwiftUI

/// Mira do print. É o cursor de verdade: quem desenha é o sistema, então ela nunca fica para trás do mouse.
enum CaptureCursor {
    static let cross: NSCursor = {
        let side: CGFloat = 33, mid = side / 2
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let path = NSBezierPath()
            for (dx, dy) in [(1.0, 0.0), (-1, 0), (0, 1), (0, -1)] {
                path.move(to: NSPoint(x: mid + dx * 5, y: mid + dy * 5))
                path.line(to: NSPoint(x: mid + dx * 14, y: mid + dy * 14))
            }
            path.lineCapStyle = .round
            NSColor.black.withAlphaComponent(0.55).setStroke(); path.lineWidth = 4; path.stroke()
            NSColor.white.setStroke(); path.lineWidth = 2; path.stroke()
            NSColor.black.withAlphaComponent(0.55).setFill(); NSBezierPath(ovalIn: NSRect(x: mid - 2.5, y: mid - 2.5, width: 5, height: 5)).fill()
            NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: mid - 1.5, y: mid - 1.5, width: 3, height: 3)).fill()
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: mid, y: mid))
    }()
}

/// Janela que cobre uma tela durante a seleção.
final class CaptureOverlay: NSPanel {
    let capture: CaptureView
    let target: NSScreen

    init(screen: NSScreen, windows: [CGRect], backstage: Bool) {
        target = screen
        capture = CaptureView(frame: NSRect(origin: .zero, size: screen.frame.size), windows: windows, scale: screen.backingScaleFactor)
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Nos testes, fica atrás do papel de parede.
        level = backstage ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1) : .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        animationBehavior = .none
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        // Dito assim, a janela recebe o clique mesmo onde ainda está transparente.
        ignoresMouseEvents = backstage
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        contentView = capture
        setFrame(screen.frame, display: true)
        makeFirstResponder(capture)
    }

    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Desenha a seleção. Tudo são retângulos simples movidos pela placa de vídeo, uma vez por quadro da tela,
/// sempre com a posição mais recente do mouse. Nada é redesenhado ponto a ponto.
final class CaptureView: NSView {
    var onPick: ((CGRect, CGImage) -> Void)?
    var onCancel: (() -> Void)?
    /// Posição do mouse dentro da janela, lida na hora de desenhar cada quadro.
    lazy var pointer: () -> CGPoint? = { [weak self] in self?.window.map { $0.convertPoint(fromScreen: NSEvent.mouseLocation) } }
    #if DEBUG
    var meter: [(at: CFTimeInterval, work: CFTimeInterval)]?
    #endif

    private let windows: [CGRect]
    private(set) var stillImage: CGImage?
    var hasStill: Bool { stillImage != nil }
    private var pending: CGRect?
    private var origin: CGPoint?
    private var dragging = false
    private var done = false
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0

    // Estado animado
    private var hole = CGRect.zero
    private var radius: CGFloat = 0
    private var light: CGFloat = 0
    private var shown: CGFloat = 0
    private var hintShown: CGFloat = 0

    private let still = CALayer()
    /// Uma borda gigante em volta do recorte: escurece tudo, menos o miolo.
    private let dim = CALayer()
    /// Cobre o miolo quando não há nada em destaque.
    private let veil = CALayer()
    private let outline = CALayer()
    private let badge = CATextLayer()
    private let badgeBack = CALayer()
    private let hint = CATextLayer()
    private let hintBack = CALayer()
    private let reach: CGFloat
    private var badgeText = ""
    private static let shade = NSColor.black.withAlphaComponent(0.48).cgColor
    private static let windowRadius: CGFloat = 12

    init(frame: NSRect, windows: [CGRect], scale: CGFloat) {
        self.windows = windows
        reach = hypot(frame.width, frame.height) + 60
        super.init(frame: frame)
        let root = CALayer()
        root.masksToBounds = true
        layer = root
        wantsLayer = true
        still.frame = bounds
        still.contentsGravity = .resize
        still.isOpaque = true
        dim.borderColor = Self.shade
        dim.borderWidth = reach
        veil.backgroundColor = Self.shade
        outline.borderColor = NSColor.white.cgColor
        outline.borderWidth = 2
        outline.shadowColor = NSColor.black.cgColor
        for (text, back, size) in [(badge, badgeBack, 12.0), (hint, hintBack, 13.0)] {
            back.backgroundColor = NSColor(white: 0.07, alpha: 0.94).cgColor
            back.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor
            back.borderWidth = 1
            text.font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
            text.fontSize = size
            text.foregroundColor = NSColor.white.cgColor
            text.alignmentMode = .center
            text.contentsScale = scale
            text.actions = ["contents": NSNull()]
            back.addSublayer(text)
        }
        badgeBack.cornerRadius = 12
        hintBack.cornerRadius = 18
        [still, dim, veil, outline, badgeBack, hintBack].forEach(root.addSublayer)
        let message = "Arraste a área   ·   Clique numa janela   ·   Espaço: tela inteira   ·   Esc: cancelar"
        hint.string = message
        let w = ceil((message as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)]).width) + 44
        hintBack.bounds = CGRect(x: 0, y: 0, width: w, height: 36)
        hint.frame = CGRect(x: 0, y: 1, width: w, height: 26)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .inVisibleRect], owner: self))
        setAccessibilityLabel("Selecionar área do print")
        draw()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: CaptureCursor.cross) }
    override func cursorUpdate(with event: NSEvent) { CaptureCursor.cross.set() }

    private var calm: Bool { MotionSettings.current.reduceMotion }

    // MARK: Ciclo

    func begin() {
        let l = displayLink(target: self, selector: #selector(tick(_:)))
        let top = Float(window?.screen?.maximumFramesPerSecond ?? 60)
        l.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, top), maximum: top, preferred: top)
        l.add(to: .main, forMode: .common)
        link = l
        last = CACurrentMediaTime()
    }

    private func stop() { link?.invalidate(); link = nil; done = true }

    func setStill(_ image: CGImage) {
        stillImage = image
        CATransaction.begin(); CATransaction.setDisableActions(true)
        still.contents = image
        CATransaction.commit()
        if let pending { self.pending = nil; onPick?(pending, image) }
    }

    private func choose(_ rect: CGRect) {
        // Soltou antes de a imagem ficar pronta: espera por ela.
        if let stillImage { onPick?(rect, stillImage) } else { pending = rect }
    }

    // MARK: Mouse e teclado

    override func mouseEntered(with event: NSEvent) { if NSApp.isActive { window?.makeKey() }; CaptureCursor.cross.set() }
    override func mouseMoved(with event: NSEvent) { CaptureCursor.cross.set() }

    override func mouseDown(with event: NSEvent) {
        guard !done, pending == nil else { return }
        origin = event.locationInWindow
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) { updateDrag(event.locationInWindow) }

    override func mouseUp(with event: NSEvent) {
        guard !done, origin != nil else { return }
        let p = event.locationInWindow
        updateDrag(p)
        origin = nil
        if dragging { if hole.width >= 1, hole.height >= 1 { choose(hole) } else { dragging = false } }
        else if let w = windowRect(at: p) { hole = w; choose(w) }
    }

    override func rightMouseDown(with event: NSEvent) { if !done { onCancel?() } }

    override func keyDown(with event: NSEvent) {
        guard !done else { return }
        switch event.keyCode {
        case 53: onCancel?()
        case 49, 36: hole = bounds; choose(bounds)
        default: break
        }
    }

    private func windowRect(at p: CGPoint) -> CGRect? { windows.first { $0.contains(p) }.map { $0.intersection(bounds) } }

    private func updateDrag(_ p: CGPoint) {
        guard let o = origin else { return }
        // Um tremor da mão no clique não vira uma área.
        if !dragging, hypot(p.x - o.x, p.y - o.y) < 4 { return }
        dragging = true
        hole = CGRect(x: min(o.x, p.x), y: min(o.y, p.y), width: abs(p.x - o.x), height: abs(p.y - o.y)).intersection(bounds)
        if hole.isNull { hole = CGRect(origin: o, size: .zero) }
        radius = 0
        light = 1
    }

    // MARK: Quadro a quadro

    @objc private func tick(_ l: CADisplayLink) {
        let now = CACurrentMediaTime(), dt = min(0.05, max(0.001, now - last))
        last = now
        func ease(_ v: CGFloat, _ to: CGFloat, _ speed: Double) -> CGFloat {
            let n = to + (v - to) * CGFloat(exp(-dt * (calm ? 200 : speed)))
            return abs(n - to) < 0.002 ? to : n
        }
        shown = ease(shown, 1, 24)
        hintShown = ease(hintShown, origin == nil && pending == nil ? 1 : 0, origin == nil ? 14 : 30)
        let p = pointer()
        if origin != nil, let p { updateDrag(p) }
        if origin == nil, pending == nil {
            if let p, bounds.contains(p), let w = windowRect(at: p) {
                if light < 0.02 {
                    // Primeiro destaque: nasce um pouco menor e cresce até a janela.
                    hole = w.insetBy(dx: w.width * 0.03, dy: w.height * 0.03); radius = Self.windowRadius
                }
                hole = CGRect(x: ease(hole.minX, w.minX, 20), y: ease(hole.minY, w.minY, 20), width: ease(hole.width, w.width, 20), height: ease(hole.height, w.height, 20))
                radius = ease(radius, Self.windowRadius, 20)
                light = ease(light, 1, 20)
            } else { light = ease(light, 0, 20) }
        }
        draw()
        #if DEBUG
        meter?.append((now, CACurrentMediaTime() - now))
        #endif
    }

    private func draw() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let r = min(radius, min(hole.width, hole.height) / 2)
        dim.frame = hole.insetBy(dx: -reach, dy: -reach)
        dim.cornerRadius = r > 0 ? reach + r : 0
        dim.opacity = Float(shown)
        veil.frame = hole
        veil.cornerRadius = r
        veil.opacity = Float((1 - light) * shown)
        outline.frame = hole.insetBy(dx: -2, dy: -2)
        outline.cornerRadius = r > 0 ? r + 2 : 0
        outline.opacity = Float(light * shown)

        hintBack.position = CGPoint(x: bounds.midX, y: bounds.height - 88 + (1 - hintShown) * 16)
        hintBack.opacity = Float(hintShown)

        let measuring = dragging && !hole.isEmpty
        badgeBack.isHidden = !measuring
        if measuring {
            let text = "\(Int(hole.width)) × \(Int(hole.height))"
            if text != badgeText { badgeText = text; badge.string = text }
            let w: CGFloat = 100, h: CGFloat = 24
            // Embaixo da seleção; sem espaço, vai para dentro dela.
            let y = hole.minY - h - 10 >= 0 ? hole.minY - h - 10 : hole.minY + 10
            badgeBack.frame = CGRect(x: min(max(6, hole.midX - w / 2), bounds.width - w - 6), y: y, width: w, height: h)
            badge.frame = CGRect(x: 0, y: -1, width: w, height: 20)
        }
        CATransaction.commit()
    }

    // MARK: Saída

    private func fade(_ layer: CALayer, _ duration: Double) {
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = layer.opacity; a.toValue = 0; a.duration = duration
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.opacity = 0
        layer.add(a, forKey: "saida")
    }

    func fadeOut(_ completion: @escaping () -> Void) {
        stop()
        window?.ignoresMouseEvents = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock(completion)
        [still, dim, veil, outline, badgeBack, hintBack].forEach { fade($0, 0.14) }
        CATransaction.commit()
    }

    /// O recorte se solta da tela, encolhe e voa até o notch, enquanto o resto clareia.
    func fly(_ rect: CGRect, _ image: CGImage, arrived: @escaping () -> Void, completion: @escaping () -> Void) {
        guard !calm else { fadeOut { arrived(); completion() }; return }
        stop()
        window?.ignoresMouseEvents = true
        let time = 0.46
        let height: CGFloat = 40, width = min(90, max(24, rect.width / max(1, rect.height) * height))
        let end = CGPoint(x: bounds.midX, y: bounds.height - 26)

        let shot = CALayer()
        shot.contents = image
        shot.contentsGravity = .resizeAspectFill
        shot.masksToBounds = true
        shot.frame = rect
        shot.borderColor = NSColor.white.withAlphaComponent(0.9).cgColor
        shot.borderWidth = 2
        let flash = CALayer()
        flash.frame = rect
        flash.backgroundColor = NSColor.white.cgColor
        flash.opacity = 0

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock(completion)
        layer?.addSublayer(shot)
        layer?.addSublayer(flash)
        [still, dim, veil, outline, badgeBack, hintBack].forEach { fade($0, 0.2) }

        let blink = CABasicAnimation(keyPath: "opacity")
        blink.fromValue = 0.55; blink.toValue = 0; blink.duration = 0.18
        flash.add(blink, forKey: "clarao")

        func move(_ key: String, _ from: Any, _ to: Any, _ curve: CAMediaTimingFunction) -> CABasicAnimation {
            let a = CABasicAnimation(keyPath: key)
            a.fromValue = from; a.toValue = to; a.duration = time; a.timingFunction = curve
            return a
        }
        // Curvas diferentes na horizontal e na vertical: o caminho sai em arco, não em linha reta.
        let start = CGPoint(x: rect.midX, y: rect.midY)
        let vanish = CABasicAnimation(keyPath: "opacity")
        vanish.fromValue = 1; vanish.toValue = 0; vanish.beginTime = time - 0.1; vanish.duration = 0.1; vanish.fillMode = .backwards
        let group = CAAnimationGroup()
        group.animations = [
            move("position.x", start.x, end.x, CAMediaTimingFunction(controlPoints: 0.3, 0, 0.2, 1)),
            move("position.y", start.y, end.y, CAMediaTimingFunction(controlPoints: 0.6, 0, 0.35, 1)),
            move("bounds.size", rect.size, CGSize(width: width, height: height), CAMediaTimingFunction(controlPoints: 0.3, 0, 0.15, 1)),
            move("cornerRadius", 0, 10, CAMediaTimingFunction(name: .easeOut)), vanish]
        group.duration = time
        shot.position = end
        shot.bounds.size = CGSize(width: width, height: height)
        shot.cornerRadius = 10
        shot.opacity = 0
        shot.add(group, forKey: "voo")
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + time - 0.12, execute: arrived)
    }
}
