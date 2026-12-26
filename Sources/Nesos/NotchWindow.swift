import AppKit
import SwiftUI

/// Pannello trasparente, senza bordi, sopra la barra dei menu. Non ruba mai il focus.
final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Fa arrivare il primo click ai bottoni anche se la finestra non è attiva.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct NotchGeometry {
    let screen: NSScreen
    let notchSize: CGSize
    let hasNotch: Bool

    /// Preferisce lo schermo integrato col notch; altrimenti lo schermo principale con un "finto notch".
    static func current() -> NotchGeometry {
        let screens = NSScreen.screens
        let s = screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? screens[0]

        if s.safeAreaInsets.top > 0,
           let left = s.auxiliaryTopLeftArea,
           let right = s.auxiliaryTopRightArea {
            let w = s.frame.width - left.width - right.width
            return NotchGeometry(screen: s,
                                 notchSize: CGSize(width: w, height: s.safeAreaInsets.top),
                                 hasNotch: true)
        }
        let menuBar = max(s.frame.maxY - s.visibleFrame.maxY, 24)
        return NotchGeometry(screen: s, notchSize: CGSize(width: 190, height: menuBar), hasNotch: false)
    }
}

@MainActor
final class NotchWindowController {
    /// Area massima occupata dalla finestra (l'isola espansa ci deve stare dentro).
    static let canvas = CGSize(width: 840, height: 300)

    let model = IslandModel()
    private let panel: IslandPanel
    private var screenFrame: NSRect = .zero
    private var timer: Timer?
    private var hoverSince: Date?

    init() {
        panel = IslandPanel(contentRect: .zero,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.ignoresMouseEvents = true // finché il cursore non è sull'isola, i click passano alla barra dei menu

        let host = FirstMouseHostingView(rootView: IslandView(model: model))
        host.sizingOptions = []
        panel.contentView = host
        reposition()
    }

    func show() {
        panel.orderFrontRegardless()
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func reposition() {
        let g = NotchGeometry.current()
        model.notchSize = g.notchSize
        model.hasNotch = g.hasNotch
        let f = g.screen.frame
        screenFrame = f
        let size = Self.canvas
        let origin = CGPoint(x: f.midX - size.width / 2, y: f.maxY - size.height)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    /// Polling del cursore: niente permessi di Accessibilità necessari.
    private func tick() {
        let p = NSEvent.mouseLocation
        let inside = model.hitRect(in: screenFrame).contains(p)

        if inside {
            if hoverSince == nil { hoverSince = Date() }
            // piccolo ritardo: evita aperture accidentali passando verso la barra dei menu
            if !model.isHovering, let since = hoverSince, Date().timeIntervalSince(since) > Prefs.double("hoverDelay", 0.12) {
                model.setHover(true)
            }
        } else {
            hoverSince = nil
            if model.isHovering { model.setHover(false) }
        }

        let interactive = model.isHovering && inside
        if panel.ignoresMouseEvents == interactive {
            panel.ignoresMouseEvents = !interactive
        }
    }
}
