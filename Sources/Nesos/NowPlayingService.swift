import AppKit
import SwiftUI
import CoreServices

/// Nota: da macOS 15.4 il framework privato MediaRemote non è più usabile da app di terze parti,
/// quindi leggiamo Musica, Spotify e i browser via AppleScript (permesso "Automazione", chiesto una volta).
enum Player: String, CaseIterable {
    case spotify = "com.spotify.client"
    case music = "com.apple.Music"
    case safari = "com.apple.Safari"
    case chrome = "com.google.Chrome"
    case brave = "com.brave.Browser"
    case edge = "com.microsoft.edgemac"

    var displayName: String {
        switch self {
        case .spotify: return "Spotify"
        case .music: return "Musica"
        case .safari: return "Safari"
        case .chrome: return "Chrome"
        case .brave: return "Brave"
        case .edge: return "Edge"
        }
    }

    var isBrowser: Bool { self != .spotify && self != .music }

    /// Siti seguiti nei browser (si leggono solo le schede con questi indirizzi).
    static let mediaSites = ["youtube.com", "soundcloud.com"]

    /// Legge il primo <video>/<audio> della pagina (quello in riproduzione, se c'è) e i metadati
    /// Media Session. Solo apici singoli: va dentro una stringa AppleScript tra doppi apici.
    static let readMediaJS = "(function(){var m=[].slice.call(document.querySelectorAll('video,audio'));var v=m.filter(function(e){return !e.paused;})[0]||m.filter(function(e){return e.currentTime>0;})[0];if(!v)return '';var md=navigator.mediaSession&&navigator.mediaSession.metadata;var t=md&&md.title?md.title:document.title;var a=md&&md.artist?md.artist:'';var art='';if(md&&md.artwork&&md.artwork.length){art=md.artwork[md.artwork.length-1].src;}if(!art&&location.hostname.indexOf('youtube')>=0){var id=new URLSearchParams(location.search).get('v');if(id)art='https://i.ytimg.com/vi/'+id+'/hqdefault.jpg';}var S=String.fromCharCode(31);return (v.paused?'paused':'playing')+S+t+S+a+S+location.hostname.replace('www.','')+S+(isFinite(v.duration)?v.duration:0)+S+v.currentTime+S+art;})()"

    static func commandJS(_ command: NowPlayingService.Command) -> String {
        switch command {
        case .playPause:
            return "(function(){var m=[].slice.call(document.querySelectorAll('video,audio'));var v=m.filter(function(e){return !e.paused;})[0]||m[0];if(v){if(v.paused){v.play();}else{v.pause();}}return '';})()"
        case .next:
            return "(function(){var b=document.querySelector('.ytp-next-button,.next-button,.skipControl__next');if(b)b.click();return '';})()"
        case .previous:
            return "(function(){var b=document.querySelector('.ytp-prev-button,.previous-button,.skipControl__previous');if(b){b.click();}else{var v=document.querySelector('video,audio');if(v)v.currentTime=0;}return '';})()"
        case .toggleShuffle, .cycleRepeat:
            return "''"   // i siti non espongono casuale/ripeti: i pulsanti sono nascosti
        }
    }

    /// Script del browser: scorre le schede dei siti seguiti e restituisce il media in riproduzione
    /// (o il primo trovato), più "finestra,scheda" per poterlo comandare.
    /// Niente variabili chiamate st/nd/rd/th: in AppleScript sono suffissi riservati.
    private var browserScript: String {
        let sites = Self.mediaSites.map { "u contains \"\($0)\"" }.joined(separator: " or ")
        let run = self == .safari
            ? "do JavaScript \"\(Self.readMediaJS)\" in tb"
            : "execute tb javascript \"\(Self.readMediaJS)\""
        return """
        tell application id "\(rawValue)"
            set best to ""
            set wi to 0
            repeat with w in windows
                set wi to wi + 1
                set ti to 0
                repeat with tb in tabs of w
                    set ti to ti + 1
                    try
                        set u to URL of tb
                        if \(sites) then
                            set r to \(run)
                            if r is not missing value and r is not "" then
                                set r to r & (character id 31) & wi & "," & ti
                                if r starts with "playing" then return r
                                if best is "" then set best to r
                            end if
                        end if
                    on error errMsg number errNum
                        if errMsg contains "JavaScript" then error errMsg number errNum
                    end try
                end repeat
            end repeat
            return best
        end tell
        """
    }

    var statusScript: String {
        switch self {
        case .safari, .chrome, .brave, .edge:
            return browserScript
        case .spotify:
            return """
            tell application id "com.spotify.client"
                if player state is playing then
                        set playState to "playing"
                    else if player state is paused then
                        set playState to "paused"
                    else
                        return ""
                    end if
                    set trk to current track
                    set sep to character id 31
                    set shf to "false"
                    set rpt to "off"
                    try
                        if shuffling then set shf to "true"
                        if repeating then set rpt to "all"
                    end try
                    return playState & sep & (name of trk) & sep & (artist of trk) & sep & (album of trk) & sep & ((duration of trk) / 1000) & sep & player position & sep & (artwork url of trk) & sep & shf & sep & rpt
            end tell
            """
        case .music:
            // Codici Apple Event grezzi: non dipendono dal dizionario di Musica.
            // Nota: niente variabili chiamate "st", "nd", "rd", "th": sono suffissi riservati (1st, 2nd...).
            // pPlS = player state, kPSP = playing, kPSp = paused, pTrk = current track,
            // pnam = name, pArt = artist, pAlb = album, pDur = duration, pPos = player position,
            // pShE = shuffle enabled, pRpt = song repeat (kRpO = off, kAll = all, kRp1 = one)
            return """
            tell application id "com.apple.Music"
                set pState to «property pPlS»
                if pState is «constant ePlSkPSP» then
                    set playState to "playing"
                else if pState is «constant ePlSkPSp» then
                    set playState to "paused"
                else
                    return ""
                end if
                set trk to «property pTrk»
                set sep to character id 31
                set shf to "false"
                set rpt to "off"
                try
                    if «property pShE» then set shf to "true"
                    set rMode to «property pRpt»
                    if rMode is «constant eRptkAll» then
                        set rpt to "all"
                    else if rMode is «constant eRptkRp1» then
                        set rpt to "one"
                    end if
                end try
                return playState & sep & («property pnam» of trk) & sep & («property pArt» of trk) & sep & («property pAlb» of trk) & sep & («property pDur» of trk) & sep & «property pPos» & sep & "" & sep & shf & sep & rpt
            end tell
            """
        }
    }

    /// Comando di riproduzione, con codici grezzi per Musica.
    func commandScript(_ command: NowPlayingService.Command, target: String) -> String {
        switch self {
        case .safari, .chrome, .brave, .edge:
            let parts = target.split(separator: ",")
            guard parts.count == 2 else { return "" }
            let js = Self.commandJS(command)
            let tab = "tab \(parts[1]) of window \(parts[0])"
            return self == .safari
                ? "tell application id \"\(rawValue)\" to do JavaScript \"\(js)\" in \(tab)"
                : "tell application id \"\(rawValue)\" to execute \(tab) javascript \"\(js)\""
        case .spotify:
            return "tell application id \"\(rawValue)\" to \(command.rawValue)"
        case .music:
            let code: String
            switch command {
            case .playPause: code = "«event hookPlPs»"
            case .next: code = "«event hookNext»"
            case .previous: code = "«event hookPrev»"
            case .toggleShuffle:
                return """
                tell application id "com.apple.Music"
                    set «property pShE» to not «property pShE»
                end tell
                """
            case .cycleRepeat:
                // spento -> tutta la coda -> un brano -> spento, come in Musica
                return """
                tell application id "com.apple.Music"
                    set rMode to «property pRpt»
                    if rMode is «constant eRptkRpO» then
                        set «property pRpt» to «constant eRptkAll»
                    else if rMode is «constant eRptkAll» then
                        set «property pRpt» to «constant eRptkRp1»
                    else
                        set «property pRpt» to «constant eRptkRpO»
                    end if
                end tell
                """
            }
            return "tell application id \"\(rawValue)\" to \(code)"
        }
    }

    static let musicArtworkScript = """
    tell application id "com.apple.Music"
        try
            return «property pRaw» of «class cArt» 1 of «property pTrk»
        end try
    end tell
    """
}

struct Track: Equatable {
    let player: Player
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var position: Double
    var isPlaying: Bool
    var artworkURL: String
    var target = ""          // browser: "finestra,scheda"
    var shuffle = false
    var repeatMode: RepeatMode = .off
    var fetchedAt = Date()

    enum RepeatMode: String { case off, all, one }

    var id: String { "\(player.rawValue)|\(title)|\(artist)|\(album)" }

    /// Posizione stimata in un dato istante: la barra scorre fluida tra un polling e l'altro.
    func position(at date: Date) -> Double {
        guard isPlaying else { return position }
        return min(duration, position + date.timeIntervalSince(fetchedAt))
    }

    init?(player: Player, raw: String) {
        let f = raw.components(separatedBy: "\u{1F}")
        guard f.count >= 7 else { return nil }
        func num(_ s: String) -> Double {
            Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) ?? 0
        }
        self.player = player
        isPlaying = f[0] == "playing"
        title = f[1]
        artist = f[2]
        album = f[3]
        duration = num(f[4])
        position = num(f[5])
        artworkURL = f[6]
        if player.isBrowser {
            if f.count >= 8 { target = f[7] }
        } else if f.count >= 9 {
            shuffle = f[7].trimmingCharacters(in: .whitespacesAndNewlines) == "true"
            repeatMode = RepeatMode(rawValue: f[8].trimmingCharacters(in: .whitespacesAndNewlines)) ?? .off
        }
    }
}

/// Garantisce che una continuation venga ripresa una sola volta (risultato o timeout).
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

/// Esegue gli AppleScript su un'unica coda seriale (NSAppleScript non è thread-safe).
final class ScriptRunner: @unchecked Sendable { // stato toccato solo sulla coda seriale
    static let shared = ScriptRunner()

    struct Output {
        let text: String?       // risultato testuale dello script
        let rawData: Data?      // risultato binario (motore interno)
        let errorCode: Int?
        let errorMessage: String?

        /// Dati binari (copertina). Con osascript arrivano come testo «data JPEG FFD8...» e li decodifichiamo.
        var data: Data? {
            guard let t = text, t.hasPrefix("«data "), t.hasSuffix("»") else { return rawData }
            let hex = t.dropFirst(6).dropLast().dropFirst(4)   // salta "«data ", il tipo a 4 caratteri e "»"
            var out = Data(capacity: hex.count / 2)
            var idx = hex.startIndex
            while idx < hex.endIndex {
                let next = hex.index(idx, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
                guard let byte = UInt8(hex[idx..<next], radix: 16) else { return nil }
                out.append(byte)
                idx = next
            }
            return out
        }

        static func failure(_ code: Int, _ message: String?) -> Output {
            Output(text: nil, rawData: nil, errorCode: code, errorMessage: message)
        }
    }

    private let queue = DispatchQueue(label: "nesos.applescript", qos: .userInitiated)
    private var cache: [String: NSAppleScript] = [:]
    private var useOsascript = false

    /// Chiede (o verifica) il permesso Automazione verso un'app in modo esplicito.
    /// Gira su una coda separata con timeout: se macOS non risponde, l'app non resta appesa.
    /// Restituisce nil se scade il timeout.
    func permission(for bundleID: String, ask: Bool, timeout: Double) async -> OSStatus? {
        await withCheckedContinuation { cont in
            let once = Once()
            DispatchQueue.global(qos: .userInitiated).async {
                let st = Self.determine(bundleID, ask: ask)
                if once.claim() { cont.resume(returning: st) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if once.claim() { cont.resume(returning: nil) }
            }
        }
    }

    /// Versione sincrona, per la richiesta manuale dal menu (thread principale).
    static func determine(_ bundleID: String, ask: Bool) -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { return OSStatus(paramErr) }
        return AEDeterminePermissionToAutomateTarget(desc, AEEventClass(kAECoreSuite), AEEventID(kAEGetData), ask)
    }

    func run(_ source: String) async -> Output {
        await withCheckedContinuation { cont in
            queue.async { cont.resume(returning: self.runSync(source)) }
        }
    }

    /// Prima il motore AppleScript interno (leggero, nessun processo esterno).
    /// Se dà errori di compilazione (-27xx), passa per sempre a /usr/bin/osascript.
    private func runSync(_ source: String) -> Output {
        if !useOsascript {
            let out = runInProcess(source)
            if let code = out.errorCode, (-2799 ... -2700).contains(code) {
                useOsascript = true
                Log.write("motore AppleScript interno: errore \(code) (\(out.errorMessage ?? "")), passo a osascript")
                return runOsascript(source)
            }
            return out
        }
        return runOsascript(source)
    }

    private func runInProcess(_ source: String) -> Output {
        let script: NSAppleScript
        if let cached = cache[source] {
            script = cached
        } else {
            guard let s = NSAppleScript(source: source) else { return .failure(-1, "NSAppleScript nil") }
            var compileError: NSDictionary?
            guard s.compileAndReturnError(&compileError) else {
                return .failure(compileError?[NSAppleScript.errorNumber] as? Int ?? -1,
                                compileError?[NSAppleScript.errorMessage] as? String)
            }
            cache[source] = s
            script = s
        }
        var err: NSDictionary?
        let result = script.executeAndReturnError(&err)
        if let err {
            return .failure(err[NSAppleScript.errorNumber] as? Int ?? -1, err[NSAppleScript.errorMessage] as? String)
        }
        return Output(text: result.stringValue, rawData: result.data, errorCode: nil, errorMessage: nil)
    }

    /// Riserva: esegue lo script con /usr/bin/osascript.
    /// Il permesso Automazione resta quello di Nesos: macOS attribuisce il processo figlio all'app.
    private func runOsascript(_ source: String) -> Output {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        let input = Pipe(), output = Pipe(), errors = Pipe()
        p.standardInput = input
        p.standardOutput = output
        p.standardError = errors
        do { try p.run() } catch { return .failure(-1, "\(error)") }
        input.fileHandleForWriting.write(Data(source.utf8))
        try? input.fileHandleForWriting.close()
        let outData = output.fileHandleForReading.readDataToEndOfFile()
        let errData = errors.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()

        if p.terminationStatus != 0 {
            let msg = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            var code = -1   // osascript termina i messaggi d'errore con il codice tra parentesi, es. "(-1728)"
            if let open = msg.lastIndex(of: "("), let close = msg.lastIndex(of: ")"), open < close,
               let n = Int(msg[msg.index(after: open)..<close]) {
                code = n
            }
            return .failure(code, msg)
        }
        var text = String(decoding: outData, as: UTF8.self)
        if text.hasSuffix("\n") { text.removeLast() }
        return Output(text: text, rawData: nil, errorCode: nil, errorMessage: nil)
    }
}

@MainActor
final class NowPlayingService: ObservableObject {
    enum Command: String {
        case playPause = "playpause"
        case next = "next track"
        case previous = "previous track"
        // per Spotify il testo è già il comando AppleScript; Musica usa codici grezzi
        case toggleShuffle = "set shuffling to not shuffling"
        case cycleRepeat = "set repeating to not repeating"
    }

    @Published private(set) var track: Track?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var accent: Color = .white   // colore dominante della copertina
    @Published private(set) var automationDenied = false

    private var timer: Timer?
    private var inFlight = false
    private var artworkKey = ""
    private var permission: [Player: OSStatus] = [:]
    private var asking: Set<Player> = []
    private var lastPlayers: [Player] = []
    private var lastLoggedTrack = ""
    private var lastLoggedError: Int?
    private var tick = 0
    /// Ultimo brano visto da ciascun browser: nei turni in cui un browser non viene letto, lo si mantiene.
    private var browserCache: [Player: Track] = [:]
    /// Messaggio mostrato nell'isola espansa quando qualcosa blocca la lettura della musica.
    @Published private(set) var permissionNote: String?

    init() {
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        poll()
    }

    func poll() {
        guard !inFlight else { return }
        // Interroghiamo solo le app già aperte: un AppleScript verso un'app chiusa la farebbe partire.
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let browsersOn = UserDefaults.standard.object(forKey: "browserMedia") as? Bool ?? true
        tick += 1
        // I browser si leggono ogni 2 secondi (scorrere le schede costa di più),
        // tranne quando la musica attuale viene proprio da un browser.
        let browserTurn = tick % 2 == 0 || track?.player.isBrowser == true
        let players = Player.allCases.filter {
            guard running.contains($0.rawValue) else { return false }
            switch $0 {
            case .music: return Prefs.bool("src.music", true)
            case .spotify: return Prefs.bool("src.spotify", true)
            default: return browsersOn && browserTurn
            }
        }
        if players != lastPlayers {
            lastPlayers = players
            Log.write("app musicali aperte: \(players.map(\.rawValue))")
        }
        if !browsersOn { browserCache.removeAll() }
        guard !players.isEmpty else {
            // turno senza letture: se un browser aperto aveva un brano, lo si mantiene
            let cached = browserCache.filter { running.contains($0.key.rawValue) }.map(\.value)
            apply(cached.first(where: \.isPlaying) ?? cached.first)
            if cached.isEmpty, permissionNote != nil { permissionNote = nil }
            return
        }

        inFlight = true
        Task {
            var found: [Track] = []
            var note: String?
            for p in players {
                // 1. permesso: chiesto una volta (con popup), poi solo verificato (senza popup)
                if permission[p] != 0 {
                    if asking.contains(p) { note = "In attesa del permesso per \(p.displayName)…"; continue }
                    let ask = permission[p] == nil
                    if ask { Log.write("richiedo permesso Automazione per \(p.rawValue)…") }
                    asking.insert(p)
                    let st = await ScriptRunner.shared.permission(for: p.rawValue, ask: ask, timeout: ask ? 90 : 3)
                    asking.remove(p)
                    if let st {
                        if ask || st != permission[p] { Log.write("permesso Automazione per \(p.rawValue) = \(st)") }
                        permission[p] = st
                    } else {
                        Log.write("nessuna risposta da macOS sul permesso per \(p.rawValue) (timeout)")
                        permission[p] = -1744
                    }
                    if permission[p] != 0 {
                        note = permission[p] == -1743
                            ? "Accesso a \(p.displayName) negato: riattivalo in Impostazioni › Privacy › Automazione"
                            : "Permesso per \(p.displayName) non concesso: click destro › Richiedi accesso alla musica"
                        continue
                    }
                }

                // 2. lettura del brano
                let r = await ScriptRunner.shared.run(p.statusScript)
                if let code = r.errorCode {
                    if code == -1743 { permission[p] = -1743 }
                    if p.isBrowser, (r.errorMessage ?? "").contains("JavaScript") {
                        note = p == .safari
                            ? "Safari: attiva Sviluppo › Consenti JavaScript dagli Apple Event"
                            : "\(p.displayName): attiva Visualizza › Sviluppatore › Consenti JavaScript dagli Apple Event"
                    }
                    if code != -1728 && code != lastLoggedError {
                        lastLoggedError = code
                        Log.write("errore AppleScript \(code) da \(p.rawValue): \(r.errorMessage ?? "")")
                    }
                }
                if p.isBrowser { browserCache[p] = nil }
                if let s = r.text, let t = Track(player: p, raw: s) {
                    if p.isBrowser { browserCache[p] = t }
                    found.append(t)
                    if t.id != lastLoggedTrack {
                        lastLoggedTrack = t.id
                        Log.write("brano letto da \(p.rawValue): \(t.title) – \(t.artist) (\(t.isPlaying ? "in riproduzione" : "in pausa"))")
                    }
                }
            }
            // browser non letti in questo turno: si tiene l'ultimo valore
            for (p, t) in browserCache where !players.contains(p) && running.contains(p.rawValue) && browsersOn {
                found.append(t)
            }
            let denied = players.contains { permission[$0] == -1743 }
            if automationDenied != denied { automationDenied = denied }
            if permissionNote != note { permissionNote = note }
            apply(found.first(where: \.isPlaying) ?? found.first)
            inFlight = false
        }
    }

    /// Richiesta manuale dal menu: sul thread principale, il modo più "classico" per far comparire il popup.
    func requestAccessManually() {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        for p in Player.allCases where running.contains(p.rawValue) {
            Log.write("richiesta manuale permesso per \(p.rawValue)…")
            let st = ScriptRunner.determine(p.rawValue, ask: true)
            Log.write("richiesta manuale per \(p.rawValue) = \(st)")
            permission[p] = st
        }
        poll()
    }

    func send(_ command: Command) {
        guard let p = track?.player else { return }
        if command == .playPause, var t = track { // feedback immediato
            let now = Date()
            t.position = t.position(at: now)
            t.fetchedAt = now
            t.isPlaying.toggle()
            track = t
        }
        if var t = track, command == .toggleShuffle || command == .cycleRepeat { // feedback immediato
            if command == .toggleShuffle {
                t.shuffle.toggle()
            } else {
                switch t.repeatMode {
                case .off: t.repeatMode = .all
                case .all: t.repeatMode = t.player == .music ? .one : .off   // Spotify non ha "un brano" via AppleScript
                case .one: t.repeatMode = .off
                }
            }
            track = t
        }
        Task {
            let script = p.commandScript(command, target: track?.target ?? "")
            guard !script.isEmpty else { return }
            let r = await ScriptRunner.shared.run(script)
            if let code = r.errorCode { Log.write("errore comando \(command.rawValue) su \(p.rawValue): \(code) \(r.errorMessage ?? "")") }
            try? await Task.sleep(for: .milliseconds(200))
            poll()
        }
    }

    private func apply(_ new: Track?) {
        if new != track { track = new }
        guard let new else {
            if artwork != nil { artwork = nil; accent = .white }
            artworkKey = ""
            return
        }
        if new.id != artworkKey {
            artworkKey = new.id
            artwork = nil
            loadArtwork(for: new)
        }
    }

    private func loadArtwork(for t: Track) {
        let key = t.id
        Task {
            var img: NSImage?
            if t.player == .music {
                let r = await ScriptRunner.shared.run(Player.musicArtworkScript)
                if let d = r.data, !d.isEmpty { img = NSImage(data: d) }
            } else if let url = URL(string: t.artworkURL), url.scheme == "https",
                      let result = try? await URLSession.shared.data(from: url) {
                img = NSImage(data: result.0)
            }
            if artworkKey == key {
                artwork = img
                accent = Prefs.bool("accentFromArtwork", true)
                    ? (img?.accentColor.map { Color(nsColor: $0) } ?? .white)
                    : .white
            }
        }
    }
}

extension NSImage {
    /// Media dei pixel pesata per saturazione e luminosità, poi resa più viva:
    /// evita che copertine con molto nero/grigio diano un accento spento.
    var accentColor: NSColor? {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = 12, h = 12
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let ok: Bool = pixels.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h,
                                      bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }

        var r = 0.0, g = 0.0, b = 0.0, total = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let R = Double(pixels[i]) / 255, G = Double(pixels[i + 1]) / 255, B = Double(pixels[i + 2]) / 255
            let mx = max(R, G, B), mn = min(R, G, B)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            let weight = 0.05 + sat * mx
            r += R * weight; g += G * weight; b += B * weight; total += weight
        }
        guard total > 0 else { return nil }

        let base = NSColor(srgbRed: r / total, green: g / total, blue: b / total, alpha: 1)
        var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, alpha: CGFloat = 0
        base.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alpha)
        if sat < 0.12 { return NSColor(white: 0.92, alpha: 1) } // copertina quasi in bianco e nero
        return NSColor(hue: hue, saturation: min(1, sat * 1.3), brightness: max(0.8, bri), alpha: 1)
    }
}
