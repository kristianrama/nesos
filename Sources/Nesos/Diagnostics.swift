import AppKit

/// Finestra di diagnostica (click destro sull'isola espansa › Diagnostica…).
/// Dice se l'app gira come .app, se Musica/Spotify sono aperti, lo stato del permesso
/// Automazione e cosa risponde davvero l'AppleScript.
enum Diagnostics {
    @MainActor static func show() {
        Task { @MainActor in
            var lines: [String] = []

            if let bid = Bundle.main.bundleIdentifier {
                lines.append("Bundle: \(bid)")
            } else {
                lines.append("Bundle: NESSUNO – stai lanciando il binario e non la .app: macOS blocca l'Automazione senza chiedere. Usa: open build/Nesos.app")
            }
            lines.append("Percorso: \(Bundle.main.bundlePath)")
            lines.append("")

            let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            for p in Player.allCases {
                guard running.contains(p.rawValue) else {
                    lines.append("\(p.displayName): chiusa")
                    continue
                }
                let st = await ScriptRunner.shared.permission(for: p.rawValue, ask: false, timeout: 3)
                var line = "\(p.displayName): aperta · permesso: \(st.map(describe) ?? "nessuna risposta da macOS (timeout)")"
                guard st == 0 else { lines.append(line); continue }
                let r = await ScriptRunner.shared.run(p.statusScript)
                if let code = r.errorCode {
                    line += " · errore script \(code): \(r.errorMessage ?? "")"
                } else {
                    let raw = r.text ?? "nil"
                    line += " · risposta: \"\(raw.replacingOccurrences(of: "\u{1F}", with: " | "))\""
                }
                lines.append(line)
            }

            let text = lines.joined(separator: "\n")
            Log.write("diagnostica:\n\(text)")

            let alert = NSAlert()
            alert.messageText = "Nesos – diagnostica"
            alert.informativeText = text
            alert.addButton(withTitle: "Copia")
            alert.addButton(withTitle: "Chiudi")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }
    }

    static func describe(_ status: OSStatus) -> String {
        switch status {
        case 0: return "concesso"
        case -1743: return "NEGATO (riattivalo in Privacy › Automazione)"
        case -1744: return "mai chiesto"
        case -600: return "app non in esecuzione"
        default: return "codice \(status)"
        }
    }
}
