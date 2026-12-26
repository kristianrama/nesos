import AppKit
import CryptoKit

/// Aggiornamenti come CleonPDF: guarda l'ultima release su GitHub e, se è più nuova,
/// CHIEDE prima di installare. Nulla viene scaricato o sostituito senza un tuo click.
///
/// Sicurezza:
/// - scarica solo da github.com/<repo>, via HTTPS;
/// - verifica lo SHA-256 dello zip con il file Nesos.zip.sha256 della release;
/// - controlla che l'app nuova abbia lo stesso identificativo e la stessa firma di quella attuale
///   (se l'app attuale è firmata con il tuo certificato "Nesos Dev", la nuova deve esserlo uguale).
/// La release la pubblichi tu con release.sh: asset "Nesos.zip" e "Nesos.zip.sha256".
@MainActor
final class Updater: ObservableObject {
    struct Release: Equatable {
        let tag: String
        let version: String
        let notes: String
        let zipURL: URL
        let shaURL: URL?
    }

    @Published private(set) var status = ""
    @Published private(set) var busy = false

    let repo = Bundle.main.object(forInfoDictionaryKey: "NesosRepo") as? String ?? "kristianrama/nesos"
    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    private var timer: Timer?

    init() {
        // primo controllo poco dopo l'avvio, poi una volta al giorno
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            self?.check(interactive: false)
        }
        let t = Timer(timeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check(interactive: false) }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// interactive = avviato da te (menu o Impostazioni): mostra anche "sei aggiornato" e gli errori.
    func check(interactive: Bool) {
        guard !busy else { return }
        guard interactive || Prefs.bool("autoUpdate", true) else { return }
        busy = true
        status = "Controllo…"
        Task {
            defer { busy = false }
            let result = await fetchLatest()
            switch result {
            case .failure(let message):
                status = message
                Log.write("aggiornamenti: \(message)")
                if interactive { alert("Controllo aggiornamenti non riuscito", message) }
            case .success(let release):
                guard Self.isNewer(release.version, than: currentVersion) else {
                    status = "Nesos è aggiornato"
                    if interactive { alert("Nesos è aggiornato", "Hai già la versione \(currentVersion).") }
                    return
                }
                status = "Disponibile la \(release.version)"
                Log.write("aggiornamenti: disponibile \(release.version)")
                if !interactive && UserDefaults.standard.string(forKey: "skippedVersion") == release.version { return }
                ask(release)
            }
        }
    }

    // MARK: GitHub

    private enum Fetch { case success(Release), failure(String) }

    private func fetchLatest() async -> Fetch {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            return .failure("Indirizzo del repo non valido")
        }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Nesos/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        guard let result = try? await URLSession.shared.data(for: req),
              let http = result.1 as? HTTPURLResponse else {
            return .failure("Nessuna connessione a GitHub")
        }
        let data = result.0
        if http.statusCode == 404 {
            return .failure("Nessuna release trovata (il repo è privato o non ha release)")
        }
        guard http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let assets = json["assets"] as? [[String: Any]] else {
            return .failure("Risposta di GitHub non valida (\(http.statusCode))")
        }
        func asset(_ name: String) -> URL? {
            assets.first { ($0["name"] as? String) == name }
                .flatMap { $0["browser_download_url"] as? String }
                .flatMap(URL.init(string:))
        }
        guard let zip = asset("Nesos.zip") else {
            return .failure("La release \(tag) non contiene Nesos.zip")
        }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return .success(Release(tag: tag, version: version,
                                notes: json["body"] as? String ?? "",
                                zipURL: zip, shaURL: asset("Nesos.zip.sha256")))
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: Conferma

    private func ask(_ r: Release) {
        let a = NSAlert()
        a.messageText = "Nesos \(r.version) è disponibile"
        var info = "Hai la versione \(currentVersion)."
        let notes = r.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty { info += "\n\nNovità:\n" + String(notes.prefix(700)) }
        a.informativeText = info
        a.addButton(withTitle: "Aggiorna e riavvia")
        a.addButton(withTitle: "Più tardi")
        a.addButton(withTitle: "Salta questa versione")
        NSApp.activate(ignoringOtherApps: true)
        switch a.runModal() {
        case .alertFirstButtonReturn:
            install(r)
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(r.version, forKey: "skippedVersion")
            status = "Versione \(r.version) saltata"
        default:
            break
        }
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }

    // MARK: Installazione

    private func install(_ r: Release) {
        busy = true
        status = "Scarico \(r.version)…"
        Task {
            defer { busy = false }
            do {
                let app = try await downloadAndVerify(r)
                try replaceAndRelaunch(with: app)
            } catch {
                status = "Aggiornamento non riuscito"
                Log.write("aggiornamenti: errore \(error)")
                alert("Aggiornamento non riuscito", "\(error)\n\nNesos non è stato modificato.")
            }
        }
    }

    private struct UpdateError: Error, CustomStringConvertible {
        let description: String
        init(_ d: String) { description = d }
    }

    private func downloadAndVerify(_ r: Release) async throws -> URL {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("nesos-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

        let (tmpZip, _) = try await URLSession.shared.download(from: r.zipURL)
        let zip = work.appendingPathComponent("Nesos.zip")
        try FileManager.default.moveItem(at: tmpZip, to: zip)

        // 1. checksum
        if let shaURL = r.shaURL {
            let (shaData, _) = try await URLSession.shared.data(from: shaURL)
            let expected = String(decoding: shaData, as: UTF8.self)
                .split(whereSeparator: { $0 == " " || $0 == "\n" }).first.map(String.init)?.lowercased() ?? ""
            let actual = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
            guard !expected.isEmpty, expected == actual else { throw UpdateError("Checksum SHA-256 non corrispondente") }
        } else {
            Log.write("aggiornamenti: release senza Nesos.zip.sha256, checksum non verificato")
        }

        // 2. estrazione
        let out = work.appendingPathComponent("app")
        guard Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path]).status == 0 else {
            throw UpdateError("Impossibile estrarre lo zip")
        }
        let app = out.appendingPathComponent("Nesos.app")
        guard let bundle = Bundle(url: app) else { throw UpdateError("Nello zip non c'è Nesos.app") }

        // 3. identità
        guard bundle.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw UpdateError("Identificativo dell'app diverso: \(bundle.bundleIdentifier ?? "nessuno")")
        }
        let newVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        guard newVersion == r.version else { throw UpdateError("Versione nello zip (\(newVersion)) diversa da \(r.version)") }

        // 4. firma
        guard Self.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]).status == 0 else {
            throw UpdateError("Firma dell'app nuova non valida")
        }
        let mine = Self.authorities(Bundle.main.bundlePath)
        let theirs = Self.authorities(app.path)
        if !mine.isEmpty && mine != theirs {
            throw UpdateError("L'app nuova è firmata da \(theirs.first ?? "ad-hoc"), non da \(mine.first ?? "?")")
        }
        if mine.isEmpty { Log.write("aggiornamenti: app attuale con firma ad-hoc, firma della nuova non confrontabile") }
        return app
    }

    private static func authorities(_ path: String) -> [String] {
        let r = run("/usr/bin/codesign", ["-dvv", path])
        return r.output.split(separator: "\n")
            .filter { $0.hasPrefix("Authority=") }
            .map { String($0.dropFirst("Authority=".count)) }
    }

    private func replaceAndRelaunch(with newApp: URL) throws {
        let dest = Bundle.main.bundleURL
        let parent = dest.deletingLastPathComponent().path
        guard FileManager.default.isWritableFile(atPath: parent) else {
            throw UpdateError("Non posso scrivere in \(parent)")
        }
        func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let script = """
        #!/bin/sh
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done
        rm -rf \(q(dest.path + ".old"))
        mv \(q(dest.path)) \(q(dest.path + ".old")) && mv \(q(newApp.path)) \(q(dest.path)) && rm -rf \(q(dest.path + ".old"))
        xattr -dr com.apple.quarantine \(q(dest.path)) 2>/dev/null
        open \(q(dest.path))
        """
        let scriptURL = FileManager.default.temporaryDirectory.appendingPathComponent("nesos-update.sh")
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "nohup /bin/sh \(q(scriptURL.path)) >/dev/null 2>&1 &"]
        try p.run()
        p.waitUntilExit()
        Log.write("aggiornamenti: installo e riavvio")
        NSApp.terminate(nil)
    }

    @discardableResult
    private static func run(_ tool: String, _ args: [String]) -> (status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe   // codesign -d scrive su stderr
        do { try p.run() } catch { return (-1, "\(error)") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

}
