// Zara arruma a Mesa: separa os arquivos soltos em pastas por tipo
// e guarda um registro para poder desfazer.

import AppKit

struct MoveRecord: Codable {
    let from: String
    let to: String
}

struct OrganizeLog: Codable {
    let date: Date
    let moves: [MoveRecord]
    let createdFolders: [String]
}

final class DesktopOrganizer {
    let fm = FileManager.default
    let desktop: URL
    let logURL: URL

    private var queue: [URL] = []
    private var moves: [MoveRecord] = []
    private var created: [String] = []
    private(set) var total = 0
    private(set) var failed = 0
    var done: Int { moves.count + failed }

    static let screenshots = "Capturas de Tela"
    static let others = "Outros"
    static let categories: [(String, Set<String>)] = [
        ("Imagens", ["jpg", "jpeg", "png", "gif", "heic", "heif", "webp", "bmp", "tiff", "tif", "svg",
                     "raw", "cr2", "nef", "dng", "psd", "ai", "fig", "sketch", "xd", "ico", "icns"]),
        ("Documentos", ["pdf", "doc", "docx", "txt", "rtf", "rtfd", "pages", "md", "odt", "epub", "tex"]),
        ("Planilhas", ["xls", "xlsx", "xlsm", "csv", "tsv", "numbers", "ods"]),
        ("Apresentações", ["ppt", "pptx", "key", "odp"]),
        ("Vídeos", ["mp4", "mov", "avi", "mkv", "m4v", "webm", "wmv", "flv"]),
        ("Áudios", ["mp3", "wav", "m4a", "aac", "flac", "ogg", "aiff", "aif", "opus"]),
        ("Compactados", ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz"]),
        ("Instaladores", ["dmg", "pkg", "mpkg", "iso"]),
        ("Código", ["swift", "py", "js", "ts", "tsx", "jsx", "html", "css", "scss", "json", "xml", "yml",
                    "yaml", "sh", "java", "kt", "c", "cpp", "h", "m", "rb", "go", "rs", "php", "sql", "ipynb"]),
    ]
    static let screenshotPrefixes = ["Captura de Tela", "Captura de tela", "Gravação de Tela",
                                     "Gravação da Tela", "Screenshot", "Screen Shot", "Screen Recording"]
    /// downloads em andamento e temporários: nunca mexer
    static let skipExtensions: Set<String> = ["crdownload", "download", "part", "partial", "tmp", "opdownload"]

    init() {
        desktop = fm.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Zara", isDirectory: true)
        try? fm.createDirectory(at: support, withIntermediateDirectories: true)
        logURL = support.appendingPathComponent("ultima_arrumacao.json")
    }

    /// Arquivos soltos na Mesa (só o nível de cima; pastas ficam onde estão).
    /// Lança erro se o app não tiver permissão para ler a Mesa.
    func looseFiles() throws -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .contentModificationDateKey]
        let items = try fm.contentsOfDirectory(at: desktop, includingPropertiesForKeys: keys,
                                               options: [.skipsHiddenFiles])
        let now = Date()
        return items.filter { u in
            guard let v = try? u.resourceValues(forKeys: Set(keys)) else { return false }
            if v.isSymbolicLink == true { return false }
            let ext = u.pathExtension.lowercased()
            if v.isDirectory == true {
                // pacotes tipo .pages/.key contam como arquivo; pastas e apps não
                guard v.isPackage == true, ext != "app" else { return false }
            }
            if Self.skipExtensions.contains(ext) { return false }
            // algo mexido no último minuto pode estar em uso
            if let m = v.contentModificationDate, now.timeIntervalSince(m) < 60 { return false }
            return true
        }
    }

    func category(for u: URL) -> String {
        let name = u.lastPathComponent
        if Self.screenshotPrefixes.contains(where: { name.hasPrefix($0) }) { return Self.screenshots }
        let ext = u.pathExtension.lowercased()
        for (folder, exts) in Self.categories where exts.contains(ext) { return folder }
        return Self.others
    }

    /// Prepara a arrumação. Retorna quantos arquivos serão movidos.
    func start() throws -> Int {
        queue = try looseFiles().sorted { $0.lastPathComponent < $1.lastPathComponent }
        moves = []
        created = []
        failed = 0
        total = queue.count
        return total
    }

    /// Move um arquivo. Retorna false quando não sobrou nenhum.
    func step() -> Bool {
        guard !queue.isEmpty else { return false }
        let u = queue.removeFirst()
        let folder = desktop.appendingPathComponent(category(for: u), isDirectory: true)
        do {
            var isDir: ObjCBool = false
            if !fm.fileExists(atPath: folder.path, isDirectory: &isDir) {
                try fm.createDirectory(at: folder, withIntermediateDirectories: false)
                created.append(folder.path)
            } else if !isDir.boolValue {
                failed += 1
                return !queue.isEmpty
            }
            let dest = uniqueURL(in: folder, for: u.lastPathComponent)
            try fm.moveItem(at: u, to: dest)
            moves.append(MoveRecord(from: u.path, to: dest.path))
        } catch {
            failed += 1
        }
        return !queue.isEmpty
    }

    /// Salva o registro (para desfazer) e devolve quantos arquivos foram movidos.
    func finish() -> Int {
        if !moves.isEmpty {
            let log = OrganizeLog(date: Date(), moves: moves, createdFolders: created)
            if let data = try? JSONEncoder().encode(log) { try? data.write(to: logURL) }
        }
        let n = moves.count
        total = 0
        return n
    }

    func uniqueURL(in folder: URL, for name: String) -> URL {
        var dest = folder.appendingPathComponent(name)
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var i = 2
        while fm.fileExists(atPath: dest.path) {
            dest = folder.appendingPathComponent(ext.isEmpty ? "\(base) (\(i))" : "\(base) (\(i)).\(ext)")
            i += 1
        }
        return dest
    }

    /// Devolve os arquivos da última arrumação para a Mesa. Retorna nil se não houver o que desfazer.
    func undo() -> Int? {
        guard let data = try? Data(contentsOf: logURL),
              let log = try? JSONDecoder().decode(OrganizeLog.self, from: data) else { return nil }
        var n = 0
        for m in log.moves.reversed() {
            if fm.fileExists(atPath: m.to) && !fm.fileExists(atPath: m.from) {
                if (try? fm.moveItem(atPath: m.to, toPath: m.from)) != nil { n += 1 }
            }
        }
        // remove só as pastas que a própria Zara criou e que ficaram vazias
        for f in log.createdFolders {
            if let c = try? fm.contentsOfDirectory(atPath: f), c.allSatisfy({ $0.hasPrefix(".") }) {
                try? fm.removeItem(atPath: f)
            }
        }
        try? fm.removeItem(at: logURL)
        return n
    }
}

// MARK: - Balão de fala

final class ClosureTarget: NSObject {
    let fn: () -> Void
    init(_ fn: @escaping () -> Void) { self.fn = fn }
    @objc func fire() { fn() }
}

final class FirstMouseButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class BubbleView: NSView {
    var tailX: CGFloat = 60
    static let tail: CGFloat = 9
    override var isOpaque: Bool { false }
    override var isFlipped: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let t = BubbleView.tail
        let bg = NSColor(calibratedRed: 1.0, green: 0.976, blue: 0.93, alpha: 1)
        let line = NSColor(calibratedRed: 0.27, green: 0.17, blue: 0.11, alpha: 1)
        let body = NSRect(x: 1.5, y: t + 1.5, width: bounds.width - 3, height: bounds.height - t - 3)
        let p = NSBezierPath(roundedRect: body, xRadius: 10, yRadius: 10)
        p.lineWidth = 2
        bg.setFill(); p.fill()
        line.setStroke(); p.stroke()

        let a = NSPoint(x: tailX - 8, y: t + 2.5)
        let b = NSPoint(x: tailX + 6, y: t + 2.5)
        let tip = NSPoint(x: tailX - 4, y: 1)
        let tri = NSBezierPath()
        tri.move(to: a); tri.line(to: tip); tri.line(to: b); tri.close()
        bg.setFill(); tri.fill()
        let edges = NSBezierPath()
        edges.move(to: NSPoint(x: a.x, y: a.y - 0.5)); edges.line(to: tip); edges.line(to: NSPoint(x: b.x, y: b.y - 0.5))
        edges.lineWidth = 2
        line.setStroke(); edges.stroke()
    }
}

final class Bubble {
    let panel: PetPanel
    let view = BubbleView(frame: NSRect(x: 0, y: 0, width: 260, height: 80))
    let label = NSTextField(wrappingLabelWithString: "")
    var buttons: [NSButton] = []
    var targets: [ClosureTarget] = []
    var hideAt: Double?
    var isVisible: Bool { panel.isVisible }

    let width: CGFloat = 260
    let pad: CGFloat = 12

    init() {
        panel = PetPanel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 80),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = view
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = NSColor(calibratedRed: 0.27, green: 0.17, blue: 0.11, alpha: 1)
        label.isSelectable = false
        label.drawsBackground = false
        label.isBordered = false
        view.addSubview(label)
    }

    func show(_ text: String, buttons specs: [(String, () -> Void)] = [], hideAfter: Double? = nil, now: Double) {
        buttons.forEach { $0.removeFromSuperview() }
        buttons = []
        targets = []

        let textW = width - 2 * pad
        label.stringValue = text
        label.preferredMaxLayoutWidth = textW
        let lh = ceil(label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: textW, height: 1000)).height ?? 18)
        let btnH: CGFloat = specs.isEmpty ? 0 : 28
        let t = BubbleView.tail
        let h = t + pad + btnH + (specs.isEmpty ? 0 : 8) + lh + pad

        panel.setContentSize(NSSize(width: width, height: h))
        view.frame = NSRect(x: 0, y: 0, width: width, height: h)
        label.frame = NSRect(x: pad, y: t + pad + btnH + (specs.isEmpty ? 0 : 8), width: textW, height: lh)

        var x = width - pad
        for (title, fn) in specs.reversed() {
            let target = ClosureTarget { [weak self] in
                self?.hide()
                fn()
            }
            let b = FirstMouseButton(title: title, target: target, action: #selector(ClosureTarget.fire))
            b.bezelStyle = .rounded
            b.font = .systemFont(ofSize: 12, weight: .semibold)
            b.sizeToFit()
            let bw = max(b.frame.width, 70)
            x -= bw
            b.frame = NSRect(x: x, y: t + pad - 2, width: bw, height: btnH)
            x -= 6
            view.addSubview(b)
            buttons.append(b)
            targets.append(target)
        }
        if specs.count == 1 || specs.count == 2 {
            buttons.first?.keyEquivalent = "\r"   // o último botão (ação principal) fica destacado
        }
        hideAt = hideAfter.map { now + $0 }
        view.needsDisplay = true
        panel.orderFrontRegardless()
    }

    func hide() {
        hideAt = nil
        panel.orderOut(nil)
    }

    /// Posiciona o balão acima da cabeça da Zara (anchor em coordenadas de tela).
    func follow(anchor: NSPoint, screen: NSRect) {
        guard panel.isVisible else { return }
        let size = panel.frame.size
        var x = anchor.x - size.width / 2
        x = min(max(x, screen.minX + 4), screen.maxX - size.width - 4)
        var y = anchor.y
        y = min(y, screen.maxY - size.height - 4)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        let tx = min(max(anchor.x - x, 22), size.width - 22)
        if abs(tx - view.tailX) > 0.5 { view.tailX = tx; view.needsDisplay = true }
    }
}
