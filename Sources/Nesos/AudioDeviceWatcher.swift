import CoreAudio
import AppKit
import SwiftUI

struct HeadphonesInfo: Equatable {
    struct Level: Identifiable, Equatable {
        let id: String   // etichetta: Sinistro / Destro / Custodia / Batteria
        let value: Int   // 0...100
    }

    let name: String
    var levels: [Level] = []
    var subtitle = "Connesse"

    var symbol: String {
        let n = name.lowercased()
        if n.contains("max") { return "airpodsmax" }
        if n.contains("pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("beats") { return "beats.headphones" }
        return "headphones"
    }
}

/// Rileva quando l'uscita audio passa a un dispositivo Bluetooth (AirPods, Beats, cuffie).
/// Usa CoreAudio: nessun permesso Bluetooth, nessuna API privata.
/// Le batterie arrivano da /usr/sbin/system_profiler (tool di sistema, solo lettura).
@MainActor
final class AudioDeviceWatcher: ObservableObject {
    @Published private(set) var banner: HeadphonesInfo?
    @Published private(set) var revealed = false     // icona/nome entrati in scena
    @Published private(set) var ringsFilled = false  // anelli batteria riempiti

    private var lastDevice: AudioDeviceID
    private var knownDevices: Set<AudioDeviceID>
    private var lastAnnounced: (id: AudioDeviceID, at: Date)?
    private var lastShownAt: Date?
    private var hideTask: Task<Void, Never>?

    init() {
        lastDevice = Self.defaultOutputDevice()
        knownDevices = Set(Self.allDevices())
        let sys = AudioObjectID(kAudioObjectSystemObject)

        // 1) l'uscita audio predefinita cambia (es. il Mac passa l'audio alle AirPods)
        var defAddr = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(sys, &defAddr, DispatchQueue.main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.outputChanged() }
        }
        // 2) compare un nuovo dispositivo audio (AirPods collegate anche senza cambio di uscita)
        var devAddr = Self.address(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(sys, &devAddr, DispatchQueue.main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.devicesChanged() }
        }
        Log.write("audio, uscita attuale = \(Self.describe(lastDevice))")
    }

    /// Per provare l'animazione senza collegare nulla (menu › Prova animazione AirPods).
    func simulate() {
        Task {
            try? await Task.sleep(for: .seconds(1.5)) // tempo per allontanare il mouse dal notch
            present(HeadphonesInfo(name: "AirPods Pro (prova)",
                                   levels: [.init(id: "Sinistro", value: 82), .init(id: "Destro", value: 76),
                                            .init(id: "Custodia", value: 35)],
                                   subtitle: "Prova"))
        }
    }

    private func outputChanged() {
        let dev = Self.defaultOutputDevice()
        guard dev != lastDevice else { return }
        lastDevice = dev
        Log.write("audio, nuova uscita = \(Self.describe(dev))")
        if Self.isBluetooth(dev) { announce(dev) }
    }

    private func devicesChanged() {
        let current = Set(Self.allDevices())
        let added = current.subtracting(knownDevices)
        knownDevices = current
        for dev in added {
            Log.write("audio, nuovo dispositivo = \(Self.describe(dev))")
            if Self.isBluetooth(dev) && Self.hasOutput(dev) { announce(dev) }
        }
    }

    /// Evita doppioni: lo stesso dispositivo arriva spesso da entrambe le notifiche.
    private func announce(_ dev: AudioDeviceID) {
        guard Prefs.bool("connectAnimation", true) else { return }
        if let last = lastAnnounced, last.id == dev, Date().timeIntervalSince(last.at) < 10 { return }
        lastAnnounced = (dev, Date())
        // Se l'animazione è appena partita (es. custodia aperta), non ripeterla per la connessione.
        if let shown = lastShownAt, Date().timeIntervalSince(shown) < 8 { return }

        let name = Self.deviceName(dev)
        show(HeadphonesInfo(name: name))

        // Le batterie a volte non sono pronte nell'istante della connessione: ritenta un paio di volte.
        Task {
            for attempt in 0..<3 {
                if attempt > 0 { try? await Task.sleep(for: .seconds(1.5)) }
                let levels = await Self.readLevels(for: name)
                if !levels.isEmpty {
                    if banner?.name == name {
                        banner?.levels = levels
                        try? await Task.sleep(for: .milliseconds(150))
                        withAnimation(.easeOut(duration: 1.0)) { ringsFilled = true }
                    }
                    return
                }
            }
        }
    }

    /// Mostra un banner con batterie già note (es. da segnale della custodia).
    func present(_ info: HeadphonesInfo) {
        var base = info
        base.levels = []
        show(base)
        guard !info.levels.isEmpty else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard banner?.name == info.name else { return }
            banner?.levels = info.levels
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(.easeOut(duration: 1.0)) { ringsFilled = true }
        }
    }

    private func show(_ info: HeadphonesInfo) {
        lastShownAt = Date()
        revealed = false
        ringsFilled = false
        banner = info
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(.spring(response: 0.6, dampingFraction: 0.62)) { revealed = true }
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            banner = nil
        }
    }

    // MARK: CoreAudio

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func defaultOutputDevice() -> AudioDeviceID {
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    private static func allDevices() -> [AudioDeviceID] {
        let sys = AudioObjectID(kAudioObjectSystemObject)
        var addr = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(sys, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(sys, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func hasOutput(_ id: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                              mScope: kAudioDevicePropertyScopeOutput,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr && size > 0
    }

    private static func isBluetooth(_ id: AudioDeviceID) -> Bool {
        let t = transportType(id)
        return t == kAudioDeviceTransportTypeBluetooth || t == kAudioDeviceTransportTypeBluetoothLE
    }

    private static func describe(_ id: AudioDeviceID) -> String {
        let t = transportType(id)
        let bytes = [24, 16, 8, 0].map { UInt8((t >> UInt32($0)) & 0xFF) }
        let code = String(bytes: bytes, encoding: .ascii) ?? "\(t)"
        return "\(id) \"\(deviceName(id))\" trasporto '\(code)'"
    }

    private static func transportType(_ id: AudioDeviceID) -> UInt32 {
        var addr = address(kAudioDevicePropertyTransportType)
        var t: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &t)
        return t
    }

    private static func deviceName(_ id: AudioDeviceID) -> String {
        var addr = address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &name)
        guard status == noErr, let n = name?.takeRetainedValue() else { return "Cuffie" }
        return n as String
    }

    // MARK: Batterie

    nonisolated private static func readLevels(for name: String) async -> [HeadphonesInfo.Level] {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                cont.resume(returning: parseSystemProfiler(name: name))
            }
        }
    }

    nonisolated private static func parseSystemProfiler(name: String) -> [HeadphonesInfo.Level] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile() // leggere prima di attendere: niente deadlock
        p.waitUntilExit()

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }

        var candidates: [(String, [String: Any])] = []
        for section in sections {
            for entry in (section["device_connected"] as? [[String: Any]]) ?? [] {
                for (key, value) in entry {
                    if let d = value as? [String: Any] { candidates.append((key, d)) }
                }
            }
        }
        let match = candidates.first { $0.0 == name }
            ?? candidates.first { $0.1.keys.contains { $0.hasPrefix("device_batteryLevel") } }
        guard let d = match?.1 else { return [] }

        func pct(_ key: String) -> Int? {
            guard let s = d[key] as? String else { return nil }
            return Int(s.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces))
        }

        var out: [HeadphonesInfo.Level] = []
        if let v = pct("device_batteryLevelLeft") { out.append(.init(id: "Sinistro", value: v)) }
        if let v = pct("device_batteryLevelRight") { out.append(.init(id: "Destro", value: v)) }
        if let v = pct("device_batteryLevelCase") { out.append(.init(id: "Custodia", value: v)) }
        if out.isEmpty, let v = pct("device_batteryLevelMain") { out.append(.init(id: "Batteria", value: v)) }
        return out
    }
}
