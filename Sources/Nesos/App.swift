import AppKit
import ServiceManagement

@main
enum NesosApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // niente icona nel Dock
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: NotchWindowController?
    private var updater: Updater?
    private var settings: SettingsWindowController?
    private let statusItem = StatusItemController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        Log.write("avviata, versione \(v), bundle \(Bundle.main.bundleIdentifier ?? "NESSUNO")")
        let c = NotchWindowController()
        c.show()
        controller = c

        let up = Updater()
        updater = up
        let store = SettingsStore()
        store.model = c.model
        let win = SettingsWindowController(store: store, hud: c.model.hud, updater: up)
        settings = win

        statusItem.model = c.model
        statusItem.openSettings = { [weak self] in self?.settings?.show() }
        statusItem.checkUpdates = { [weak self] in self?.updater?.check(interactive: true) }
        statusItem.setVisible(Prefs.bool("statusItem", true))
        store.onStatusItemChange = { [weak self] visible in self?.statusItem.setVisible(visible) }

        NotificationCenter.default.addObserver(forName: .nesosOpenSettings, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settings?.show() }
        }

        // Monitor collegati/scollegati, risoluzione cambiata, ecc.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller?.reposition() }
        }
    }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func toggle() {
        do {
            if isEnabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            Log.write("login item error: \(error)")
        }
    }
}

extension AppDelegate {
    /// Se l'icona nella barra dei menu è nascosta, riaprire Nesos dal Finder apre le Impostazioni.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings?.show()
        return true
    }
}
