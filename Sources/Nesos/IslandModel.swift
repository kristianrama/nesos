import AppKit
import SwiftUI
import Combine

@MainActor
final class IslandModel: ObservableObject {
    enum Mode: Hashable { case idle, music, charging, event, device, timer, timerAlert, hud, expanded }

    static let wing: CGFloat = 58                       // larghezza delle "ali" in modalità compatta
    /// Larghezza dell'isola espansa: Impostazioni › Generale.
    var expandedSize: CGSize { CGSize(width: CGFloat(Prefs.double("expandedWidth", 680)), height: 212) }

    @Published var notchSize = CGSize(width: 185, height: 32)
    @Published var hasNotch = true
    @Published private(set) var isHovering = false
    @Published private(set) var chargingFlash = false

    let nowPlaying = NowPlayingService()
    let battery = BatteryService()
    let weather = WeatherService()
    let calendar = CalendarService()
    let audio = AudioDeviceWatcher()
    let hover = HoverState()
    let proximity = ProximityScanner()
    let timer = FocusTimer()
    let hud = HUDController()

    private var cancellables = Set<AnyCancellable>()
    private var flashTask: Task<Void, Never>?

    init() {
        nowPlaying.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        battery.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        weather.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        calendar.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        audio.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        timer.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        proximity.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        hud.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        // un'impostazione cambiata ridisegna subito l'isola
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        proximity.onDetect = { [weak self] info in
            guard let self, !self.isHovering else { return }
            self.audio.present(info)
        }
        battery.onPlugChange = { [weak self] plugged in
            if plugged { self?.flashCharging() }
        }
    }

    var mode: Mode {
        if isHovering { return .expanded }
        if hud.current != nil { return .hud }
        if audio.banner != nil { return .device }
        if timer.alert != nil { return .timerAlert }
        if chargingFlash { return .charging }
        let musicPlaying = nowPlaying.track?.isPlaying == true
        // durante lo studio il timer ha la precedenza (disattivabile in Impostazioni › Timer)
        if timer.isActive && (Prefs.bool("timerPriority", true) || !musicPlaying) { return .timer }
        if musicPlaying { return .music }
        if timer.isActive { return .timer }
        if calendar.imminent != nil && Prefs.bool("eventReminders", true) { return .event }
        return .idle
    }

    /// Le "orecchie" concave che raccordano l'isola alla barra dei menu.
    var ear: CGFloat { mode == .idle ? 0 : 9 }

    var bottomRadius: CGFloat {
        switch mode {
        case .idle: return 9
        case .music, .charging, .event, .timer: return 13
        case .device: return 26
        case .timerAlert: return 22
        case .hud: return 24
        case .expanded: return 30
        }
    }

    var size: CGSize {
        switch mode {
        case .idle:
            return notchSize
        case .music, .charging, .event, .timer:
            return CGSize(width: notchSize.width + 2 * Self.wing, height: notchSize.height)
        case .device:
            return CGSize(width: 440, height: notchSize.height + 74)
        case .timerAlert:
            return CGSize(width: 380, height: notchSize.height + 46)
        case .hud:
            return CGSize(width: notchSize.width + 124, height: notchSize.height + 50)
        case .expanded:
            return expandedSize
        }
    }

    /// Rettangolo (coordinate schermo, origine in basso a sinistra) che attiva l'hover.
    func hitRect(in screen: NSRect) -> NSRect {
        var s = size
        if mode != .expanded { s.width += 16; s.height += 6 }
        return NSRect(x: screen.midX - s.width / 2, y: screen.maxY - s.height,
                      width: s.width, height: s.height)
    }

    func setHover(_ value: Bool) {
        isHovering = value
        // leggero "tic" sul trackpad all'apertura (si sente solo con il dito appoggiato)
        if value { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
    }

    func flashCharging() {
        flashTask?.cancel()
        chargingFlash = true
        flashTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.chargingFlash = false
        }
    }
}
