// Pomodoro da Zara: só a lógica do tempo (focos, pausas e ciclos).
// O comportamento da Zara reage aos eventos que o tick() devolve.

import Foundation

final class Pomodoro {
    enum Phase: Equatable { case off, focus, shortBreak, longBreak, waiting }
    enum Event: Equatable { case focusEnded(longBreak: Bool), breakEnded, waitExpired }

    /// Quanto tempo a Zara espera você voltar a focar depois da pausa.
    static let waitSeconds: TimeInterval = 120

    private(set) var phase: Phase = .off
    private(set) var endsAt: Date?
    private(set) var cyclesDone = 0
    let settings: ZaraSettings

    init(settings: ZaraSettings) { self.settings = settings }

    var isRunning: Bool { phase != .off }
    var isFocus: Bool { phase == .focus }
    var isBreak: Bool { phase == .shortBreak || phase == .longBreak }

    func remaining(now: Date = Date()) -> TimeInterval {
        guard let end = endsAt else { return 0 }
        return max(0, end.timeIntervalSince(now))
    }

    func startFocus(now: Date = Date()) {
        phase = .focus
        endsAt = now.addingTimeInterval(Double(max(1, settings.focusMinutes)) * 60)
    }

    func stop() {
        phase = .off
        endsAt = nil
        cyclesDone = 0
    }

    /// Avança o relógio. Devolve o que acabou de acontecer, se algo aconteceu.
    func tick(now: Date = Date()) -> Event? {
        guard let end = endsAt, now >= end else { return nil }
        switch phase {
        case .focus:
            cyclesDone += 1
            settings.addFocusToday(now: now)
            let long = cyclesDone % max(1, settings.cyclesBeforeLong) == 0
            phase = long ? .longBreak : .shortBreak
            let minutes = long ? settings.longBreakMinutes : settings.shortBreakMinutes
            endsAt = now.addingTimeInterval(Double(max(1, minutes)) * 60)
            return .focusEnded(longBreak: long)
        case .shortBreak, .longBreak:
            phase = .waiting
            endsAt = now.addingTimeInterval(Pomodoro.waitSeconds)
            return .breakEnded
        case .waiting:
            stop()
            return .waitExpired
        case .off:
            endsAt = nil
            return nil
        }
    }

    /// Pula direto para o fim da etapa atual.
    func skip(now: Date = Date()) -> Event? {
        guard phase != .off else { return nil }
        endsAt = now
        return tick(now: now)
    }

    /// "24:59" durante o foco ou a pausa; nil fora deles.
    func clockText(now: Date = Date()) -> String? {
        guard isFocus || isBreak else { return nil }
        let r = Int(remaining(now: now).rounded(.up))
        return String(format: "%02d:%02d", r / 60, r % 60)
    }
}
