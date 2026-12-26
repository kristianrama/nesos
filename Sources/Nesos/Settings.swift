import AppKit
import SwiftUI
import CoreLocation

/// Lettura delle preferenze con valore predefinito (UserDefaults di Nesos).
enum Prefs {
    static func bool(_ key: String, _ fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
    }
    static func double(_ key: String, _ fallback: Double) -> Double {
        UserDefaults.standard.object(forKey: key) as? Double ?? fallback
    }
    static func int(_ key: String, _ fallback: Int) -> Int {
        UserDefaults.standard.object(forKey: key) as? Int ?? fallback
    }
}

/// Stato della finestra Impostazioni. Niente @State/@AppStorage: con i Command Line Tools
/// di macOS 27 alcune property wrapper sono macro che non compilano. Qui tutto è @Published
/// e ogni modifica finisce in UserDefaults (didSet).
@MainActor
final class SettingsStore: ObservableObject {
    enum Section: String, CaseIterable, Identifiable {
        case general, music, timer, airpods, hud, weather
        var id: Self { self }

        var title: String {
            switch self {
            case .general: return "Generale"
            case .music: return "Musica"
            case .timer: return "Timer e pomodoro"
            case .airpods: return "AirPods"
            case .hud: return "HUD"
            case .weather: return "Meteo e calendario"
            }
        }

        var symbol: String {
            switch self {
            case .general: return "gearshape.fill"
            case .music: return "music.note"
            case .timer: return "timer"
            case .airpods: return "airpodspro"
            case .hud: return "speaker.wave.2.fill"
            case .weather: return "cloud.sun.fill"
            }
        }

        var color: Color {
            switch self {
            case .general: return .gray
            case .music: return .pink
            case .timer: return Color(red: 1.0, green: 0.42, blue: 0.32)
            case .airpods: return .blue
            case .hud: return .orange
            case .weather: return .teal
            }
        }
    }

    weak var model: IslandModel?
    var onStatusItemChange: ((Bool) -> Void)?

    @Published var section: Section? = .general

    // Generale
    @Published var launchAtLogin = LoginItem.isEnabled {
        didSet { if launchAtLogin != LoginItem.isEnabled { LoginItem.toggle() } }
    }
    @Published var statusItem = Prefs.bool("statusItem", true) {
        didSet { save(statusItem, "statusItem"); onStatusItemChange?(statusItem) }
    }
    @Published var expandedWidth = Prefs.double("expandedWidth", 680) { didSet { save(expandedWidth, "expandedWidth") } }
    @Published var hoverDelay = Prefs.double("hoverDelay", 0.12) { didSet { save(hoverDelay, "hoverDelay") } }
    @Published var autoUpdate = Prefs.bool("autoUpdate", true) { didSet { save(autoUpdate, "autoUpdate") } }
    // Vetro dell'isola espansa
    @Published var glassStyle = Prefs.int("glassStyle", 0) { didSet { save(glassStyle, "glassStyle") } }
    @Published var glassOpacity = Prefs.double("glassOpacity", 0.6) { didSet { save(glassOpacity, "glassOpacity") } }
    @Published var glassTint = Prefs.double("glassTint", 0.22) { didSet { save(glassTint, "glassTint") } }

    // Musica
    @Published var srcMusic = Prefs.bool("src.music", true) { didSet { save(srcMusic, "src.music") } }
    @Published var srcSpotify = Prefs.bool("src.spotify", true) { didSet { save(srcSpotify, "src.spotify") } }
    @Published var browserMedia = Prefs.bool("browserMedia", true) { didSet { save(browserMedia, "browserMedia") } }
    @Published var accentFromArtwork = Prefs.bool("accentFromArtwork", true) { didSet { save(accentFromArtwork, "accentFromArtwork") } }

    // Timer
    @Published var focusMinutes = Prefs.int("focusMinutes", 25) { didSet { save(focusMinutes, "focusMinutes") } }
    @Published var shortBreakMinutes = Prefs.int("shortBreakMinutes", 5) { didSet { save(shortBreakMinutes, "shortBreakMinutes") } }
    @Published var longBreakMinutes = Prefs.int("longBreakMinutes", 15) { didSet { save(longBreakMinutes, "longBreakMinutes") } }
    @Published var timerPriority = Prefs.bool("timerPriority", true) { didSet { save(timerPriority, "timerPriority") } }

    // AirPods
    @Published var caseDetection = Prefs.bool("caseDetection", true) {
        didSet { model?.proximity.setEnabled(caseDetection) }
    }
    @Published var caseDistance = Prefs.int("caseDistance", -52) { didSet { save(caseDistance, "caseDistance") } }
    @Published var connectAnimation = Prefs.bool("connectAnimation", true) { didSet { save(connectAnimation, "connectAnimation") } }

    // HUD
    @Published var hudEnabled = Prefs.bool("hudEnabled", false) {
        didSet { model?.hud.setEnabled(hudEnabled) }
    }
    @Published var hudDuration = Prefs.double("hudDuration", 1.5) { didSet { save(hudDuration, "hudDuration") } }

    // Meteo e calendario
    @Published var weatherFixed = UserDefaults.standard.object(forKey: "weatherLat") != nil {
        didSet {
            if weatherFixed {
                applyCity()
            } else {
                UserDefaults.standard.removeObject(forKey: "weatherLat")
                UserDefaults.standard.removeObject(forKey: "weatherLon")
                cityStatus = ""
                model?.weather.reconfigure()
            }
        }
    }
    @Published var city = UserDefaults.standard.string(forKey: "weatherPlace") ?? ""
    @Published private(set) var cityStatus = ""
    @Published var eventReminders = Prefs.bool("eventReminders", true) { didSet { save(eventReminders, "eventReminders") } }

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }

    /// Trova le coordinate della città (geocoding Apple) e le usa per il meteo.
    func applyCity() {
        let name = city.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { cityStatus = "Scrivi una città"; return }
        cityStatus = "Cerco \(name)…"
        Task {
            let marks = try? await CLGeocoder().geocodeAddressString(name)
            guard let mark = marks?.first, let loc = mark.location else {
                cityStatus = "Città non trovata"
                return
            }
            let d = UserDefaults.standard
            d.set((loc.coordinate.latitude * 100).rounded() / 100, forKey: "weatherLat")
            d.set((loc.coordinate.longitude * 100).rounded() / 100, forKey: "weatherLon")
            d.set(mark.locality ?? name, forKey: "weatherPlace")
            city = mark.locality ?? name
            cityStatus = "Meteo di \(city)"
            model?.weather.reconfigure()
        }
    }
}

// MARK: - Vista

struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var hud: HUDController
    @ObservedObject var updater: Updater

    var body: some View {
        NavigationSplitView {
            List(SettingsStore.Section.allCases, selection: $store.section) { s in
                Label {
                    Text(s.title)
                } icon: {
                    Image(systemName: s.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(s.color))
                }
                .padding(.vertical, 2)
            }
            .navigationSplitViewColumnWidth(220)
        } detail: {
            Form { pane }
                .formStyle(.grouped)
                .navigationTitle((store.section ?? .general).title)
        }
        .frame(minWidth: 760, minHeight: 520)
    }

    @ViewBuilder private var pane: some View {
        switch store.section ?? .general {
        case .general: general
        case .music: music
        case .timer: timer
        case .airpods: airpods
        case .hud: hudPane
        case .weather: weather
        }
    }

    private var general: some View {
        Group {
            Section {
                Toggle("Avvia al login", isOn: $store.launchAtLogin)
                Toggle("Icona nella barra dei menu", isOn: $store.statusItem)
            }
            Section("Isola") {
                VStack(alignment: .leading) {
                    HStack {
                        Text("Larghezza isola espansa")
                        Spacer()
                        Text("\(Int(store.expandedWidth)) px").foregroundStyle(.secondary).monospacedDigit()
                    }
                    Slider(value: $store.expandedWidth, in: 600...760, step: 10)
                }
                Picker("Apertura al passaggio del mouse", selection: $store.hoverDelay) {
                    Text("Subito").tag(0.0)
                    Text("Breve").tag(0.12)
                    Text("Lenta").tag(0.35)
                }
                .pickerStyle(.segmented)
            }
            Section {
                Picker("Tipo di vetro", selection: $store.glassStyle) {
                    Text("Liquid Glass chiaro").tag(0)
                    Text("Liquid Glass").tag(1)
                    Text("Materiale HUD").tag(2)
                    Text("Schermo intero").tag(3)
                }
                VStack(alignment: .leading) {
                    HStack {
                        Text("Trasparenza")
                        Spacer()
                        Text("\(Int(store.glassOpacity * 100))%").foregroundStyle(.secondary).monospacedDigit()
                    }
                    Slider(value: $store.glassOpacity, in: 0.1...1, step: 0.05)
                }
                VStack(alignment: .leading) {
                    HStack {
                        Text("Arancione Golden Gate sul fondo")
                        Spacer()
                        Text("\(Int(store.glassTint * 100))%").foregroundStyle(.secondary).monospacedDigit()
                    }
                    Slider(value: $store.glassTint, in: 0...0.5, step: 0.02)
                }
            } header: {
                Text("Vetro")
            } footer: {
                Text("Da chiusa l'isola resta nera; il vetro compare quando si apre. Le modifiche si vedono alla prossima apertura.")
            }
            Section {
                Toggle("Controlla gli aggiornamenti automaticamente", isOn: $store.autoUpdate)
                HStack {
                    Text("Versione \(updater.currentVersion)")
                    Spacer()
                    if !updater.status.isEmpty {
                        Text(updater.status).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Button("Controlla ora") { updater.check(interactive: true) }
                        .disabled(updater.busy)
                }
            } header: {
                Text("Aggiornamenti")
            } footer: {
                Text("Nesos guarda le release di \(updater.repo) su GitHub e chiede sempre prima di installare.")
            }
        }
    }

    private var music: some View {
        Group {
            Section("Sorgenti") {
                Toggle("Musica", isOn: $store.srcMusic)
                Toggle("Spotify", isOn: $store.srcSpotify)
                Toggle("YouTube e SoundCloud nei browser", isOn: $store.browserMedia)
            }
            Section {
                Toggle("Colore dalla copertina", isOn: $store.accentFromArtwork)
            } footer: {
                Text("Per i browser attiva una volta \"Consenti JavaScript dagli Apple Event\": Safari › Sviluppo, Chrome/Brave/Edge › Visualizza › Sviluppatore.")
            }
        }
    }

    private var timer: some View {
        Group {
            Section("Durate") {
                Stepper("Focus: \(store.focusMinutes) min", value: $store.focusMinutes, in: 5...120, step: 5)
                Stepper("Pausa breve: \(store.shortBreakMinutes) min", value: $store.shortBreakMinutes, in: 1...30)
                Stepper("Pausa lunga (ogni 4): \(store.longBreakMinutes) min", value: $store.longBreakMinutes, in: 5...60, step: 5)
            }
            Section {
                Toggle("Il timer ha la precedenza sulla musica", isOn: $store.timerPriority)
            } footer: {
                Text("Nel notch chiuso mostra il conto alla rovescia anche mentre suona la musica.")
            }
        }
    }

    private var airpods: some View {
        Group {
            Section {
                Toggle("Animazione all'apertura della custodia", isOn: $store.caseDetection)
                Picker("Distanza", selection: $store.caseDistance) {
                    Text("30 cm").tag(-45)
                    Text("50 cm").tag(-52)
                    Text("1 m").tag(-60)
                }
                .pickerStyle(.segmented)
                .disabled(!store.caseDetection)
            } footer: {
                Text("Più vicina = meno probabilità che scatti per le AirPods di qualcun altro.")
            }
            Section {
                Toggle("Animazione alla connessione", isOn: $store.connectAnimation)
            }
        }
    }

    private var hudPane: some View {
        Group {
            Section {
                Toggle("Volume e luminosità nel notch", isOn: $store.hudEnabled)
                VStack(alignment: .leading) {
                    HStack {
                        Text("Resta visibile")
                        Spacer()
                        Text(String(format: "%.1f s", store.hudDuration)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Slider(value: $store.hudDuration, in: 0.8...3, step: 0.1)
                }
                .disabled(!store.hudEnabled)
            } footer: {
                Text("Sostituisce il riquadro di sistema per i tasti F1/F2, F10, F11/F12. Serve il permesso Accessibilità.")
            }
            if store.hudEnabled && !hud.trusted {
                Section {
                    HStack {
                        Label("Manca il permesso Accessibilità", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Apri Impostazioni di Sistema") { hud.openAccessibilitySettings() }
                    }
                }
            }
        }
    }

    private var weather: some View {
        Group {
            Section("Posizione per il meteo") {
                Picker("Posizione", selection: $store.weatherFixed) {
                    Text("Automatica").tag(false)
                    Text("Città fissa").tag(true)
                }
                .pickerStyle(.segmented)
                if store.weatherFixed {
                    HStack {
                        TextField("Città", text: $store.city)
                            .onSubmit { store.applyCity() }
                        Button("Applica") { store.applyCity() }
                    }
                    if !store.cityStatus.isEmpty {
                        Text(store.cityStatus).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Toggle("Promemoria eventi nel notch", isOn: $store.eventReminders)
            } footer: {
                Text("Conto alla rovescia nel notch 10 minuti prima di un evento.")
            }
        }
    }
}

// MARK: - Finestra

@MainActor
final class SettingsWindowController {
    let store: SettingsStore
    private let hud: HUDController
    private let updater: Updater
    private var window: NSWindow?

    init(store: SettingsStore, hud: HUDController, updater: Updater) {
        self.store = store
        self.hud = hud
        self.updater = updater
    }

    func show(section: SettingsStore.Section? = nil) {
        if let section { store.section = section }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 540),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Impostazioni di Nesos"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(store: store, hud: hud, updater: updater))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
