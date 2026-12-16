// Configurações da Zara: uma única fonte da verdade, salva no UserDefaults
// e observada tanto pela janela de Preferências (SwiftUI) quanto pela Zara.

import Foundation
import Combine
import ServiceManagement

final class ZaraSettings: ObservableObject {
    static let shared = ZaraSettings()
    private let defaults: UserDefaults

    // Geral
    @Published var scale: Double { didSet { defaults.set(scale, forKey: "scale") } }
    @Published var speed: Double { didSet { defaults.set(speed, forKey: "speed") } }
    @Published var chaseCursor: Bool { didSet { defaults.set(chaseCursor, forKey: "chaseCursor") } }
    @Published var followMouse: Bool { didSet { defaults.set(followMouse, forKey: "followMouse") } }
    @Published var multiMonitor: Bool { didSet { defaults.set(multiMonitor, forKey: "multiMonitor") } }
    @Published var launchAtLogin: Bool { didSet { if launchAtLogin != oldValue { LoginItem.set(launchAtLogin) } } }

    // Mesa
    @Published var autoCheckDesktop: Bool { didSet { defaults.set(autoCheckDesktop, forKey: "autoCheckDesktop") } }
    @Published var askBeforeOrganizing: Bool { didSet { defaults.set(askBeforeOrganizing, forKey: "askBeforeOrganizing") } }
    @Published var messyThreshold: Int { didSet { defaults.set(messyThreshold, forKey: "messyThreshold") } }

    // Pomodoro
    @Published var focusMinutes: Int { didSet { defaults.set(focusMinutes, forKey: "focusMinutes") } }
    @Published var shortBreakMinutes: Int { didSet { defaults.set(shortBreakMinutes, forKey: "shortBreakMinutes") } }
    @Published var longBreakMinutes: Int { didSet { defaults.set(longBreakMinutes, forKey: "longBreakMinutes") } }
    @Published var cyclesBeforeLong: Int { didSet { defaults.set(cyclesBeforeLong, forKey: "cyclesBeforeLong") } }
    @Published var pomodoroSound: Bool { didSet { defaults.set(pomodoroSound, forKey: "pomodoroSound") } }
    @Published private(set) var focusToday: Int { didSet { defaults.set(focusToday, forKey: "focusToday") } }
    private var focusDay: String { didSet { defaults.set(focusDay, forKey: "focusDay") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let d = defaults
        scale = ZaraSettings.double(d, "scale", 3)
        speed = ZaraSettings.double(d, "speed", 1)
        chaseCursor = ZaraSettings.bool(d, "chaseCursor", true)
        followMouse = ZaraSettings.bool(d, "followMouse", false)
        multiMonitor = ZaraSettings.bool(d, "multiMonitor", true)
        launchAtLogin = LoginItem.isEnabled
        autoCheckDesktop = ZaraSettings.bool(d, "autoCheckDesktop", true)
        askBeforeOrganizing = ZaraSettings.bool(d, "askBeforeOrganizing", true)
        messyThreshold = ZaraSettings.int(d, "messyThreshold", 10)
        focusMinutes = ZaraSettings.int(d, "focusMinutes", 25)
        shortBreakMinutes = ZaraSettings.int(d, "shortBreakMinutes", 5)
        longBreakMinutes = ZaraSettings.int(d, "longBreakMinutes", 15)
        cyclesBeforeLong = ZaraSettings.int(d, "cyclesBeforeLong", 4)
        pomodoroSound = ZaraSettings.bool(d, "pomodoroSound", true)
        focusToday = d.integer(forKey: "focusToday")
        focusDay = d.string(forKey: "focusDay") ?? ""
        refreshToday()
    }

    /// Focos concluídos hoje (zera sozinho quando o dia muda).
    func refreshToday(now: Date = Date()) {
        let today = ZaraSettings.dayKey(now)
        if focusDay != today { focusDay = today; focusToday = 0 }
    }

    func addFocusToday(now: Date = Date()) {
        refreshToday(now: now)
        focusToday += 1
    }

    static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private static func double(_ d: UserDefaults, _ key: String, _ fallback: Double) -> Double {
        d.object(forKey: key) == nil ? fallback : d.double(forKey: key)
    }
    private static func bool(_ d: UserDefaults, _ key: String, _ fallback: Bool) -> Bool {
        d.object(forKey: key) == nil ? fallback : d.bool(forKey: key)
    }
    private static func int(_ d: UserDefaults, _ key: String, _ fallback: Int) -> Int {
        d.object(forKey: key) == nil ? fallback : d.integer(forKey: key)
    }
}

/// Abrir a Zara junto com o Mac (macOS 13 ou mais novo).
enum LoginItem {
    static var isAvailable: Bool {
        if #available(macOS 13.0, *) { return true }
        return false
    }

    static var isEnabled: Bool {
        if #available(macOS 13.0, *) { return SMAppService.mainApp.status == .enabled }
        return false
    }

    static func set(_ enabled: Bool) {
        guard #available(macOS 13.0, *) else { return }
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Zara: não consegui mudar a abertura automática: \(error.localizedDescription)")
        }
    }
}
