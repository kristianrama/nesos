import CoreBluetooth
import Foundation

/// Rileva l'apertura della custodia delle AirPods ascoltando il segnale Bluetooth LE di
/// "proximity pairing" che la custodia trasmette (lo stesso che usa l'iPhone per il suo popup).
///
/// Limiti, da sapere:
/// - il formato non è documentato da Apple: può cambiare con un aggiornamento;
/// - il segnale non dice di CHI sono le AirPods (quella parte è cifrata con chiavi iCloud):
///   filtriamo per vicinanza (segnale molto forte), ma accanto a qualcuno può scattare per le sue;
/// - serve il permesso Bluetooth.
/// Si attiva/disattiva dal click destro sull'isola.
@MainActor
final class ProximityScanner: NSObject, ObservableObject, CBCentralManagerDelegate {
    @Published private(set) var enabled: Bool
    var onDetect: ((HeadphonesInfo) -> Void)?

    private var central: CBCentralManager?
    private var lastSeenClose: Date?
    private var loggedFirstAd = false
    /// Soglia di vicinanza (Impostazioni › AirPods): -45 ≈ 30 cm, -52 ≈ 50 cm, -60 ≈ 1 m.
    private var rssiThreshold: Int { Prefs.int("caseDistance", -52) }
    /// Dopo quanto tempo senza segnale una nuova comparsa conta come "custodia aperta".
    private let absence: TimeInterval = 60

    override init() {
        enabled = UserDefaults.standard.object(forKey: "caseDetection") as? Bool ?? true
        super.init()
        if enabled { start() }
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        UserDefaults.standard.set(on, forKey: "caseDetection")
        if on {
            start()
        } else {
            central?.stopScan()
            central = nil
        }
        Log.write("rilevamento custodia AirPods: \(on ? "attivo" : "disattivo")")
    }

    private func start() {
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        } else if central?.state == .poweredOn {
            scan()
        }
    }

    private func scan() {
        central?.scanForPeripherals(withServices: nil,
                                    options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    // MARK: CBCentralManagerDelegate (coda principale)

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        MainActor.assumeIsolated {
            Log.write("Bluetooth: stato \(state.rawValue) (5 = acceso, 3 = permesso negato)")
            if state == .poweredOn && self.enabled { self.scan() }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data else { return }
        let b = [UInt8](data)
        // 4C 00 = Apple, 07 = proximity pairing
        guard b.count >= 10, b[0] == 0x4C, b[1] == 0x00, b[2] == 0x07 else { return }
        let rssi = RSSI.intValue
        MainActor.assumeIsolated { self.handle(b, rssi: rssi) }
    }

    // MARK: Decodifica

    private func handle(_ b: [UInt8], rssi: Int) {
        guard rssi != 127 else { return } // 127 = RSSI non disponibile
        if !loggedFirstAd {
            loggedFirstAd = true
            Log.write("Bluetooth: ricevuto il primo segnale AirPods (rssi \(rssi)): la scansione funziona")
        }
        guard rssi >= rssiThreshold else { return }

        let now = Date()
        defer { lastSeenClose = now }
        if let last = lastSeenClose, now.timeIntervalSince(last) < absence { return }

        let model = UInt16(b[5]) << 8 | UInt16(b[6])
        let status = b[7]
        let battery = b[8]
        let caseByte = b[9]

        // Se il bit "flip" è zero, l'auricolare sinistro è nel nibble alto.
        let flip = ((status >> 4) & 0x02) == 0
        let hi = Int(battery >> 4), lo = Int(battery & 0x0F)
        func pct(_ v: Int) -> Int? { v <= 10 ? v * 10 : nil } // 15 = sconosciuto

        let name = Self.modelName(model)
        var levels: [HeadphonesInfo.Level] = []
        if name.contains("Max") {
            if let v = pct(flip ? hi : lo) ?? pct(flip ? lo : hi) { levels.append(.init(id: "Batteria", value: v)) }
        } else {
            if let v = pct(flip ? hi : lo) { levels.append(.init(id: "Sinistro", value: v)) }
            if let v = pct(flip ? lo : hi) { levels.append(.init(id: "Destro", value: v)) }
            if let v = pct(Int(caseByte & 0x0F)) { levels.append(.init(id: "Custodia", value: v)) }
        }

        Log.write(String(format: "custodia rilevata: modello 0x%04X (%@), rssi %d", model, name, rssi))
        onDetect?(HeadphonesInfo(name: name, levels: levels, subtitle: "Custodia aperta"))
    }

    /// Codici modello noti. Quelli non in elenco vengono mostrati come "AirPods".
    private static func modelName(_ code: UInt16) -> String {
        switch code {
        case 0x0220: return "AirPods"
        case 0x0F20: return "AirPods (2ª gen.)"
        case 0x1320: return "AirPods (3ª gen.)"
        case 0x0E20: return "AirPods Pro"
        case 0x1420, 0x2420: return "AirPods Pro (2ª gen.)"
        case 0x0A20: return "AirPods Max"
        default: return "AirPods"
        }
    }
}
