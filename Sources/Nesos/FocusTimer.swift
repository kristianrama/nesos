import AppKit
import SwiftUI

/// Timer e pomodoro come "attività dal vivo" nel notch.
/// Pomodoro: focus → pausa breve → … → ogni 4 focus una pausa lunga.
/// Durate modificabili con:
///   defaults write com.kristianrama.nesos focusMinutes -int 25
///   defaults write com.kristianrama.nesos shortBreakMinutes -int 5
///   defaults write com.kristianrama.nesos longBreakMinutes -int 15
@MainActor
final class FocusTimer: ObservableObject {
    enum Phase: String {
        case focus = "Focus"
        case shortBreak = "Pausa"
        case longBreak = "Pausa lunga"
        case timer = "Timer"

        var color: Color {
            switch self {
            case .focus: return Color(red: 1.0, green: 0.42, blue: 0.32)
            case .shortBreak, .longBreak: return Color(red: 0.35, green: 0.85, blue: 0.5)
            case .timer: return Color(red: 0.4, green: 0.7, blue: 1.0)
            }
        }

        var symbol: String {
            switch self {
            case .focus: return "brain.head.profile"
            case .shortBreak, .longBreak: return "cup.and.saucer.fill"
            case .timer: return "timer"
            }
        }
    }

    @Published private(set) var phase: Phase?
    @Published private(set) var endDate: Date?
    @Published private(set) var pausedRemaining: TimeInterval?
    @Published private(set) var total: TimeInterval = 0
    @Published private(set) var completedFocus = 0
    /// Messaggio di fine fase, mostrato per qualche secondo nel notch.
    @Published private(set) var alert: String?

    private var isPomodoro = false
    private var ticker: Timer?
    private var alertTask: Task<Void, Never>?

    var isActive: Bool { phase != nil }
    var isPaused: Bool { pausedRemaining != nil }
    var isPomodoroRunning: Bool { isActive && isPomodoro }

    private func minutes(_ key: String, _ fallback: Int) -> TimeInterval {
        let v = UserDefaults.standard.integer(forKey: key)
        return TimeInterval((v > 0 ? v : fallback) * 60)
    }

    func remaining(at now: Date) -> TimeInterval {
        if let p = pausedRemaining { return p }
        guard let end = endDate else { return 0 }
        return max(0, end.timeIntervalSince(now))
    }

    func progress(at now: Date) -> Double {
        total > 0 ? 1 - remaining(at: now) / total : 0
    }

    // MARK: Comandi

    func startPomodoro() {
        isPomodoro = true
        completedFocus = 0
        begin(.focus, minutes("focusMinutes", 25))
        Log.write("pomodoro avviato")
    }

    func startTimer(minutes m: Int) {
        isPomodoro = false
        begin(.timer, TimeInterval(m * 60))
        Log.write("timer avviato: \(m) min")
    }

    func togglePause() {
        guard isActive else { return }
        if let p = pausedRemaining {
            endDate = Date().addingTimeInterval(p)
            pausedRemaining = nil
        } else {
            pausedRemaining = remaining(at: Date())
        }
    }

    func stop() {
        phase = nil
        endDate = nil
        pausedRemaining = nil
        ticker?.invalidate()
        ticker = nil
    }

    // MARK: Interno

    private func begin(_ p: Phase, _ seconds: TimeInterval) {
        phase = p
        total = seconds
        endDate = Date().addingTimeInterval(seconds)
        pausedRemaining = nil
        if ticker == nil {
            let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.check() }
            }
            RunLoop.main.add(t, forMode: .common)
            ticker = t
        }
    }

    private func check() {
        guard let end = endDate, pausedRemaining == nil, Date() >= end, let p = phase else { return }
        NSSound(named: "Glass")?.play()
        switch p {
        case .focus:
            completedFocus += 1
            if completedFocus % 4 == 0 {
                let m = minutes("longBreakMinutes", 15)
                flash("Pausa lunga: \(Int(m / 60)) minuti")
                begin(.longBreak, m)
            } else {
                let m = minutes("shortBreakMinutes", 5)
                flash("Pausa: \(Int(m / 60)) minuti")
                begin(.shortBreak, m)
            }
        case .shortBreak, .longBreak:
            let m = minutes("focusMinutes", 25)
            flash("Si riparte: \(Int(m / 60)) minuti di focus")
            begin(.focus, m)
        case .timer:
            flash("Timer finito")
            stop()
        }
    }

    private func flash(_ text: String) {
        alert = text
        alertTask?.cancel()
        alertTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.alert = nil
        }
    }
}

/// "02:15" o "1:02:15"
func countdownString(_ seconds: TimeInterval) -> String {
    let s = max(0, Int(seconds.rounded(.up)))
    let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
}
