import AppKit
import Combine
import SwiftUI
import LitheUI

/// What the host app is allowed to touch.
///
/// Everything else in this module stays internal: the host drives a lifecycle
/// and shows two views, and nothing about the engine, the rules or the proxy
/// leaks across the boundary.
@MainActor
public enum Bypass {

    /// Starts rule evaluation and recovers a proxy left behind by a crash.
    /// Call once, after the app finishes launching.
    public static func start() {
        Supervisor.shared.start()
    }

    /// Puts the system proxy back and stops the engine. Must run before the
    /// process goes away — skipping it leaves the machine pointed at a dead port
    /// with no internet, which is the one failure the user cannot debug.
    public static func shutdown() {
        Supervisor.shared.shutdown()
    }

    /// `lithe://dpi?mode=on|off|auto` and `lithe://dpi?relaunch=<bundle id>`,
    /// so Shortcuts, Raycast and shell scripts can drive the engine.
    @discardableResult
    public static func handle(url: URL) -> Bool {
        guard url.scheme == "lithe", url.host?.lowercased() == "dpi" else { return false }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let bundleID = items.first(where: { $0.name == "relaunch" })?.value, !bundleID.isEmpty {
            Task { await Supervisor.shared.relaunchWithProxy(bundleID: bundleID) }
            return true
        }
        guard let raw = items.first(where: { $0.name == "mode" })?.value,
              let requested = Mode(rawValue: raw.lowercased())
        else {
            Log.write(.warn, "Bilinmeyen bağlantı: \(url.absoluteString)")
            return false
        }
        mode = requested
        return true
    }

    /// Records the interface language in the engine's config, so the file
    /// matches what the person picked in Lithe's settings. The pages themselves
    /// read the same `L10n` as the rest of the app; there is one picker.
    public static func setLanguage(turkish: Bool?) {
        ConfigStore.shared.config.settings.language = turkish.map { $0 ? .tr : .en } ?? .system
    }

    /// Whether the engine is up, for the menu bar icon.
    public static var isActive: Bool { Supervisor.shared.isActive }

    /// How the DPI panel reaches its own page in the host's window.
    ///
    /// The DPI settings are a section of the one Lithe window, not a SwiftUI
    /// `Settings` scene, and `openSettings()` silently does nothing when no such
    /// scene exists. A closure the host fills in cannot fail that quietly: it is
    /// nil or it is wired.
    public static var showSettings: (() -> Void)?

    /// Where the rules and the proxy recovery file live. The host's one-time
    /// carry-over from earlier builds copies into it before `start()`.
    public nonisolated static var dataFolder: URL { Paths.support }

    /// Where the rules and the log live. The About page offers both.
    public static func revealConfigFolder() {
        NSWorkspace.shared.selectFile(Paths.config.path, inFileViewerRootedAtPath: Paths.support.path)
    }

    public static func revealLogFolder() {
        NSWorkspace.shared.selectFile(Paths.appLog.path, inFileViewerRootedAtPath: Paths.logs.path)
    }

    // MARK: Carrying the rules to another Mac

    /// Sites, rules and settings as the config file holds them.
    public static func exportedConfig() -> Data? {
        try? JSONEncoder().encode(ConfigStore.shared.config)
    }

    /// Whether `importConfig` would accept this.
    public static func canImport(_ data: Data) -> Bool {
        (try? JSONDecoder().decode(AppConfig.self, from: data)) != nil
    }

    /// Takes over the sites, the rules and the settings of another setup. Where
    /// the engine listens stays this Mac's own: a file from somewhere else must
    /// not be able to open the proxy to the network.
    @discardableResult
    public static func importConfig(_ data: Data) -> Bool {
        guard var incoming = try? JSONDecoder().decode(AppConfig.self, from: data) else { return false }
        let own = ConfigStore.shared.config.settings
        incoming.settings.listenHost = own.listenHost
        incoming.settings.listenPort = own.listenPort
        ConfigStore.shared.config = incoming
        return true
    }

    /// The rules that have the engine running right now, by name. Empty while
    /// it is off or was switched on by hand.
    public static var activeRules: [String] {
        let supervisor = Supervisor.shared
        return supervisor.isActive && supervisor.mode == .auto ? supervisor.matchedRules : []
    }

    /// One line for the About page: which engine, listening where.
    public static var engineSummary: String {
        guard let port = Supervisor.shared.activePort else { return "—" }
        return "\(Supervisor.shared.store.config.settings.listenHost):\(port)"
    }

    /// How the DPI half decides to run: by rules, always, or never. A scene can
    /// carry one of these along with a display arrangement.
    public enum Mode: String, CaseIterable, Sendable {
        case auto, on, off
    }

    public static var mode: Mode {
        get {
            switch Supervisor.shared.mode {
            case .auto: return .auto
            case .forceOn: return .on
            case .forceOff: return .off
            }
        }
        set {
            switch newValue {
            case .auto: Supervisor.shared.mode = .auto
            case .on: Supervisor.shared.mode = .forceOn
            case .off: Supervisor.shared.mode = .forceOff
            }
        }
    }
}

/// Observable mirror of the running state, so the host's menu bar label can
/// change without the host seeing `Supervisor` itself.
@MainActor
public final class BypassStatus: ObservableObject {
    @Published public private(set) var isActive = false

    private var cancellable: AnyCancellable?

    public init() {
        isActive = Supervisor.shared.isActive
        cancellable = Supervisor.shared.objectWillChange.sink { [weak self] _ in
            // objectWillChange fires before the value lands.
            DispatchQueue.main.async { self?.isActive = Supervisor.shared.isActive }
        }
    }
}

/// The DPI half's state, its switch and how it decides to run, as the card
/// at the top of the host's Network page.
@MainActor
public struct BypassStatusCard: View {
    public init() {}

    public var body: some View {
        DPIStatusCard()
            .id(L10n.language.rawValue)
            .environmentObject(ConfigStore.shared)
            .environmentObject(Supervisor.shared)
    }
}

/// The rest of the DPI half as cards for the host's grid: sites, rules, the
/// test, general settings and the log. Several views, so a layout around it
/// places each card on its own.
@MainActor
public struct BypassCards: View {
    @StateObject private var diagnostics = Diagnostics()

    public init() {}

    public var body: some View {
        Group {
            DPISitesCard()
            DPIRulesCard()
            DPITestCard()
            DPIGeneralCard()
            DPILogCard()
                .litheFullWidth()
        }
        .environmentObject(ConfigStore.shared)
        .environmentObject(Supervisor.shared)
        .environmentObject(diagnostics)
    }
}
