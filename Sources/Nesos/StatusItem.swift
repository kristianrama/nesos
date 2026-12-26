import AppKit

/// Icona di Nesos nella barra dei menu: la pillola del notch con il punto "dal vivo".
@MainActor
final class StatusItemController: NSObject {
    private var item: NSStatusItem?
    weak var model: IslandModel?
    var openSettings: () -> Void = {}
    var checkUpdates: () -> Void = {}

    func setVisible(_ visible: Bool) {
        if visible, item == nil {
            create()
        } else if !visible, let i = item {
            NSStatusBar.system.removeStatusItem(i)
            item = nil
        }
    }

    private func create() {
        let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        i.button?.image = Self.glyph()
        i.button?.toolTip = "Nesos"

        let menu = NSMenu()
        add(menu, "Impostazioni…", #selector(settings), key: ",")
        menu.addItem(.separator())

        let timerItem = NSMenuItem(title: "Timer", action: nil, keyEquivalent: "")
        let timerMenu = NSMenu()
        add(timerMenu, "Pomodoro (25 + 5)", #selector(pomodoro))
        timerMenu.addItem(.separator())
        for m in [5, 10, 15, 30, 45, 60] {
            let it = add(timerMenu, "\(m) minuti", #selector(timerMinutes(_:)))
            it.tag = m
        }
        timerMenu.addItem(.separator())
        add(timerMenu, "Ferma timer", #selector(stopTimer))
        timerItem.submenu = timerMenu
        menu.addItem(timerItem)

        menu.addItem(.separator())
        add(menu, "Controlla aggiornamenti…", #selector(updates))
        add(menu, "Diagnostica…", #selector(diagnostics))
        menu.addItem(.separator())
        add(menu, "Esci da Nesos", #selector(quit), key: "q")
        i.menu = menu
        item = i
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
        it.target = self
        menu.addItem(it)
        return it
    }

    @objc private func settings() { openSettings() }
    @objc private func pomodoro() { model?.timer.startPomodoro() }
    @objc private func timerMinutes(_ sender: NSMenuItem) { model?.timer.startTimer(minutes: sender.tag) }
    @objc private func stopTimer() { model?.timer.stop() }
    @objc private func updates() { checkUpdates() }
    @objc private func diagnostics() { Diagnostics.show() }
    @objc private func quit() { NSApp.terminate(nil) }

    /// Glifo monocromatico (template): il portatile con il notch, la stessa idea dell'icona.
    /// macOS lo colora da solo per barra chiara o scura.
    private static func glyph() -> NSImage {
        let img = NSImage(size: NSSize(width: 20, height: 15), flipped: true) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            // schermo
            let screen = NSBezierPath(roundedRect: NSRect(x: 2.75, y: 1.25, width: 14.5, height: 10), xRadius: 1.8, yRadius: 1.8)
            screen.lineWidth = 1.5
            screen.stroke()
            // notch attaccato al bordo superiore, angoli bassi arrotondati
            let notch = NSBezierPath()
            notch.move(to: NSPoint(x: 7.5, y: 1.25))
            notch.line(to: NSPoint(x: 12.5, y: 1.25))
            notch.line(to: NSPoint(x: 12.5, y: 2.6))
            notch.appendArc(from: NSPoint(x: 12.5, y: 4), to: NSPoint(x: 11.1, y: 4), radius: 1.4)
            notch.line(to: NSPoint(x: 8.9, y: 4))
            notch.appendArc(from: NSPoint(x: 7.5, y: 4), to: NSPoint(x: 7.5, y: 2.6), radius: 1.4)
            notch.close()
            notch.fill()
            // base
            let base = NSBezierPath()
            base.move(to: NSPoint(x: 0.9, y: 13.2))
            base.line(to: NSPoint(x: 19.1, y: 13.2))
            base.lineWidth = 1.7
            base.lineCapStyle = .round
            base.stroke()
            return true
        }
        img.isTemplate = true
        return img
    }
}
