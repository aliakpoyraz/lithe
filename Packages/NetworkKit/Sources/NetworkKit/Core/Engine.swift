import Foundation
import Network

enum EngineError: LocalizedError {
    case portBusy(Int)
    case launchFailed(String)

    var errorDescription: String? {
        switch self {
        case .portBusy(let p):
            return "\(p) portu başkası tarafından kullanılıyor. Ayarlardan portu değiştir."
        case .launchFailed(let m):
            return "Motor başlatılamadı: \(m)"
        }
    }
}

/// The engine abstraction.
///
/// The rules, the watchers and the interface above it only see this protocol,
/// so how the proxy is implemented stays a contained detail.
protocol Engine: AnyObject {
    var isRunning: Bool { get }
    /// Called when the engine stops on its own.
    var onUnexpectedExit: ((String) -> Void)? { get set }
    /// Returns once the engine is actually accepting connections, or throws.
    /// The caller turns the system proxy on right after, so "started" has to
    /// mean started.
    func start(config: AppConfig, host: String, port: Int) async throws
    func updateRules(config: AppConfig)
    /// Immediate teardown, for quitting.
    func stop()
    /// Teardown that waits for the port to be free, for restarts.
    func stopAndWait() async
}

/// Lithe's own engine: an HTTP proxy in this process.
///
/// Running in-process means no child process to supervise, no generated
/// config file, no orphans after a crash and no separate check for whether a
/// port is free. It also allows TLS record fragmentation, which byte splitting
/// cannot do, and rule changes that take effect on the next connection instead
/// of needing a restart.
final class NativeEngine: Engine {

    private let server = ProxyServer()
    var onUnexpectedExit: ((String) -> Void)?

    var isRunning: Bool { server.isRunning }

    func start(config: AppConfig, host: String, port: Int) async throws {
        guard !isRunning else { return }

        server.onFailure = { [weak self] message in
            Log.write(.error, "Yerel motor durdu: \(message)")
            DispatchQueue.main.async { self?.onUnexpectedExit?(message) }
        }

        do {
            try await server.start(host: host, port: UInt16(clamping: port),
                                   rules: Self.rules(from: config))
        } catch {
            // A busy port is the one failure worth naming: it is the only one
            // the person can do something about.
            if (error as? NWError) == .posix(.EADDRINUSE) { throw EngineError.portBusy(port) }
            throw EngineError.launchFailed(error.localizedDescription)
        }
    }

    /// A rule edit no longer means stopping and starting: the table is swapped
    /// where it is read.
    func updateRules(config: AppConfig) {
        server.setRules(Self.rules(from: config))
    }

    func stop() {
        server.stop()
    }

    func stopAndWait() async {
        await server.stopAndWait()
    }

    private static func rules(from config: AppConfig) -> [ProxyServer.Rule] {
        config.groups
            .filter { $0.enabled && !$0.domains.isEmpty }
            .map { group in
                ProxyServer.Rule(
                    domains: group.domains.map { $0.trimmingCharacters(in: .whitespaces).lowercased() },
                    mode: group.splitMode,
                    chunkSize: group.chunkSize,
                    dns: group.dnsMode,
                    name: group.name,
                    priority: group.priority
                )
            }
    }
}
