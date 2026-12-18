import Foundation

/// Ağ kısmının diskteki tüm sabit konumları tek yerde.
///
/// Kurallar ve kirli durum dosyası uygulamanın kendi klasöründe, ağ kısmına
/// ayrılmış bir alt klasörde durur: profillerle aynı yerde ama onlara karışmadan.
enum Paths {
    /// ~/Library/Application Support/Lithe/Network
    static let support: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Lithe/Network", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// ~/Library/Logs/Lithe
    static let logs: URL = {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Logs/Lithe", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static let config = support.appendingPathComponent("config.json")
    /// Proxy açıkken tutulan kirli durum dosyası: uygulama çökerse bir sonraki
    /// açılışta sistem proxy'sini buradan geri koyarız.
    static let dirtyState = support.appendingPathComponent("proxy-state.json")

    static let appLog = logs.appendingPathComponent("network.log")

}
