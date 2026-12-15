import Cocoa

enum PetVisualState: String {
    case idle, thinking, working, planning, swarm, searching, approval, happy, error, sleeping
}

final class PetCanvasView: NSView {
    var onClick: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?
    var onFilesDropped: (([String]) -> Void)?
    var onStateAutoReset: ((String) -> Void)?

    private(set) var visualState: PetVisualState = .idle
    private(set) var skin: String = "antigravity"
    private(set) var petSize: CGFloat = 196
    var isDragOver = false { didSet { needsDisplay = true } }
    var isMiniMode = false { didSet { needsDisplay = true } }

    private var eyeDx: CGFloat = 0
    private var eyeDy: CGFloat = 0
    private var isBlinking = false
    private var pokeTime: CFTimeInterval = 0
    private var lastClickTime: CFTimeInterval = 0
    private var pendingClickWork: DispatchWorkItem?

    private var animTimer: Timer?
    private var blinkTimer: Timer?
    private var sleepTimer: Timer?
    private var resetTimer: Timer?

    private var phase: CGFloat = 0
    private var orbitAngle: CGFloat = 0
    private var lastTick: CFTimeInterval = CACurrentMediaTime()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        registerForDraggedTypes([.fileURL])
        startTimers()
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        animTimer?.invalidate()
        blinkTimer?.invalidate()
        sleepTimer?.invalidate()
        resetTimer?.invalidate()
    }

    override var isFlipped: Bool { true }

    private func startTimers() {
        animTimer?.invalidate()
        animTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 24.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        blinkTimer?.invalidate()
        blinkTimer = Timer.scheduledTimer(withTimeInterval: 2.6, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if (self.visualState == .idle || self.visualState == .thinking) && Double.random(in: 0...1) < 0.45 {
                self.isBlinking = true
                self.needsDisplay = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
                    self?.isBlinking = false
                    self?.needsDisplay = true
                }
            }
        }
        resetSleepTimer()
    }

    func setPetSize(_ size: CGFloat) {
        petSize = size
        needsDisplay = true
    }

    func setSkin(_ newSkin: String) {
        let valid = ["antigravity", "claude", "chatgpt"].contains(newSkin) ? newSkin : "antigravity"
        if skin != valid {
            skin = valid
            needsDisplay = true
        }
    }

    func setState(_ rawState: String, durationMs: Double? = nil) {
        let st = PetVisualState(rawValue: rawState) ?? .idle
        visualState = st
        resetTimer?.invalidate()
        if st == .happy {
            let sec = (durationMs ?? 7200) / 1000.0
            resetTimer = Timer.scheduledTimer(withTimeInterval: sec, repeats: false) { [weak self] _ in
                self?.visualState = .idle
                self?.onStateAutoReset?("idle")
                self?.needsDisplay = true
            }
        } else if st == .error {
            resetTimer = Timer.scheduledTimer(withTimeInterval: 4.8, repeats: false) { [weak self] _ in
                self?.visualState = .idle
                self?.onStateAutoReset?("idle")
                self?.needsDisplay = true
            }
        }
        resetSleepTimer()
        needsDisplay = true
    }

    func lookAt(dx: CGFloat, dy: CGFloat) {
        guard visualState != .sleeping else { return }
        let clampedX = max(-1, min(1, dx))
        let clampedY = max(-1, min(1, dy))
        if abs(clampedX - eyeDx) > 0.015 || abs(clampedY - eyeDy) > 0.015 {
            eyeDx = clampedX
            eyeDy = clampedY
            needsDisplay = true
        }
    }

    private func resetSleepTimer() {
        sleepTimer?.invalidate()
        guard visualState == .idle else { return }
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 95.0, repeats: false) { [weak self] _ in
            guard let self = self, self.visualState == .idle else { return }
            self.visualState = .sleeping
            self.onStateAutoReset?("sleeping")
            self.needsDisplay = true
        }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(0.08, CGFloat(now - lastTick))
        lastTick = now

        if visualState == .sleeping {
            phase += dt * 1.4
            if Int(phase * 10) % 2 == 0 { needsDisplay = true }
            return
        }

        let orbitSpeed: CGFloat
        switch visualState {
        case .thinking, .planning: orbitSpeed = 3.0
        case .working, .swarm: orbitSpeed = 4.6
        case .searching: orbitSpeed = 3.8
        case .happy: orbitSpeed = 4.0
        default: orbitSpeed = 1.45
        }
        phase += dt * 2.4
        orbitAngle = (orbitAngle + dt * orbitSpeed).truncatingRemainder(dividingBy: .pi * 2)
        needsDisplay = true
    }

    // MARK: - Mouse & Drag-and-Drop

    func isPointInPet(_ pointInWindow: NSPoint) -> Bool {
        let local = convert(pointInWindow, from: nil)
        let petRect = currentPetRect()
        return petRect.insetBy(dx: -12, dy: -12).contains(local)
    }

    private func currentPetRect() -> NSRect {
        let sz = min(petSize, bounds.width, bounds.height)
        return NSRect(x: (bounds.width - sz) / 2, y: bounds.height - sz, width: sz, height: sz)
    }

    override func mouseUp(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard currentPetRect().insetBy(dx: -8, dy: -8).contains(local) else {
            super.mouseUp(with: event)
            return
        }
        if visualState == .sleeping {
            setState("idle")
            onStateAutoReset?("idle")
        }
        let now = CACurrentMediaTime()
        if now - lastClickTime < 0.25 {
            pendingClickWork?.cancel()
            pendingClickWork = nil
            lastClickTime = 0
            pokeTime = now
            needsDisplay = true
            return
        }
        lastClickTime = now
        let work = DispatchWorkItem { [weak self] in
            self?.onClick?()
        }
        pendingClickWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.21, execute: work)
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        isDragOver = true
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDragOver = false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDragOver = false
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else { return false }
        onFilesDropped?(urls.map { $0.path })
        return true
    }

    // MARK: - CoreGraphics Drawing (200x200 virtual coordinate space)

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)

        let rect = currentPetRect()
        let scale = rect.width / 200.0
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.minY)
        ctx.scaleBy(x: scale, y: scale)

        // Subtle drag-over ring
        if isDragOver {
            ctx.saveGState()
            ctx.setStrokeColor(NSColor(calibratedRed: 0.35, green: 0.72, blue: 1.0, alpha: 0.85).cgColor)
            ctx.setLineWidth(3.0)
            ctx.setLineDash(phase: 0, lengths: [6, 5])
            ctx.strokeEllipse(in: CGRect(x: 20, y: 20, width: 160, height: 160))
            ctx.restoreGState()
        }

        // Compute float/bounce transform
        var dy: CGFloat = sin(phase) * 4.5
        var rot: CGFloat = 0
        var scaleX: CGFloat = 1
        var scaleY: CGFloat = 1
        switch visualState {
        case .happy:
            dy = -abs(sin(phase * 2.2)) * 12
        case .error:
            dy = 0
            rot = sin(phase * 6) * 0.08
        case .sleeping:
            dy = sin(phase * 0.7) * 2.0 + 4.0
        case .thinking:
            dy = sin(phase * 1.8) * 3.5
            rot = sin(phase * 1.4) * 0.04
        default:
            break
        }

        // Poke boing
        let pokeElapsed = CACurrentMediaTime() - pokeTime
        if pokeElapsed < 0.45 {
            let p = CGFloat(pokeElapsed / 0.45)
            let boing = sin(p * .pi * 3) * (1 - p) * 0.14
            scaleX = 1 + boing
            scaleY = 1 - boing
        }

        // Ground shadow
        drawGroundShadow(ctx)

        // Apply mascot transform
        ctx.saveGState()
        ctx.translateBy(x: 100, y: 112 + dy)
        ctx.rotate(by: rot)
        ctx.scaleBy(x: scaleX, y: scaleY)
        ctx.translateBy(x: -100, y: -112)

        // 1) Back half of orbital ring + behind particles
        drawOrbitHalf(ctx, front: false)
        drawOrbitParticles(ctx, front: false)

        // Mini ambient stars
        drawAmbientStars(ctx)

        // Celebration confetti burst
        if visualState == .happy {
            drawConfetti(ctx)
        }

        // 2) Body shell (skin-specific)
        drawBodyShell(ctx)

        // Visor + Eyes + Work Bars
        drawVisorAndEyes(ctx)

        // Crown / Error Triangle / Approval Shield
        if visualState == .error {
            drawErrorTriangle(ctx)
        } else if visualState == .approval {
            drawApprovalShield(ctx)
        } else {
            drawCrown(ctx)
        }

        // 3) Front half of orbital ring + front particles
        drawOrbitHalf(ctx, front: true)
        drawOrbitParticles(ctx, front: true)

        // 4) State-specific props
        switch visualState {
        case .thinking: drawThinkingHammer(ctx)
        case .planning: drawPlanningBlueprint(ctx)
        case .swarm: drawSwarmSubagents(ctx)
        case .searching: drawSearchGlobeAndLoupe(ctx)
        case .sleeping: drawSleepingZzz(ctx)
        default: break
        }

        ctx.restoreGState()
        ctx.restoreGState()
    }

    // MARK: - Palette Helpers

    private func palette() -> (bodyTop: NSColor, bodyMid: NSColor, bodyBot: NSColor, rim: NSColor, visor: NSColor, visorStroke: NSColor, eyeCore: NSColor, eyeEdge: NSColor, orbit: NSColor, p1: NSColor, p2: NSColor, shadow: NSColor, paw: NSColor) {
        switch skin {
        case "claude":
            return (
                NSColor(hex: 0xF29B76), NSColor(hex: 0xD97757), NSColor(hex: 0x9E4229),
                NSColor(hex: 0xFFF7ED, alpha: 0.72),
                NSColor(hex: 0x1E1310), NSColor(hex: 0xFBBF92, alpha: 0.42),
                NSColor(hex: 0xFFFBEB), NSColor(hex: 0xF59E0B),
                NSColor(hex: 0xF59E6C), NSColor(hex: 0xFDE68A), NSColor(hex: 0xFDBA74),
                NSColor(hex: 0xD97757), NSColor(hex: 0xE5835B)
            )
        case "chatgpt":
            return (
                NSColor(hex: 0x34D399), NSColor(hex: 0x10A37F), NSColor(hex: 0x065F46),
                NSColor(hex: 0xECFDF5, alpha: 0.72),
                NSColor(hex: 0x061A14), NSColor(hex: 0x6EE7B7, alpha: 0.42),
                NSColor(hex: 0xECFDF5), NSColor(hex: 0x10B981),
                NSColor(hex: 0x34D399), NSColor(hex: 0xA7F3D0), NSColor(hex: 0x6EE7B7),
                NSColor(hex: 0x10A37F), NSColor(hex: 0x19C37D)
            )
        default: // antigravity
            return (
                NSColor(hex: 0x4285F4), NSColor(hex: 0x5E72FF), NSColor(hex: 0x22D3EE),
                NSColor(hex: 0xFFFFFF, alpha: 0.65),
                NSColor(hex: 0x0B1224), NSColor(hex: 0x93C5FD, alpha: 0.38),
                NSColor(hex: 0xFFFFFF), NSColor(hex: 0x38BDF8),
                NSColor(hex: 0x60A5FA), NSColor(hex: 0xE0F2FE), NSColor(hex: 0xDDD6FE),
                NSColor(hex: 0x3B82F6), NSColor(hex: 0x60A5FA)
            )
        }
    }

    private func drawGroundShadow(_ ctx: CGContext) {
        let pal = palette()
        let space = CGColorSpaceCreateDeviceRGB()
        let colors = [pal.shadow.withAlphaComponent(0.45).cgColor, pal.shadow.withAlphaComponent(0.0).cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
            ctx.saveGState()
            ctx.translateBy(x: 100, y: 176)
            ctx.scaleBy(x: 1.0, y: 0.22)
            ctx.drawRadialGradient(grad, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 46, options: [])
            ctx.restoreGState()
        }
    }

    private func drawOrbitHalf(_ ctx: CGContext, front: Bool) {
        let pal = palette()
        ctx.saveGState()
        ctx.setStrokeColor(pal.orbit.withAlphaComponent(visualState == .sleeping ? 0.22 : (front ? 0.72 : 0.36)).cgColor)
        ctx.setLineWidth(3.0)
        ctx.setLineCap(.round)
        let path = CGMutablePath()
        let steps = 36
        let startA: CGFloat = front ? 0 : .pi
        let endA: CGFloat = front ? .pi : .pi * 2
        for i in 0...steps {
            let a = startA + (endA - startA) * CGFloat(i) / CGFloat(steps)
            let pt = CGPoint(x: 100 + 74 * cos(a), y: 112 + 24 * sin(a))
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawOrbitParticles(_ ctx: CGContext, front: Bool) {
        let pal = palette()
        let particles: [(CGFloat, CGFloat, NSColor)] = [
            (orbitAngle, 4.5, pal.p1),
            (orbitAngle + .pi, 3.3, pal.p2)
        ]
        for (a, baseR, col) in particles {
            let depth = sin(a)
            if (front && depth < 0) || (!front && depth >= 0) { continue }
            let cx = 100 + 74 * cos(a)
            let cy = 112 + 24 * sin(a)
            let r = baseR * (0.76 + 0.28 * ((depth + 1) / 2))
            let alpha: CGFloat = visualState == .sleeping ? 0.35 : (front ? 0.98 : (0.5 + 0.35 * (depth + 1)))
            ctx.setFillColor(col.withAlphaComponent(alpha).cgColor)
            ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        }
    }

    private func drawAmbientStars(_ ctx: CGContext) {
        let pal = palette()
        let pulse1 = 0.55 + 0.45 * sin(phase * 1.1)
        let pulse2 = 0.55 + 0.45 * cos(phase * 1.3)
        draw4PointStar(ctx, center: CGPoint(x: 46, y: 56), radius: 7.5 * (0.85 + 0.15 * pulse1), color: pal.orbit.withAlphaComponent(pulse1))
        draw4PointStar(ctx, center: CGPoint(x: 154, y: 53), radius: 5.5 * (0.85 + 0.15 * pulse2), color: pal.p1.withAlphaComponent(pulse2))
    }

    private func draw4PointStar(_ ctx: CGContext, center: CGPoint, radius: CGFloat, color: NSColor) {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: center.x, y: center.y - radius))
        p.addQuadCurve(to: CGPoint(x: center.x + radius, y: center.y), control: center)
        p.addQuadCurve(to: CGPoint(x: center.x, y: center.y + radius), control: center)
        p.addQuadCurve(to: CGPoint(x: center.x - radius, y: center.y), control: center)
        p.addQuadCurve(to: CGPoint(x: center.x, y: center.y - radius), control: center)
        p.closeSubpath()
        ctx.setFillColor(color.cgColor)
        ctx.addPath(p)
        ctx.fillPath()
    }

    private func fillLinearGradient(_ ctx: CGContext, path: CGPath, colors: [NSColor], start: CGPoint, end: CGPoint) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let space = CGColorSpaceCreateDeviceRGB()
        let cgColors = colors.map { $0.cgColor } as CFArray
        if let grad = CGGradient(colorsSpace: space, colors: cgColors, locations: nil) {
            ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        ctx.restoreGState()
    }

    private func drawBodyShell(_ ctx: CGContext) {
        let pal = palette()
        if skin == "claude" {
            // 4 stubby Clauddy legs
            let legColors = [NSColor(hex: 0xC86344), NSColor(hex: 0x8F3A22)]
            for (lx, ly, lh) in [(64, 136, 19), (83, 137, 18), (106, 137, 18), (125, 136, 19)] as [(CGFloat, CGFloat, CGFloat)] {
                let lp = CGPath(roundedRect: CGRect(x: lx, y: ly, width: 11, height: lh), cornerWidth: 5.2, cornerHeight: 5.2, transform: nil)
                fillLinearGradient(ctx, path: lp, colors: legColors, start: CGPoint(x: lx, y: ly), end: CGPoint(x: lx, y: ly + lh))
                ctx.setStrokeColor(pal.rim.withAlphaComponent(0.45).cgColor)
                ctx.setLineWidth(1.3)
                ctx.addPath(lp)
                ctx.strokePath()
            }
            // Cute side nubs
            for nx in [42.0, 142.0] as [CGFloat] {
                let np = CGPath(roundedRect: CGRect(x: nx, y: 96, width: 16, height: 24), cornerWidth: 7.5, cornerHeight: 7.5, transform: nil)
                fillLinearGradient(ctx, path: np, colors: [pal.bodyTop, pal.bodyMid, pal.bodyBot], start: CGPoint(x: nx, y: 96), end: CGPoint(x: nx + 16, y: 120))
                ctx.setStrokeColor(pal.rim.withAlphaComponent(0.55).cgColor)
                ctx.setLineWidth(1.6)
                ctx.addPath(np)
                ctx.strokePath()
            }
            // Boxy rounded Clauddy body
            let bp = CGPath(roundedRect: CGRect(x: 52, y: 70, width: 96, height: 74), cornerWidth: 20, cornerHeight: 20, transform: nil)
            fillLinearGradient(ctx, path: bp, colors: [pal.bodyTop, pal.bodyMid, pal.bodyBot], start: CGPoint(x: 65, y: 70), end: CGPoint(x: 135, y: 144))
            ctx.setStrokeColor(pal.rim.cgColor)
            ctx.setLineWidth(2.1)
            ctx.addPath(bp)
            ctx.strokePath()
            // Specular highlight
            let hi = CGMutablePath()
            hi.move(to: CGPoint(x: 68, y: 78))
            hi.addCurve(to: CGPoint(x: 132, y: 78), control1: CGPoint(x: 84, y: 72), control2: CGPoint(x: 116, y: 72))
            hi.addCurve(to: CGPoint(x: 68, y: 78), control1: CGPoint(x: 116, y: 76), control2: CGPoint(x: 84, y: 76))
            ctx.setFillColor(NSColor(hex: 0xFFF7ED, alpha: 0.42).cgColor)
            ctx.addPath(hi)
            ctx.fillPath()
        } else if skin == "chatgpt" {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 100, y: 57))
            p.addCurve(to: CGPoint(x: 150, y: 104), control1: CGPoint(x: 122, y: 57), control2: CGPoint(x: 146, y: 72))
            p.addCurve(to: CGPoint(x: 124, y: 149), control1: CGPoint(x: 153, y: 128), control2: CGPoint(x: 142, y: 148))
            p.addLine(to: CGPoint(x: 111, y: 143))
            p.addLine(to: CGPoint(x: 89, y: 143))
            p.addLine(to: CGPoint(x: 76, y: 149))
            p.addCurve(to: CGPoint(x: 50, y: 104), control1: CGPoint(x: 58, y: 148), control2: CGPoint(x: 47, y: 128))
            p.addCurve(to: CGPoint(x: 100, y: 57), control1: CGPoint(x: 54, y: 72), control2: CGPoint(x: 78, y: 57))
            p.closeSubpath()
            fillLinearGradient(ctx, path: p, colors: [pal.bodyTop, pal.bodyMid, pal.bodyBot], start: CGPoint(x: 65, y: 57), end: CGPoint(x: 135, y: 150))
            ctx.setStrokeColor(pal.rim.cgColor)
            ctx.setLineWidth(2.1)
            ctx.addPath(p)
            ctx.strokePath()
            // Subtle hex crest
            let hex = CGMutablePath()
            let pts = [CGPoint(x: 100, y: 130), CGPoint(x: 105, y: 133), CGPoint(x: 105, y: 138), CGPoint(x: 100, y: 141), CGPoint(x: 95, y: 138), CGPoint(x: 95, y: 133)]
            hex.addLines(between: pts)
            hex.closeSubpath()
            ctx.setStrokeColor(NSColor(hex: 0xD1FAE5, alpha: 0.65).cgColor)
            ctx.setLineWidth(1.4)
            ctx.addPath(hex)
            ctx.strokePath()
        } else {
            // Antigravity Delta-Arch
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 100, y: 56))
            p.addCurve(to: CGPoint(x: 150, y: 120), control1: CGPoint(x: 124, y: 56), control2: CGPoint(x: 146, y: 84))
            p.addCurve(to: CGPoint(x: 128, y: 150), control1: CGPoint(x: 152, y: 138), control2: CGPoint(x: 142, y: 150))
            p.addCurve(to: CGPoint(x: 100, y: 141), control1: CGPoint(x: 118, y: 150), control2: CGPoint(x: 112, y: 141))
            p.addCurve(to: CGPoint(x: 72, y: 150), control1: CGPoint(x: 88, y: 141), control2: CGPoint(x: 82, y: 150))
            p.addCurve(to: CGPoint(x: 50, y: 120), control1: CGPoint(x: 58, y: 150), control2: CGPoint(x: 48, y: 138))
            p.addCurve(to: CGPoint(x: 100, y: 56), control1: CGPoint(x: 54, y: 84), control2: CGPoint(x: 76, y: 56))
            p.closeSubpath()
            fillLinearGradient(ctx, path: p, colors: [pal.bodyTop, pal.bodyMid, NSColor(hex: 0x8B5CF6), pal.bodyBot], start: CGPoint(x: 65, y: 56), end: CGPoint(x: 135, y: 150))
            ctx.setStrokeColor(pal.rim.cgColor)
            ctx.setLineWidth(2.1)
            ctx.addPath(p)
            ctx.strokePath()
            let hi = CGMutablePath()
            hi.move(to: CGPoint(x: 74, y: 76))
            hi.addCurve(to: CGPoint(x: 126, y: 76), control1: CGPoint(x: 85, y: 64), control2: CGPoint(x: 115, y: 64))
            hi.addCurve(to: CGPoint(x: 74, y: 76), control1: CGPoint(x: 115, y: 71), control2: CGPoint(x: 85, y: 71))
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.28).cgColor)
            ctx.addPath(hi)
            ctx.fillPath()
        }
        // Bottom thruster glow
        ctx.setFillColor(pal.orbit.withAlphaComponent(0.55).cgColor)
        ctx.fillEllipse(in: CGRect(x: 84, y: 142, width: 32, height: 7))
    }

    private func drawVisorAndEyes(_ ctx: CGContext) {
        let pal = palette()
        let visor = CGPath(roundedRect: CGRect(x: 65, y: 92, width: 70, height: 36), cornerWidth: 18, cornerHeight: 18, transform: nil)
        ctx.setFillColor(pal.visor.cgColor)
        ctx.addPath(visor)
        ctx.fillPath()
        ctx.setStrokeColor(pal.visorStroke.cgColor)
        ctx.setLineWidth(1.5)
        ctx.addPath(visor)
        ctx.strokePath()

        switch visualState {
        case .happy:
            ctx.setStrokeColor(NSColor(hex: 0x6EE7B7).cgColor)
            ctx.setLineWidth(3.5)
            ctx.setLineCap(.round)
            for bx in [77.0, 109.0] as [CGFloat] {
                let p = CGMutablePath()
                p.move(to: CGPoint(x: bx, y: 113))
                p.addQuadCurve(to: CGPoint(x: bx + 14, y: 113), control: CGPoint(x: bx + 7, y: 101))
                ctx.addPath(p)
                ctx.strokePath()
            }
        case .error:
            ctx.setStrokeColor(NSColor(hex: 0xFCA5A5).cgColor)
            ctx.setLineWidth(3.4)
            ctx.setLineCap(.round)
            for bx in [79.0, 111.0] as [CGFloat] {
                ctx.move(to: CGPoint(x: bx, y: 104)); ctx.addLine(to: CGPoint(x: bx + 10, y: 116))
                ctx.move(to: CGPoint(x: bx + 10, y: 104)); ctx.addLine(to: CGPoint(x: bx, y: 116))
            }
            ctx.strokePath()
        case .sleeping:
            ctx.setStrokeColor(pal.p1.withAlphaComponent(0.85).cgColor)
            ctx.setLineWidth(3.0)
            ctx.setLineCap(.round)
            for bx in [78.0, 110.0] as [CGFloat] {
                let p = CGMutablePath()
                p.move(to: CGPoint(x: bx, y: 111))
                p.addQuadCurve(to: CGPoint(x: bx + 12, y: 111), control: CGPoint(x: bx + 6, y: 115))
                ctx.addPath(p)
                ctx.strokePath()
            }
        default:
            let tx = eyeDx * 6.0
            let ty = eyeDy * 4.0
            let eyeH: CGFloat = isBlinking ? 2.5 : 16.0
            let eyeY: CGFloat = 110.0 - eyeH / 2 + ty
            for bx in [78.0, 110.0] as [CGFloat] {
                let ep = CGPath(roundedRect: CGRect(x: bx + tx, y: eyeY, width: 12, height: eyeH), cornerWidth: 6, cornerHeight: min(6, eyeH / 2), transform: nil)
                fillLinearGradient(ctx, path: ep, colors: [pal.eyeCore, pal.eyeEdge], start: CGPoint(x: bx + tx, y: eyeY), end: CGPoint(x: bx + tx + 12, y: eyeY + eyeH))
                if !isBlinking {
                    ctx.setFillColor(NSColor.white.cgColor)
                    ctx.fillEllipse(in: CGRect(x: bx + tx + 2.2, y: eyeY + 2.2, width: 4.2, height: 4.2))
                }
            }
        }

        if visualState == .working {
            let b1 = 4 + 6 * abs(sin(phase * 3.5))
            let b2 = 5 + 7 * abs(cos(phase * 3.5))
            let b3 = 4 + 6 * abs(sin(phase * 3.5 + 1.2))
            ctx.setFillColor(pal.orbit.cgColor)
            ctx.fill(CGRect(x: 93, y: 125 - b1, width: 3.2, height: b1))
            ctx.setFillColor(pal.p1.cgColor)
            ctx.fill(CGRect(x: 98.4, y: 125 - b2, width: 3.2, height: b2))
            ctx.setFillColor(pal.orbit.cgColor)
            ctx.fill(CGRect(x: 103.8, y: 125 - b3, width: 3.2, height: b3))
        }
    }

    private func drawCrown(_ ctx: CGContext) {
        let pal = palette()
        ctx.saveGState()
        ctx.translateBy(x: 100, y: 44)
        var crownRot: CGFloat = 0
        var crownScale: CGFloat = 1 + 0.06 * sin(phase)
        if visualState == .thinking { crownRot = phase * 1.4 }
        else if visualState == .working { crownScale = 1 + 0.14 * abs(sin(phase * 3)) }
        else if visualState == .happy { crownScale = 1.15 + 0.1 * sin(phase * 4) }
        else if visualState == .sleeping { ctx.setAlpha(0.5) }
        ctx.rotate(by: crownRot)
        ctx.scaleBy(x: crownScale, y: crownScale)

        if skin == "claude" {
            for deg in stride(from: 0.0, to: 180.0, by: 30.0) {
                ctx.saveGState()
                ctx.rotate(by: CGFloat(deg) * .pi / 180.0)
                let thick: CGFloat = (Int(deg) % 60 == 0) ? 4.0 : 3.3
                let len: CGFloat = (Int(deg) % 60 == 0) ? 34.0 : 31.0
                let rp = CGPath(roundedRect: CGRect(x: -thick / 2, y: -len / 2, width: thick, height: len), cornerWidth: thick / 2, cornerHeight: thick / 2, transform: nil)
                fillLinearGradient(ctx, path: rp, colors: [NSColor(hex: 0xFEF3C7), NSColor(hex: 0xF59E6C), NSColor(hex: 0xD97757)], start: CGPoint(x: 0, y: -len / 2), end: CGPoint(x: 0, y: len / 2))
                ctx.restoreGState()
            }
            ctx.setFillColor(NSColor(hex: 0xFFF7ED).cgColor)
            ctx.fillEllipse(in: CGRect(x: -4.6, y: -4.6, width: 9.2, height: 9.2))
        } else if skin == "chatgpt" {
            ctx.setStrokeColor(pal.orbit.cgColor)
            ctx.setLineWidth(3.0)
            ctx.setLineCap(.round)
            for deg in stride(from: 0.0, to: 360.0, by: 60.0) {
                ctx.saveGState()
                ctx.rotate(by: CGFloat(deg) * .pi / 180.0)
                let p = CGMutablePath()
                p.move(to: CGPoint(x: -5, y: -16))
                p.addCurve(to: CGPoint(x: 11, y: -5), control1: CGPoint(x: 3, y: -20), control2: CGPoint(x: 12, y: -14))
                p.addCurve(to: CGPoint(x: 0, y: 4), control1: CGPoint(x: 10, y: 1), control2: CGPoint(x: 5, y: 4))
                ctx.addPath(p)
                ctx.strokePath()
                ctx.restoreGState()
            }
            let hex = CGMutablePath()
            hex.addLines(between: [CGPoint(x: 0, y: -5), CGPoint(x: 4.3, y: -2.5), CGPoint(x: 4.3, y: 2.5), CGPoint(x: 0, y: 5), CGPoint(x: -4.3, y: 2.5), CGPoint(x: -4.3, y: -2.5)])
            hex.closeSubpath()
            ctx.setFillColor(NSColor(hex: 0xECFDF5).cgColor)
            ctx.addPath(hex)
            ctx.fillPath()
        } else {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: -24))
            p.addQuadCurve(to: CGPoint(x: 24, y: 0), control: .zero)
            p.addQuadCurve(to: CGPoint(x: 0, y: 24), control: .zero)
            p.addQuadCurve(to: CGPoint(x: -24, y: 0), control: .zero)
            p.addQuadCurve(to: CGPoint(x: 0, y: -24), control: .zero)
            p.closeSubpath()
            fillLinearGradient(ctx, path: p, colors: [NSColor(hex: 0x4FACFE), NSColor(hex: 0x6B7BFF), NSColor(hex: 0xB06BFF), NSColor(hex: 0xFF7EB3)], start: CGPoint(x: -20, y: -20), end: CGPoint(x: 20, y: 20))
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.55).cgColor)
            ctx.setLineWidth(1.0)
            ctx.addPath(p)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func drawErrorTriangle(_ ctx: CGContext) {
        let blink = 0.55 + 0.45 * abs(sin(phase * 4.5))
        ctx.saveGState()
        ctx.setAlpha(blink)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 100, y: 15))
        p.addLine(to: CGPoint(x: 122, y: 54))
        p.addLine(to: CGPoint(x: 78, y: 54))
        p.closeSubpath()
        ctx.setFillColor(NSColor(hex: 0xEF4444).cgColor)
        ctx.addPath(p)
        ctx.fillPath()
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(2.0)
        ctx.addPath(p)
        ctx.strokePath()
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(CGRect(x: 97.8, y: 28, width: 4.4, height: 14))
        ctx.fillEllipse(in: CGRect(x: 97.4, y: 45.5, width: 5.2, height: 5.2))
        ctx.restoreGState()
    }

    private func drawApprovalShield(_ ctx: CGContext) {
        let pulse = 0.65 + 0.35 * abs(sin(phase * 3.5))
        ctx.saveGState()
        ctx.setAlpha(pulse)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 100, y: 15))
        p.addLine(to: CGPoint(x: 118, y: 22))
        p.addLine(to: CGPoint(x: 118, y: 36))
        p.addCurve(to: CGPoint(x: 100, y: 58), control1: CGPoint(x: 118, y: 47), control2: CGPoint(x: 109, y: 54))
        p.addCurve(to: CGPoint(x: 82, y: 36), control1: CGPoint(x: 91, y: 54), control2: CGPoint(x: 82, y: 47))
        p.addLine(to: CGPoint(x: 82, y: 22))
        p.closeSubpath()
        ctx.setFillColor(NSColor(hex: 0xF59E0B).cgColor)
        ctx.addPath(p)
        ctx.fillPath()
        ctx.setStrokeColor(NSColor(hex: 0xFEF3C7).cgColor)
        ctx.setLineWidth(2.0)
        ctx.addPath(p)
        ctx.strokePath()
        ctx.setFillColor(NSColor(hex: 0x1C1917).cgColor)
        ctx.fill(CGRect(x: 97.8, y: 27, width: 4.4, height: 13))
        ctx.fillEllipse(in: CGRect(x: 97.5, y: 43.5, width: 5.0, height: 5.0))
        ctx.restoreGState()
    }

    private func drawConfetti(_ ctx: CGContext) {
        let burst = abs(sin(phase * 3.0))
        draw4PointStar(ctx, center: CGPoint(x: 34, y: 82 - burst * 8), radius: 6, color: NSColor(hex: 0x34D399, alpha: burst))
        draw4PointStar(ctx, center: CGPoint(x: 166, y: 80 - burst * 8), radius: 7, color: NSColor(hex: 0xFBBF24, alpha: burst))
        ctx.setFillColor(NSColor(hex: 0xF472B6, alpha: burst).cgColor)
        ctx.fillEllipse(in: CGRect(x: 48, y: 32 - burst * 6, width: 7, height: 7))
        ctx.setFillColor(NSColor(hex: 0x60A5FA, alpha: burst).cgColor)
        ctx.fillEllipse(in: CGRect(x: 145, y: 30 - burst * 6, width: 7, height: 7))
    }

    private func drawThinkingHammer(_ ctx: CGContext) {
        let pal = palette()
        let swing = sin(phase * 3.0) * 0.72
        ctx.saveGState()
        ctx.translateBy(x: 100, y: 128)
        ctx.rotate(by: swing)
        ctx.translateBy(x: -100, y: -128)
        // Handle
        let handle = CGPath(roundedRect: CGRect(x: 97.2, y: 76, width: 5.6, height: 46), cornerWidth: 2.8, cornerHeight: 2.8, transform: nil)
        ctx.setFillColor(NSColor(hex: 0xD97706).cgColor); ctx.addPath(handle); ctx.fillPath()
        // Mallet head
        let head = CGPath(roundedRect: CGRect(x: 82, y: 64, width: 36, height: 16), cornerWidth: 5, cornerHeight: 5, transform: nil)
        fillLinearGradient(ctx, path: head, colors: [NSColor(hex: 0xE5E7EB), NSColor(hex: 0x9CA3AF)], start: CGPoint(x: 82, y: 64), end: CGPoint(x: 118, y: 80))
        ctx.setStrokeColor(NSColor(hex: 0x4B5563).cgColor); ctx.setLineWidth(1.4); ctx.addPath(head); ctx.strokePath()
        // Paw
        ctx.setFillColor(pal.paw.cgColor)
        ctx.fillEllipse(in: CGRect(x: 93, y: 111, width: 14, height: 14))
        ctx.restoreGState()
    }

    private func drawPlanningBlueprint(_ ctx: CGContext) {
        ctx.saveGState()
        let bp = CGPath(roundedRect: CGRect(x: 136, y: 54, width: 42, height: 52), cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.setFillColor(NSColor(hex: 0x1D4ED8, alpha: 0.92).cgColor); ctx.addPath(bp); ctx.fillPath()
        ctx.setStrokeColor(NSColor(hex: 0x93C5FD).cgColor); ctx.setLineWidth(1.6); ctx.addPath(bp); ctx.strokePath()
        ctx.setStrokeColor(NSColor(hex: 0xDBEAFE).cgColor); ctx.setLineWidth(1.8); ctx.setLineCap(.round)
        for (i, ly) in ([68.0, 78.0, 88.0] as [CGFloat]).enumerated() {
            let w: CGFloat = i == 2 ? 16 : 26
            ctx.move(to: CGPoint(x: 144, y: ly)); ctx.addLine(to: CGPoint(x: 144 + w, y: ly))
        }
        ctx.strokePath()
        // Sketching pencil
        let px = 158 + sin(phase * 4.5) * 6
        let py = 86 + cos(phase * 4.5) * 4
        ctx.setStrokeColor(NSColor(hex: 0xFACC15).cgColor); ctx.setLineWidth(4.0)
        ctx.move(to: CGPoint(x: px, y: py)); ctx.addLine(to: CGPoint(x: px + 14, y: py - 14))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawSwarmSubagents(_ ctx: CGContext) {
        let pal = palette()
        // Baton
        ctx.saveGState()
        ctx.translateBy(x: 148, y: 116)
        ctx.rotate(by: sin(phase * 4.5) * 0.45)
        ctx.setStrokeColor(NSColor(hex: 0xF8FAFC).cgColor); ctx.setLineWidth(3.0); ctx.setLineCap(.round)
        ctx.move(to: .zero); ctx.addLine(to: CGPoint(x: 30, y: -34)); ctx.strokePath()
        ctx.setFillColor(NSColor(hex: 0xFACC15).cgColor); ctx.fillEllipse(in: CGRect(x: 27, y: -39, width: 7, height: 7))
        ctx.setFillColor(pal.paw.cgColor); ctx.fillEllipse(in: CGRect(x: -5.5, y: -5.5, width: 11, height: 11))
        ctx.restoreGState()

        // 3 skin-matched mini subagents with yellow hard hats
        let positions: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (20, 132 + sin(phase * 3.2) * 4, 26, 24),
            (156, 132 + cos(phase * 3.2) * 4, 26, 24),
            (26, 76 + sin(phase * 2.8 + 1) * 4, 22, 20)
        ]
        for (x, y, w, h) in positions {
            if skin == "claude" {
                ctx.setFillColor(NSColor(hex: 0xB04E32).cgColor)
                for i in 0..<4 {
                    let lx = x + 3 + CGFloat(i) * ((w - 9) / 3)
                    ctx.fill(CGRect(x: lx, y: y + h - 2, width: 3.0, height: 5.0))
                }
                ctx.setFillColor(pal.bodyMid.cgColor)
                ctx.fill(CGRect(x: x - 3, y: y + h * 0.35, width: 4, height: h * 0.33))
                ctx.fill(CGRect(x: x + w - 1, y: y + h * 0.35, width: 4, height: h * 0.33))
            }
            let bp = CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: w * 0.32, cornerHeight: w * 0.32, transform: nil)
            fillLinearGradient(ctx, path: bp, colors: [pal.bodyTop, pal.bodyBot], start: CGPoint(x: x, y: y), end: CGPoint(x: x + w, y: y + h))
            let vp = CGPath(roundedRect: CGRect(x: x + w * 0.15, y: y + h * 0.28, width: w * 0.7, height: h * 0.42), cornerWidth: 4, cornerHeight: 4, transform: nil)
            ctx.setFillColor(pal.visor.cgColor); ctx.addPath(vp); ctx.fillPath()
            ctx.setFillColor(pal.p1.cgColor)
            ctx.fillEllipse(in: CGRect(x: x + w * 0.28, y: y + h * 0.42, width: 3.6, height: 3.6))
            ctx.fillEllipse(in: CGRect(x: x + w * 0.58, y: y + h * 0.42, width: 3.6, height: 3.6))
            // Yellow hard hat
            let hat = CGMutablePath()
            hat.move(to: CGPoint(x: x + 1, y: y + 2))
            hat.addCurve(to: CGPoint(x: x + w - 1, y: y + 2), control1: CGPoint(x: x + 1, y: y - 11), control2: CGPoint(x: x + w - 1, y: y - 11))
            hat.closeSubpath()
            ctx.setFillColor(NSColor(hex: 0xFACC15).cgColor); ctx.addPath(hat); ctx.fillPath()
            let brim = CGPath(roundedRect: CGRect(x: x - 3, y: y, width: w + 6, height: 4), cornerWidth: 2, cornerHeight: 2, transform: nil)
            ctx.setFillColor(NSColor(hex: 0xEAB308).cgColor); ctx.addPath(brim); ctx.fillPath()
        }
    }

    private func drawSearchGlobeAndLoupe(_ ctx: CGContext) {
        let ping = (phase.truncatingRemainder(dividingBy: 2.0)) / 2.0
        ctx.setStrokeColor(NSColor(hex: 0x38BDF8, alpha: 1 - ping).cgColor)
        ctx.setLineWidth(1.8)
        let pr = 14 + ping * 14
        ctx.strokeEllipse(in: CGRect(x: 42 - pr, y: 68 - pr, width: pr * 2, height: pr * 2))
        ctx.setFillColor(NSColor(hex: 0x0F172A).cgColor)
        ctx.fillEllipse(in: CGRect(x: 29, y: 55, width: 26, height: 26))
        ctx.setStrokeColor(NSColor(hex: 0x38BDF8).cgColor)
        ctx.strokeEllipse(in: CGRect(x: 29, y: 55, width: 26, height: 26))
        ctx.strokeEllipse(in: CGRect(x: 35.5, y: 55, width: 13, height: 26))
        ctx.move(to: CGPoint(x: 29, y: 68)); ctx.addLine(to: CGPoint(x: 55, y: 68)); ctx.strokePath()
        // Sweeping magnifying glass
        let lx = 128 + sin(phase * 2.5) * 14
        let ly = 114 + cos(phase * 2.5) * 8
        ctx.setStrokeColor(NSColor(hex: 0xCBD5E1).cgColor); ctx.setLineWidth(5.5); ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: lx + 12, y: ly + 12)); ctx.addLine(to: CGPoint(x: lx + 28, y: ly + 28)); ctx.strokePath()
        ctx.setFillColor(NSColor(hex: 0x38BDF8, alpha: 0.22).cgColor)
        ctx.fillEllipse(in: CGRect(x: lx - 17, y: ly - 17, width: 34, height: 34))
        ctx.setStrokeColor(NSColor(hex: 0xE2E8F0).cgColor); ctx.setLineWidth(3.5)
        ctx.strokeEllipse(in: CGRect(x: lx - 17, y: ly - 17, width: 34, height: 34))
    }

    private func drawSleepingZzz(_ ctx: CGContext) {
        let letters: [(String, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            ("z", 122, 54, 11, 0.0),
            ("Z", 132, 38, 14, 0.33),
            ("Z", 145, 22, 17, 0.66)
        ]
        for (ch, x, y, sz, offset) in letters {
            let t = ((phase * 0.45 + offset).truncatingRemainder(dividingBy: 1.0))
            let alpha = sin(t * .pi)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: sz, weight: .bold),
                .foregroundColor: NSColor.white.withAlphaComponent(alpha * 0.9)
            ]
            NSString(string: ch).draw(at: NSPoint(x: x + t * 8, y: y - t * 14), withAttributes: attrs)
        }
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(calibratedRed: r, green: g, blue: b, alpha: alpha)
    }
}
