import AppKit
import ApplicationServices
import AudioToolbox
import CoreAudio

/// HUD di volume e luminosità nel notch, al posto di quelli di sistema.
///
/// Come funziona: un "event tap" intercetta i tasti multimediali (F1/F2 luminosità,
/// F10 muto, F11/F12 volume). Nesos applica la modifica da sé e "consuma" il tasto,
/// così macOS non mostra il suo riquadro. Serve il permesso Accessibilità.
/// Se una regolazione non è possibile (es. volume di un'uscita HDMI), il tasto passa
/// a macOS normalmente.
/// La luminosità usa DisplayServices, un framework privato di Apple caricato a runtime:
/// se manca o cambia, i tasti luminosità restano a macOS.
@MainActor
final class HUDController: ObservableObject {
    enum Kind: Equatable { case volume, brightness, mute }

    struct State: Equatable {
        let kind: Kind
        let level: Float   // 0...1
    }

    @Published private(set) var current: State?
    @Published private(set) var enabled = false
    @Published private(set) var trusted = AXIsProcessTrusted()

    private let tap = MediaKeyTap()
    private var hideTask: Task<Void, Never>?
    private var trustPoll: Timer?

    init() {
        tap.handler = { [weak self] key, down in
            MainActor.assumeIsolated { self?.handle(key: key, down: down) ?? false }
        }
        if Prefs.bool("hudEnabled", false) { setEnabled(true) }
    }

    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "hudEnabled")
        enabled = on
        if on {
            trusted = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            if trusted { startTap() } else { waitForTrust() }
        } else {
            tap.stop()
            trustPoll?.invalidate()
            trustPoll = nil
        }
        Log.write("HUD: \(on ? "attivo" : "disattivo") (Accessibilità: \(trusted ? "sì" : "no"))")
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func waitForTrust() {
        trustPoll?.invalidate()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.enabled else { return }
                if AXIsProcessTrusted() {
                    self.trusted = true
                    self.trustPoll?.invalidate()
                    self.trustPoll = nil
                    self.startTap()
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        trustPoll = t
    }

    private func startTap() {
        let ok = tap.start()
        Log.write("HUD: event tap \(ok ? "avviato" : "NON avviato")")
    }

    /// true = tasto gestito da Nesos (macOS non lo vede).
    private func handle(key: Int, down: Bool) -> Bool {
        guard enabled else { return false }
        switch key {
        case MediaKeyTap.soundUp, MediaKeyTap.soundDown:
            guard SystemAudio.canSetVolume() else { return false }
            if down {
                let step: Float = key == MediaKeyTap.soundUp ? 1 / 16 : -1 / 16
                let v = max(0, min(1, (SystemAudio.volume() ?? 0) + step))
                SystemAudio.setVolume(v)
                if v > 0 { SystemAudio.setMuted(false) }
                show(.volume, v)
            }
            return true
        case MediaKeyTap.mute:
            guard SystemAudio.canSetVolume() else { return false }
            if down {
                let muted = !(SystemAudio.isMuted() ?? false)
                SystemAudio.setMuted(muted)
                show(muted ? .mute : .volume, muted ? 0 : (SystemAudio.volume() ?? 0))
            }
            return true
        case MediaKeyTap.brightnessUp, MediaKeyTap.brightnessDown:
            guard Brightness.available, let b = Brightness.get() else { return false }
            if down {
                let step: Float = key == MediaKeyTap.brightnessUp ? 1 / 16 : -1 / 16
                let v = max(0, min(1, b + step))
                Brightness.set(v)
                show(.brightness, v)
            }
            return true
        default:
            return false
        }
    }

    private func show(_ kind: Kind, _ level: Float) {
        current = State(kind: kind, level: level)
        hideTask?.cancel()
        let duration = Prefs.double("hudDuration", 1.5)
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.current = nil
        }
    }
}

/// Intercetta gli eventi "di sistema" dei tasti multimediali (NX_SYSDEFINED, sottotipo 8).
final class MediaKeyTap {
    static let soundUp = 0, soundDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7

    /// (codice tasto, premuto) -> true per consumare l'evento
    var handler: ((Int, Bool) -> Bool)?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    func start() -> Bool {
        if tap != nil { return true }
        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let t = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let tapper = Unmanaged<MediaKeyTap>.fromOpaque(refcon).takeUnretainedValue()
                // macOS disattiva il tap se risponde lento: lo riattiviamo
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let port = tapper.tap { CGEvent.tapEnable(tap: port, enable: true) }
                    return Unmanaged.passUnretained(event)
                }
                guard type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else {
                    return Unmanaged.passUnretained(event)
                }
                let data1 = ns.data1
                let key = (data1 & 0xFFFF_0000) >> 16
                let down = ((data1 & 0xFF00) >> 8) == 0x0A
                if tapper.handler?(key, down) == true { return nil }
                return Unmanaged.passUnretained(event)
            },
            userInfo: me)
        else { return false }
        tap = t
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        return true
    }

    func stop() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false) }
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil
        source = nil
    }
}

/// Volume e muto dell'uscita audio predefinita (API pubbliche CoreAudio).
enum SystemAudio {
    private static func device() -> AudioDeviceID {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    private static func volumeAddress() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                   mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func muteAddress() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                   mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    static func canSetVolume() -> Bool {
        var addr = volumeAddress()
        var settable: DarwinBoolean = false
        let dev = device()
        guard AudioObjectHasProperty(dev, &addr) else { return false }
        return AudioObjectIsPropertySettable(dev, &addr, &settable) == noErr && settable.boolValue
    }

    static func volume() -> Float? {
        var addr = volumeAddress()
        var v: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(device(), &addr, 0, nil, &size, &v) == noErr ? v : nil
    }

    static func setVolume(_ value: Float) {
        var addr = volumeAddress()
        var v = Float32(value)
        AudioObjectSetPropertyData(device(), &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
    }

    static func isMuted() -> Bool? {
        var addr = muteAddress()
        var m: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device(), &addr, 0, nil, &size, &m) == noErr ? m != 0 : nil
    }

    static func setMuted(_ muted: Bool) {
        var addr = muteAddress()
        var m: UInt32 = muted ? 1 : 0
        AudioObjectSetPropertyData(device(), &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
    }
}

/// Luminosità del display integrato tramite DisplayServices (privato, caricato a runtime).
enum Brightness {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getFn: GetFn? = handle
        .flatMap { dlsym($0, "DisplayServicesGetBrightness") }
        .map { unsafeBitCast($0, to: GetFn.self) }
    private static let setFn: SetFn? = handle
        .flatMap { dlsym($0, "DisplayServicesSetBrightness") }
        .map { unsafeBitCast($0, to: SetFn.self) }

    static var available: Bool { getFn != nil && setFn != nil }

    private static func builtInDisplay() -> CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &count)
        return ids.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 }) ?? CGMainDisplayID()
    }

    static func get() -> Float? {
        guard let f = getFn else { return nil }
        var v: Float = 0
        return f(builtInDisplay(), &v) == 0 ? v : nil
    }

    static func set(_ value: Float) {
        _ = setFn?(builtInDisplay(), max(0, min(1, value)))
    }
}
