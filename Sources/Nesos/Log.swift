import Foundation

/// Log su file: ~/Library/Logs/Nesos.log (leggibile con `tail`, o con Console.app).
/// Non dipende dal log di sistema, che per le app firmate ad-hoc può nascondere i messaggi.
enum Log {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Nesos.log")
    private static let queue = DispatchQueue(label: "nesos.log")

    static func write(_ message: String) {
        NSLog("Nesos: %@", message)
        let stamp = Date().formatted(.iso8601.time(includingFractionalSeconds: false))
        let data = Data("\(stamp) \(message)\n".utf8)
        let target = url
        queue.async {
            if let h = try? FileHandle(forWritingTo: target) {
                _ = try? h.seekToEnd()
                try? h.write(contentsOf: data)
                try? h.close()
            } else {
                try? data.write(to: target)
            }
        }
    }
}
