import XCTest
@testable import NetworkKit

/// Turning DPI off must not strand processes that were started while it was on.
///
/// Those processes carry `HTTPS_PROXY=127.0.0.1:<port>` for their whole life,
/// and unsetting the variable does not reach them. These tests drive the
/// supervisor with a stand-in engine and a stand-in system proxy, so they check
/// the on/off sequence without touching this machine's network settings.
@MainActor
final class SupervisorRelayTests: XCTestCase {

    private final class FakeEngine: Engine {
        var isRunning = false
        var onUnexpectedExit: ((String) -> Void)?
        private(set) var starts: [Int] = []
        private(set) var stops = 0
        private(set) var ruleCount: Int?

        func start(config: AppConfig, host: String, port: Int) async throws {
            guard !isRunning else { return }
            starts.append(port)
            ruleCount = config.groups.filter { $0.enabled && !$0.domains.isEmpty }.count
            isRunning = true
        }
        func updateRules(config: AppConfig) {
            ruleCount = config.groups.filter { $0.enabled && !$0.domains.isEmpty }.count
        }
        func stop() { stops += 1; isRunning = false }
        func stopAndWait() async { stop() }
    }

    private final class FakeProxy: SystemProxying {
        private(set) var enabled: [(port: Int, envVars: Bool)] = []
        private(set) var restores = 0
        private(set) var unsets = 0
        func recoverIfDirty() {}
        func targetServices(config: AppSettings) -> [String] { ["Wi-Fi"] }
        func enable(host: String, port: Int, services: [String], envVars: Bool, bypass: [String]) -> Bool {
            enabled.append((port, envVars)); return true
        }
        func restore() { restores += 1 }
        func unsetEnvVars() { unsets += 1 }
    }

    private func makeSupervisor(envVars: Bool) -> (Supervisor, FakeEngine, FakeProxy) {
        var config = AppConfig.default
        config.rules = []
        config.settings.listenPort = 18102
        config.settings.manageProxyEnvVars = envVars
        let engine = FakeEngine(), proxy = FakeProxy()
        let supervisor = Supervisor(store: ConfigStore(inMemory: config), engine: engine, proxy: proxy)
        return (supervisor, engine, proxy)
    }

    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<100 where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(condition(), "koşul gerçekleşmedi", file: file, line: line)
    }

    /// With the variable exported, switching off keeps the port open with an
    /// empty rule table: the system proxy and the variable are gone, the old
    /// terminals still get through.
    func testOffAfterExportKeepsPassThroughListener() async {
        let (supervisor, engine, proxy) = makeSupervisor(envVars: true)
        supervisor.mode = .forceOn
        await waitUntil { supervisor.isActive }
        XCTAssertEqual(engine.starts, [18102])
        XCTAssertEqual(proxy.enabled.last?.envVars, true)
        XCTAssertGreaterThan(engine.ruleCount ?? 0, 0)

        supervisor.mode = .forceOff
        XCTAssertFalse(supervisor.isActive)
        XCTAssertEqual(supervisor.relayPort, 18102)
        XCTAssertTrue(engine.isRunning, "port kapanmamalı")
        XCTAssertEqual(engine.stops, 0)
        XCTAssertEqual(engine.ruleCount, 0, "geçişte DPI kuralı kalmamalı")
        XCTAssertEqual(proxy.restores, 1, "sistem proxy'si ve değişken geri alınmalı")
    }

    /// Switching back on reuses the listener instead of binding again, which
    /// would hit our own port and slide to the next one.
    func testOnAgainReusesTheSamePort() async {
        let (supervisor, engine, _) = makeSupervisor(envVars: true)
        supervisor.mode = .forceOn
        await waitUntil { supervisor.isActive }
        supervisor.mode = .forceOff
        supervisor.mode = .forceOn
        await waitUntil { supervisor.isActive }
        XCTAssertEqual(engine.starts, [18102], "ikinci kez bağlanmamalı")
        XCTAssertEqual(supervisor.activePort, 18102)
        XCTAssertNil(supervisor.relayPort)
        XCTAssertGreaterThan(engine.ruleCount ?? 0, 0, "kurallar geri gelmeli")
    }

    /// Without the variable nobody can be holding the address: stop as before.
    func testOffWithoutExportStopsTheEngine() async {
        let (supervisor, engine, _) = makeSupervisor(envVars: false)
        supervisor.mode = .forceOn
        await waitUntil { supervisor.isActive }
        supervisor.mode = .forceOff
        XCTAssertNil(supervisor.relayPort)
        XCTAssertFalse(engine.isRunning)
        XCTAssertEqual(engine.stops, 1)
    }

    /// Quitting closes everything, the pass-through included.
    func testShutdownClosesThePassThrough() async {
        let (supervisor, engine, proxy) = makeSupervisor(envVars: true)
        supervisor.mode = .forceOn
        await waitUntil { supervisor.isActive }
        supervisor.mode = .forceOff
        supervisor.shutdown()
        XCTAssertNil(supervisor.relayPort)
        XCTAssertFalse(engine.isRunning)
        XCTAssertGreaterThanOrEqual(proxy.unsets, 1)
    }

    /// The mode is the person's choice and outlives a relaunch; it used to live
    /// only in memory and came back as Automatic every time Lithe started.
    func testModeIsRememberedAcrossLaunches() {
        var config = AppConfig.default
        config.rules = []
        config.settings.runMode = .forceOff
        let store = ConfigStore(inMemory: config)
        let first = Supervisor(store: store, engine: FakeEngine(), proxy: FakeProxy())
        XCTAssertEqual(first.mode, .forceOff)

        first.mode = .forceOn
        XCTAssertEqual(store.config.settings.runMode, .forceOn)
        first.shutdown()

        let second = Supervisor(store: store, engine: FakeEngine(), proxy: FakeProxy())
        XCTAssertEqual(second.mode, .forceOn)
        second.shutdown()
    }

    /// A settings file from 1.0.0 has no mode in it: Automatic, as before.
    func testOldSettingsStartAutomatic() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(settings.runMode, .auto)
    }
}
