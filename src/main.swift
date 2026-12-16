// Zara — desktop pet para macOS
// Uma cachorrinha em pixel art que vive na sua tela: anda, corre, pula,
// dorme em cima do Dock, se espreguiça, brinca e persegue o cursor.

import AppKit
import Combine
import ImageIO

// MARK: - Sprite sheet

struct AnimInfo: Decodable {
    let label: String
    let row: Int
    let frames: Int
    let fps: Double
    let loop: Bool
}

struct SheetMeta: Decodable {
    let frameWidth: Int
    let frameHeight: Int
    let animations: [String: AnimInfo]
}

final class SpriteSheet {
    let meta: SheetMeta
    private(set) var frames: [String: [CGImage]] = [:]
    private(set) var alphas: [String: [[UInt8]]] = [:]
    var fw: Int { meta.frameWidth }
    var fh: Int { meta.frameHeight }

    init?(directory: URL) {
        let jsonURL = directory.appendingPathComponent("zara_spritesheet.json")
        let pngURL = directory.appendingPathComponent("zara_spritesheet.png")
        guard let data = try? Data(contentsOf: jsonURL),
              let meta = try? JSONDecoder().decode(SheetMeta.self, from: data),
              let src = CGImageSourceCreateWithURL(pngURL as CFURL, nil),
              let sheet = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        self.meta = meta
        for (name, a) in meta.animations {
            var list: [CGImage] = []
            var masks: [[UInt8]] = []
            for i in 0..<a.frames {
                let rect = CGRect(x: i * meta.frameWidth, y: a.row * meta.frameHeight,
                                  width: meta.frameWidth, height: meta.frameHeight)
                guard let img = sheet.cropping(to: rect) else { continue }
                list.append(img)
                masks.append(SpriteSheet.alphaMask(img))
            }
            frames[name] = list
            alphas[name] = masks
        }
    }

    /// Canal alfa de cada quadro (linha 0 = topo), usado para saber se o mouse está em cima da Zara.
    static func alphaMask(_ img: CGImage) -> [UInt8] {
        let w = img.width, h = img.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        buf.withUnsafeMutableBytes { ptr in
            if let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                   bytesPerRow: w * 4, space: cs,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
        }
        var mask = [UInt8](repeating: 0, count: w * h)
        for i in 0..<(w * h) { mask[i] = buf[i * 4 + 3] }
        return mask
    }
}

// MARK: - Janela invisível

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class PetView: NSView {
    var image: CGImage?
    var flippedSprite = false
    var heart: CGFloat = 0          // 1 → 0 enquanto o coração sobe e some
    var heartX: CGFloat = 34        // em pixels do sprite
    var scale: CGFloat = 3
    weak var pet: Pet?

    static let topMargin: CGFloat = 16   // espaço acima do sprite para o coração

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        ctx.interpolationQuality = .none
        if let img = image {
            let r = CGRect(x: 0, y: 0, width: CGFloat(img.width) * scale, height: CGFloat(img.height) * scale)
            ctx.saveGState()
            if flippedSprite {
                ctx.translateBy(x: r.width, y: 0)
                ctx.scaleBy(x: -1, y: 1)
            }
            ctx.draw(img, in: r)
            ctx.restoreGState()
        }
        if heart > 0 { drawHeart(ctx) }
    }

    private func drawHeart(_ ctx: CGContext) {
        let pattern = [
            ".XX.XX.",
            "XXXXXXX",
            "XXXXXXX",
            ".XXXXX.",
            "..XXX..",
            "...X...",
        ]
        let s = scale
        let cx = flippedSprite ? 48 - heartX : heartX
        let ox = (cx - 3.5) * s
        let oy = (44 + (1 - heart) * 10) * s
        ctx.setFillColor(NSColor(calibratedRed: 0.93, green: 0.27, blue: 0.38, alpha: min(1, heart * 1.6)).cgColor)
        for (r, row) in pattern.enumerated() {
            for (c, ch) in row.enumerated() where ch == "X" {
                ctx.fill(CGRect(x: ox + CGFloat(c) * s, y: oy + CGFloat(5 - r) * s, width: s, height: s))
            }
        }
    }

    override func mouseDown(with event: NSEvent) { pet?.mouseDown() }
    override func mouseDragged(with event: NSEvent) { pet?.mouseDragged() }
    override func mouseUp(with event: NSEvent) { pet?.mouseUp() }
}

// MARK: - Comportamento

enum PetState {
    case idle, walk, run, sit, sleep, jump, play, stretch, chase, dragged, fall, land
    case goCenter, asking, organizing   // arrumação da Mesa
    case goSpot                         // vai para um canto (Pomodoro)
}

final class Pet: NSObject {
    let sheet: SpriteSheet
    let window: PetPanel
    let view: PetView
    var scale: CGFloat

    var pos = CGPoint.zero
    var facingLeft = false
    var state: PetState = .idle

    // animação
    var anim = "idle"
    var frame = 0
    var frameClock = 0.0
    var animDone = false
    var loops = 0
    var holdFrame: Int?

    // estado
    var stateTime = 0.0
    var stateLimit = 3.0
    var targetX: CGFloat = 0
    var speed: CGFloat = 0
    var vy: CGFloat = 0

    // configurações (janela de Preferências)
    let settings: ZaraSettings
    private var subscriptions = Set<AnyCancellable>()
    var followMouse: Bool { get { settings.followMouse } set { settings.followMouse = newValue } }
    var askBeforeOrganizing: Bool { settings.askBeforeOrganizing }
    var autoCheckDesktop: Bool { settings.autoCheckDesktop }
    var messyThreshold: Int { settings.messyThreshold }
    /// velocidade relativa ao tamanho e à preferência do usuário
    var spd: CGFloat { scale / 3 * CGFloat(settings.speed) }

    // telas
    var screen: NSScreen = NSScreen.main ?? NSScreen.screens[0]

    // Pomodoro
    let pomodoro: Pomodoro
    var onStatusText: ((String) -> Void)?
    private var lastStatus = ""
    var focusing: Bool { pomodoro.isFocus }
    var onBreak: Bool { pomodoro.isBreak }

    // mouse
    var chaseUntil = 0.0
    var lastMouse = NSPoint.zero
    var lastMouseMove = 0.0
    var lastJumpAtCursor = 0.0
    var dragOffset = NSPoint.zero
    var dragStart = NSPoint.zero
    var didDrag = false
    var mouseIsDown = false
    var clickTimes: [Double] = []
    var heartTime = 0.0

    // arrumação da Mesa
    let organizer = DesktopOrganizer()
    let bubble = Bubble()
    var nextDesktopCheck = 20.0
    var snoozeUntil = 0.0
    var organizeAfterWalk = false
    var organizing = false
    var nextOrganizeStep = 0.0
    var pendingCount = 0

    var clock = 0.0
    var lastTick = CACurrentMediaTime()
    var timer: Timer?

    init(sheet: SpriteSheet, settings: ZaraSettings) {
        self.sheet = sheet
        self.settings = settings
        self.scale = CGFloat(settings.scale)
        self.pomodoro = Pomodoro(settings: settings)
        let size = Pet.windowSize(sheet: sheet, scale: scale)
        window = PetPanel(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        view = PetView(frame: NSRect(origin: .zero, size: size))
        super.init()

        view.scale = scale
        view.pet = self
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.contentView = view

        let vf = currentScreen().visibleFrame
        pos = CGPoint(x: CGFloat.random(in: vf.minX...(vf.maxX - size.width)), y: groundY())
        facingLeft = Bool.random()
        window.setFrameOrigin(pos)
        window.orderFrontRegardless()

        enter(.stretch)   // ela acorda se espreguiçando

        settings.$scale.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] v in self?.setScale(CGFloat(v)) }
            .store(in: &subscriptions)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let t = Timer(timeInterval: 1.0 / 60.0, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    static func windowSize(sheet: SpriteSheet, scale: CGFloat) -> NSSize {
        NSSize(width: CGFloat(sheet.fw) * scale, height: (CGFloat(sheet.fh) + PetView.topMargin) * scale)
    }

    var width: CGFloat { CGFloat(sheet.fw) * scale }

    func setScale(_ s: CGFloat) {
        scale = s
        view.scale = s
        let size = Pet.windowSize(sheet: sheet, scale: s)
        window.setContentSize(size)
        view.frame = NSRect(origin: .zero, size: size)
        if state != .dragged && state != .fall { pos.y = groundY() }
        clampX()
        window.setFrameOrigin(pos)
    }

    // MARK: tela

    /// A tela em que a Zara está agora.
    func currentScreen() -> NSScreen { screen }

    /// Chão = topo do Dock (ou base da tela se o Dock estiver escondido).
    func groundY() -> CGFloat {
        screen.visibleFrame.minY - 2 * scale
    }

    static func screenID(_ s: NSScreen) -> UInt32 {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// Duas telas encostadas lado a lado (a Zara consegue passar de uma para a outra).
    static func sideBySide(_ a: NSRect, _ b: NSRect) -> Bool {
        let touch = abs(a.maxX - b.minX) < 2 || abs(b.maxX - a.minX) < 2
        let overlapY = min(a.maxY, b.maxY) - max(a.minY, b.minY) > 0
        return touch && overlapY
    }

    /// As telas por onde ela pode andar: a atual e as que estão encostadas nela, em sequência.
    func walkableScreens() -> [NSScreen] {
        guard settings.multiMonitor else { return [screen] }
        var chain = [screen]
        var ids: Set<UInt32> = [Pet.screenID(screen)]
        var grew = true
        while grew {
            grew = false
            for s in NSScreen.screens where !ids.contains(Pet.screenID(s)) {
                if chain.contains(where: { Pet.sideBySide($0.frame, s.frame) }) {
                    chain.append(s)
                    ids.insert(Pet.screenID(s))
                    grew = true
                }
            }
        }
        return chain.sorted { $0.frame.minX < $1.frame.minX }
    }

    func walkRange() -> ClosedRange<CGFloat> {
        let screens = walkableScreens()
        let minX = screens.map { $0.visibleFrame.minX }.min() ?? screen.visibleFrame.minX
        let maxX = (screens.map { $0.visibleFrame.maxX }.max() ?? screen.visibleFrame.maxX) - width
        return minX...max(minX, maxX)
    }

    /// Atualiza a tela atual quando ela atravessa para outro monitor (ou é arrastada).
    func refreshScreen() {
        let cx = pos.x + width / 2
        if state == .dragged || state == .fall {
            let c = NSPoint(x: cx, y: pos.y + 20 * scale)
            if let s = NSScreen.screens.first(where: { $0.frame.contains(c) }) { screen = s }
            return
        }
        if cx >= screen.frame.minX && cx < screen.frame.maxX { return }
        if let s = walkableScreens().first(where: { cx >= $0.frame.minX && cx < $0.frame.maxX }) { screen = s }
    }

    /// Um monitor foi conectado, desconectado ou mudou de posição.
    @objc func screensChanged() {
        let id = Pet.screenID(screen)
        screen = NSScreen.screens.first { Pet.screenID($0) == id } ?? NSScreen.main ?? NSScreen.screens[0]
        let c = NSPoint(x: pos.x + width / 2, y: pos.y + 10 * scale)
        if !NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -4, dy: -40).contains(c) }) {
            pos.x = screen.visibleFrame.midX - width / 2   // o monitor dela sumiu: volta para a tela principal
        }
        if state != .dragged && state != .fall { pos.y = groundY() }
        clampX()
        window.setFrameOrigin(pos)
    }

    func clampX() {
        if state == .dragged { return }   // no colo ela vai para onde você levar
        let r = walkRange()
        pos.x = min(max(pos.x, r.lowerBound - 2 * scale), r.upperBound + 2 * scale)
    }

    // MARK: animação

    func setAnim(_ name: String, restart: Bool = false) {
        if restart || name != anim {
            anim = name
            frame = 0
            frameClock = 0
            animDone = false
            loops = 0
        }
    }

    func advanceAnim(_ dt: Double) {
        if let h = holdFrame { frame = h; return }
        guard let info = sheet.meta.animations[anim] else { return }
        frameClock += dt
        let spf = 1.0 / info.fps
        while frameClock >= spf {
            frameClock -= spf
            if frame + 1 < info.frames {
                frame += 1
            } else if info.loop {
                frame = 0
                loops += 1
            } else {
                animDone = true
            }
        }
    }

    // MARK: estados

    var chaseActive: Bool { followMouse || clock < chaseUntil }

    func enter(_ s: PetState) {
        state = s
        stateTime = 0
        holdFrame = nil
        switch s {
        case .idle:
            setAnim("idle", restart: true); stateLimit = .random(in: 2...5)
        case .walk:
            setAnim("walk"); speed = 55 * spd; pickTarget(far: false)
        case .run:
            setAnim("run"); speed = 210 * spd; pickTarget(far: true)
        case .sit:
            setAnim("sit", restart: true); stateLimit = .random(in: 5...10)
        case .sleep:
            setAnim("sleep", restart: true); stateLimit = .random(in: 30...75)
        case .jump:
            setAnim("jump", restart: true)
        case .play:
            setAnim("play", restart: true); stateLimit = Double(Int.random(in: 2...3))
        case .stretch:
            setAnim("stretch", restart: true)
        case .chase:
            setAnim("walk")
        case .dragged:
            setAnim("jump"); holdFrame = 2
        case .fall:
            setAnim("jump"); holdFrame = 4; vy = 0
        case .land:
            setAnim("jump"); holdFrame = 5; stateLimit = 0.22
        case .goCenter:
            let vf = currentScreen().visibleFrame
            targetX = vf.midX - width / 2
            facingLeft = targetX < pos.x
            let far = abs(targetX - pos.x) > 350
            setAnim(far ? "run" : "walk")
            speed = (far ? 210 : 70) * spd
        case .asking:
            setAnim("sit", restart: true); stateLimit = 45
        case .organizing:
            setAnim("run"); speed = 190 * spd; pickOrganizeTarget()
        case .goSpot:
            facingLeft = targetX < pos.x
            let far = abs(targetX - pos.x) > 350
            setAnim(far ? "run" : "walk")
            speed = (far ? 210 : 70) * spd
        }
    }

    func pickTarget(far: Bool) {
        let r = walkRange()
        let minX = r.lowerBound, maxX = r.upperBound
        var t: CGFloat
        if far {
            t = CGFloat.random(in: minX...maxX)
            var tries = 0
            while abs(t - pos.x) < 300 && tries < 10 { t = CGFloat.random(in: minX...maxX); tries += 1 }
        } else {
            let d = CGFloat.random(in: 80...380) * (Bool.random() ? 1 : -1)
            t = pos.x + d
            if t < minX || t > maxX { t = pos.x - d }
            t = min(max(t, minX), maxX)
        }
        targetX = t
        facingLeft = targetX < pos.x
    }

    func cursorIsNear() -> Bool {
        let m = NSEvent.mouseLocation
        let g = groundY()
        return m.y - g < 260 && m.y >= g - 40 && abs(m.x - (pos.x + width / 2)) < 600
    }

    func decide() {
        // foco do Pomodoro: fica quietinha no canto dela
        if focusing { enter(Double.random(in: 0...1) < 0.3 ? .sleep : .sit); return }
        if chaseActive { enter(.chase); return }
        let mouseRecent = clock - lastMouseMove < 1.5
        if settings.chaseCursor && mouseRecent && cursorIsNear() && Double.random(in: 0...1) < 0.55 {
            chaseUntil = clock + 8
            enter(.chase)
            return
        }
        let options: [(PetState, Double)] = onBreak
            ? [(.play, 30), (.run, 15), (.jump, 15), (.walk, 20), (.idle, 8)]   // pausa: hora de brincar
            : [(.walk, 32), (.idle, 16), (.sit, 16), (.run, 7), (.play, 8), (.jump, 6), (.stretch, 5)]
        let total = options.reduce(0) { $0 + $1.1 }
        var r = Double.random(in: 0..<total)
        for (s, w) in options {
            if r < w { enter(s); return }
            r -= w
        }
        enter(.idle)
    }

    func moveToward(_ x: CGFloat, speed: CGFloat, dt: Double) -> Bool {
        let d = x - pos.x
        let step = speed * CGFloat(dt)
        if abs(d) <= step { pos.x = x; return true }
        facingLeft = d < 0
        pos.x += d > 0 ? step : -step
        return false
    }

    func update(_ dt: Double) {
        let onGround = state != .dragged && state != .fall
        if onGround {
            let g = groundY()
            if g < pos.y - 4 { enter(.fall) }   // o chão do outro monitor é mais baixo: ela pula para baixo
            else { pos.y = g }
        }

        switch state {
        case .idle:
            if stateTime > stateLimit { decide() }

        case .walk, .run:
            if moveToward(targetX, speed: speed, dt: dt) {
                if state == .run && Bool.random() { enter(.jump) } else { decide() }
            }

        case .sit:
            if !focusing && chaseActive && clock - lastMouseMove < 0.5 { enter(.chase); break }
            if stateTime > stateLimit {
                let userAway = clock - lastMouseMove > 60
                if Double.random(in: 0...1) < (userAway ? 0.85 : 0.35) { enter(.sleep) } else { decide() }
            }

        case .sleep:
            if stateTime > stateLimit { enter(.stretch) }

        case .jump:
            if (1...4).contains(frame) {
                pos.x += (facingLeft ? -1 : 1) * 70 * spd * CGFloat(dt)
            }
            if animDone { chaseActive ? enter(.chase) : enter(.idle) }

        case .play:
            if loops >= Int(stateLimit) { chaseActive ? enter(.chase) : decide() }

        case .stretch:
            if animDone { enter(.idle) }

        case .chase:
            updateChase(dt)

        case .dragged:
            break

        case .fall:
            vy -= 2600 * CGFloat(dt)
            pos.y += vy * CGFloat(dt)
            let g = groundY()
            if pos.y <= g { pos.y = g; enter(.land) }

        case .land:
            if stateTime > stateLimit { heartTime = 0; enter(.idle) }

        case .goCenter:
            if moveToward(targetX, speed: speed, dt: dt) {
                facingLeft = Bool.random()
                if organizeAfterWalk { beginOrganizing() } else { ask() }
            }

        case .asking:
            if stateTime > stateLimit { decline(quiet: true) }

        case .organizing:
            if moveToward(targetX, speed: speed, dt: dt) { pickOrganizeTarget() }

        case .goSpot:
            if moveToward(targetX, speed: speed, dt: dt) {
                facingLeft = pos.x + width / 2 > screen.visibleFrame.midX   // olha para o meio da tela
                enter(.sit)
            }
        }
        clampX()
    }

    func updateChase(_ dt: Double) {
        let m = NSEvent.mouseLocation
        let g = groundY()
        // ponto do focinho: x≈44 no sprite virado para a direita
        let goRight = m.x > pos.x + width / 2
        let target = goRight ? m.x - 44 * scale : m.x - 4 * scale
        let dist = abs(target - pos.x)
        let mouseIdle = clock - lastMouseMove

        if !chaseActive && mouseIdle > 2 { enter(.sit); return }
        if !followMouse && mouseIdle > 6 { chaseUntil = 0; enter(.sit); return }

        if dist > 150 {
            setAnim("run")
            _ = moveToward(target, speed: 230 * spd, dt: dt)
        } else if dist > 6 {
            setAnim("walk")
            _ = moveToward(target, speed: 80 * spd, dt: dt)
        } else {
            facingLeft = !goRight
            let height = m.y - g
            if height > 40 * scale && height < 95 * scale && clock - lastJumpAtCursor > 1.6 {
                lastJumpAtCursor = clock
                enter(.jump)
            } else if height < 45 * scale {
                setAnim("play")
            } else {
                setAnim("sit")
            }
        }
    }

    // MARK: mouse

    func trackMouse() {
        let m = NSEvent.mouseLocation
        if hypot(m.x - lastMouse.x, m.y - lastMouse.y) > 2 {
            lastMouseMove = clock
            lastMouse = m
        }
    }

    func updateHitTest() {
        if mouseIsDown || state == .dragged {
            if window.ignoresMouseEvents { window.ignoresMouseEvents = false }
            return
        }
        let m = NSEvent.mouseLocation
        let f = window.frame
        var hit = false
        if f.contains(m), let masks = sheet.alphas[anim], frame < masks.count {
            let lx = Int((m.x - f.minX) / scale)
            let ly = Int((m.y - f.minY) / scale)
            let sx = facingLeft ? sheet.fw - 1 - lx : lx
            let sy = sheet.fh - 1 - ly
            if sx >= 0, sx < sheet.fw, sy >= 0, sy < sheet.fh {
                hit = masks[frame][sy * sheet.fw + sx] > 100
            }
        }
        if window.ignoresMouseEvents == hit { window.ignoresMouseEvents = !hit }
    }

    func mouseDown() {
        mouseIsDown = true
        let m = NSEvent.mouseLocation
        dragStart = m
        dragOffset = NSPoint(x: m.x - pos.x, y: m.y - pos.y)
        didDrag = false
    }

    func mouseDragged() {
        let m = NSEvent.mouseLocation
        if !didDrag && hypot(m.x - dragStart.x, m.y - dragStart.y) > 4 {
            didDrag = true
            enter(.dragged)
        }
        if didDrag {
            pos = NSPoint(x: m.x - dragOffset.x, y: m.y - dragOffset.y)
            window.setFrameOrigin(pos)
        }
    }

    func mouseUp() {
        mouseIsDown = false
        if didDrag {
            didDrag = false
            if pos.y > groundY() + 1 { enter(.fall) } else { enter(.land) }
        } else {
            clicked()
        }
    }

    func clicked() {
        heartTime = 1.3
        if focusing {
            bubble.show("Shh… estamos focando! 🤫 Faltam \(pomodoro.clockText() ?? "")", hideAfter: 2.5, now: clock)
            return
        }
        clickTimes = clickTimes.filter { clock - $0 < 1.5 } + [clock]
        if clickTimes.count >= 3 {
            // muitos carinhos: crise de alegria!
            clickTimes.removeAll()
            enter(.run)
            return
        }
        switch state {
        case .sleep: enter(.stretch)
        case .jump, .stretch, .asking, .organizing, .goCenter, .goSpot: break
        default: Bool.random() ? enter(.jump) : enter(.play)
        }
    }

    // MARK: loop

    @objc func tick() {
        let now = CACurrentMediaTime()
        let dt = min(0.05, now - lastTick)
        lastTick = now
        clock += dt
        stateTime += dt
        heartTime = max(0, heartTime - dt)

        trackMouse()
        refreshScreen()
        pomodoroTick()
        desktopTick()
        update(dt)
        advanceAnim(dt)

        view.image = sheet.frames[anim]?[safe: frame]
        view.flippedSprite = facingLeft
        view.heart = CGFloat(heartTime / 1.3)
        view.needsDisplay = true
        if state != .dragged { window.setFrameOrigin(pos) }
        updateHitTest()

        if let t = bubble.hideAt, clock > t { bubble.hide() }
        let headX = pos.x + (facingLeft ? 14 : 34) * scale
        bubble.follow(anchor: NSPoint(x: headX, y: pos.y + 41 * scale), screen: currentScreen().visibleFrame)
    }

    // MARK: Pomodoro

    func pomodoroTick() {
        if let event = pomodoro.tick() { handle(event) }
        let text = pomodoro.clockText().map { (focusing ? "🐾 " : "🎾 ") + $0 } ?? "🐾"
        if text != lastStatus {
            lastStatus = text
            onStatusText?(text)
        }
    }

    func startFocus() {
        pomodoro.startFocus()
        chaseUntil = 0
        if !organizing && state != .dragged && state != .fall {
            // vai para um canto e senta
            targetX = walkRangeOfScreen().upperBound - 16 * scale
            enter(.goSpot)
        }
        bubble.show("Hora de focar! 🤫 Fico aqui quietinha por \(settings.focusMinutes) min.", hideAfter: 4, now: clock)
    }

    func skipPomodoroStep() {
        if let event = pomodoro.skip() { handle(event) }
    }

    func stopPomodoro() {
        guard pomodoro.isRunning else { return }
        pomodoro.stop()
        bubble.show("Pomodoro encerrado. Bom trabalho! 🐶", hideAfter: 3, now: clock)
        if state == .sit || state == .sleep { enter(.stretch) }
    }

    func handle(_ event: Pomodoro.Event) {
        let free = state != .dragged && state != .fall && !organizing
        switch event {
        case .focusEnded(let long):
            playSound()
            heartTime = 1.3
            if free { enter(state == .sleep ? .stretch : .jump) }
            let minutes = long ? settings.longBreakMinutes : settings.shortBreakMinutes
            let msg = long
                ? "Uhuu, \(pomodoro.cyclesDone) focos seguidos! 🎉 Pausa longa de \(minutes) min. Bora brincar? 🎾"
                : "Foco concluído! ✨ Pausa de \(minutes) min. Bora brincar? 🎾"
            bubble.show(msg, buttons: [("Pular pausa", { [weak self] in self?.skipPomodoroStep() })],
                        hideAfter: 10, now: clock)
        case .breakEnded:
            playSound()
            if free { enter(.sit) }
            bubble.show("Fim da pausa! Bora focar de novo? 💪",
                        buttons: [("Agora não", { [weak self] in self?.stopPomodoro() }),
                                  ("Focar!", { [weak self] in self?.startFocus() })],
                        hideAfter: Pomodoro.waitSeconds, now: clock)
        case .waitExpired:
            bubble.hide()
        }
    }

    /// Faixa por onde ela anda só dentro da tela atual (para escolher o canto do foco).
    func walkRangeOfScreen() -> ClosedRange<CGFloat> {
        let vf = screen.visibleFrame
        return vf.minX...max(vf.minX, vf.maxX - width)
    }

    func playSound() {
        guard settings.pomodoroSound else { return }
        NSSound(named: "Glass")?.play()
    }

    // MARK: arrumar a Mesa

    var busyWithDesktop: Bool { organizing || state == .goCenter || state == .asking || state == .organizing }

    func desktopTick() {
        if organizing && clock >= nextOrganizeStep {
            nextOrganizeStep = clock + 0.12
            let more = organizer.step()
            bubble.show("Arrumando a Mesa… \(organizer.done)/\(organizer.total) 🧹", now: clock)
            if !more { finishOrganizing() }
        }
        if autoCheckDesktop && clock >= nextDesktopCheck {
            nextDesktopCheck = clock + 300   // olha a Mesa a cada 5 minutos
            checkDesktop()
        }
    }

    func checkDesktop() {
        guard !busyWithDesktop, !focusing, clock >= snoozeUntil else { return }
        guard ![PetState.sleep, .dragged, .fall].contains(state) else { return }
        guard let n = try? organizer.looseFiles().count, n >= messyThreshold else { return }
        pendingCount = n
        organizeAfterWalk = !askBeforeOrganizing
        enter(.goCenter)
    }

    /// Pedido pelo menu: vai para o meio da tela e já arruma.
    func organizeNow() {
        guard !busyWithDesktop else { return }
        organizeAfterWalk = true
        enter(.goCenter)
    }

    func ask() {
        enter(.asking)
        let n = (try? organizer.looseFiles().count) ?? pendingCount
        bubble.show("Au! Sua Mesa tem \(n) arquivos soltos 🐾\nPosso guardar nas pastinhas?",
                    buttons: [("Agora não", { [weak self] in self?.decline(quiet: false) }),
                              ("Pode arrumar!", { [weak self] in self?.beginOrganizing() })],
                    hideAfter: 45, now: clock)
    }

    func decline(quiet: Bool) {
        snoozeUntil = clock + 3600   // só pergunta de novo daqui a 1 hora
        if quiet { bubble.hide() } else { bubble.show("Tá bom! Depois eu pergunto de novo 😊", hideAfter: 2.5, now: clock) }
        enter(.idle)
    }

    func beginOrganizing() {
        do {
            let n = try organizer.start()
            if n == 0 {
                bubble.show("Sua Mesa já tá arrumadinha! ✨", hideAfter: 3, now: clock)
                enter(.sit)
                return
            }
            organizing = true
            nextOrganizeStep = clock + 0.4
            enter(.organizing)
            bubble.show("Arrumando a Mesa… 0/\(n) 🧹", now: clock)
        } catch {
            enter(.sit)
            bubble.show("Não consegui abrir sua Mesa 😢\nLibere o acesso em Ajustes do Sistema → Privacidade e Segurança → Arquivos e Pastas.",
                        buttons: [("OK", {}),
                                  ("Abrir Ajustes", {
                                      if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                                          NSWorkspace.shared.open(u)
                                      }
                                  })],
                        hideAfter: 30, now: clock)
        }
    }

    func finishOrganizing() {
        organizing = false
        let failed = organizer.failed
        let moved = organizer.finish()
        if state == .organizing { enter(.sit) }
        heartTime = 1.3
        var msg = moved > 0 ? "Pronto! Guardei \(moved) arquivos nas pastinhas ✨" : "Não consegui mexer nos arquivos 😢"
        if failed > 0 && moved > 0 { msg += "\n(\(failed) eu não consegui mover)" }
        if moved > 0 { msg += "\nSe não gostar: menu 🐾 → Desfazer." }
        bubble.show(msg, hideAfter: 5, now: clock)
    }

    func undoOrganize() {
        guard !organizing else { return }
        if let n = organizer.undo() {
            bubble.show("Desfeito! Devolvi \(n) arquivos pra Mesa 🐶", hideAfter: 3.5, now: clock)
        } else {
            bubble.show("Não tem nada pra desfazer 🐾", hideAfter: 2.5, now: clock)
        }
    }

    func pickOrganizeTarget() {
        let vf = currentScreen().visibleFrame
        let left = vf.minX + vf.width * 0.22
        let right = vf.maxX - vf.width * 0.22 - width
        targetX = (pos.x + width / 2 < vf.midX) ? CGFloat.random(in: (right - 80)...right)
                                                  : CGFloat.random(in: left...(left + 80))
        facingLeft = targetX < pos.x
    }

    // MARK: menu

    func callHere() {
        chaseUntil = clock + 10
        lastMouseMove = clock
        if state == .sleep { enter(.stretch) } else { enter(.chase) }
    }

    func sleepNow() { chaseUntil = 0; followMouse = false; enter(.sleep) }
    func wakeUp() { if state == .sleep { enter(.stretch) } }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let settings = ZaraSettings.shared
    let preferences = PreferencesWindowController()
    var pet: Pet!
    var statusItem: NSStatusItem!
    var followItem: NSMenuItem!
    var focusItem: NSMenuItem!
    var skipItem: NSMenuItem!
    var stopItem: NSMenuItem!
    var todayItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let sheet = loadSheet() else {
            let a = NSAlert()
            a.messageText = "Não encontrei o sprite sheet da Zara"
            a.informativeText = "Coloque zara_spritesheet.png e zara_spritesheet.json junto do app."
            a.runModal()
            NSApp.terminate(nil)
            return
        }
        pet = Pet(sheet: sheet, settings: settings)
        buildMenu()
        pet.onStatusText = { [weak self] text in self?.statusItem.button?.title = text }
    }

    func loadSheet() -> SpriteSheet? {
        var dirs: [URL] = []
        if let r = Bundle.main.resourceURL { dirs.append(r) }
        dirs.append(Bundle.main.bundleURL.deletingLastPathComponent())
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        dirs.append(cwd)
        dirs.append(cwd.appendingPathComponent("assets"))
        for d in dirs { if let s = SpriteSheet(directory: d) { return s } }
        return nil
    }

    func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "🐾"
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self

        func add(_ title: String, _ sel: Selector?, _ key: String = "") -> NSMenuItem {
            let it = NSMenuItem(title: title, action: sel, keyEquivalent: key)
            it.target = self
            menu.addItem(it)
            return it
        }
        _ = add("Chamar a Zara", #selector(callZara))
        followItem = add("Seguir o mouse sempre", #selector(toggleFollow))
        menu.addItem(.separator())
        _ = add("Dormir", #selector(sleepZara))
        _ = add("Acordar", #selector(wakeZara))
        _ = add("Brincar", #selector(playZara))
        menu.addItem(.separator())

        todayItem = add("Pomodoro", nil)
        todayItem.isEnabled = false
        focusItem = add("Começar foco", #selector(startFocus))
        skipItem = add("Pular para a próxima etapa", #selector(skipStep))
        stopItem = add("Parar Pomodoro", #selector(stopPomodoro))
        menu.addItem(.separator())

        _ = add("Arrumar a Mesa agora", #selector(organizeNow))
        _ = add("Desfazer última arrumação", #selector(undoOrganize))
        menu.addItem(.separator())
        _ = add("Preferências…", #selector(openPreferences), ",")
        _ = add("Sair", #selector(quit), "q")
        statusItem.menu = menu
    }

    /// Atualiza marcas e textos do menu sempre que ele abre.
    func menuNeedsUpdate(_ menu: NSMenu) {
        settings.refreshToday()
        followItem.state = settings.followMouse ? .on : .off
        let running = pet.pomodoro.isRunning
        let n = settings.focusToday
        todayItem.title = n == 1 ? "Pomodoro · 1 foco hoje" : "Pomodoro · \(n) focos hoje"
        focusItem.title = "Começar foco (\(settings.focusMinutes) min)"
        focusItem.isEnabled = !pet.pomodoro.isFocus
        skipItem.isEnabled = running
        stopItem.isEnabled = running
    }

    @objc func callZara() { pet.callHere() }
    @objc func toggleFollow() {
        settings.followMouse.toggle()
        if settings.followMouse { pet.callHere() }
    }
    @objc func sleepZara() { pet.sleepNow() }
    @objc func wakeZara() { pet.wakeUp() }
    @objc func playZara() { pet.heartTime = 1.3; pet.enter(.play) }
    @objc func startFocus() { pet.startFocus() }
    @objc func skipStep() { pet.skipPomodoroStep() }
    @objc func stopPomodoro() { pet.stopPomodoro() }
    @objc func organizeNow() { pet.organizeNow() }
    @objc func undoOrganize() { pet.undoOrganize() }
    @objc func openPreferences() { preferences.show(settings: settings) }
    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // sem ícone no Dock
app.run()
