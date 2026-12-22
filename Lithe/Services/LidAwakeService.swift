import AppKit
import Foundation
import IOKit.ps
import LitheUI
import Observation
import UserNotifications

/// Keeps the Mac awake with the lid closed, on battery too.
///
/// `CaffeineService` decides *when* (Stay awake is on and the option is
/// ticked); this does the root part. `pmset disablesleep 1` is the only thing
/// macOS honours with the lid shut on battery, and it outlives Lithe — a crash,
/// a reboot — so the way back is built first:
///
/// - The password that turns it on also starts a root watchdog
///   (`LidAwakePolicy.engageCommand`). It turns sleep back on when Lithe drops
///   a release file, when Lithe's process is gone, or when the battery falls
///   under the threshold. None of those need a second password, because by then
///   the lid may be closed.
/// - A record on disk says Lithe did it. At launch, a record with sleep still
///   disabled and nobody holding it is undone; without a record the setting is
///   the person's own and is never touched.
/// - Lithe also watches the battery itself, to say what happened.
@MainActor
@Observable
final class LidAwake {

    static let shared = LidAwake()

    enum Phase: Equatable {
        case off
        /// The password dialog is up.
        case engaging
        case on
        /// Waiting for the watchdog to give sleep back.
        case releasing
        /// Still disabled and nothing of Lithe's will undo it on its own.
        case stuck
    }

    private(set) var phase: Phase = .off
    /// The last thing worth saying that the switch alone does not show.
    private(set) var notice: String?

    /// Battery percentage under which sleep is given back. Fixed while engaged:
    /// the watchdog was started with it.
    var threshold: Int {
        didSet { defaults.set(threshold, forKey: Self.thresholdKey) }
    }

    /// Sleep is, or may still be, disabled by Lithe.
    var isEngaged: Bool { phase == .on || phase == .releasing || phase == .stuck }
    var isBusy: Bool { phase == .engaging || phase == .releasing }

    /// Told when turning it on did not happen — the password was refused or the
    /// command failed — so the preference can follow instead of showing a
    /// switch that is on for nothing.
    @ObservationIgnored var onRefused: (() -> Void)?

    @ObservationIgnored private var wanted = false
    @ObservationIgnored private var session: Record?
    @ObservationIgnored private var monitor: Task<Void, Never>?
    /// Run once a password revert has gone through.
    @ObservationIgnored private var afterRevert: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    private static let thresholdKey = "lidAwakeThreshold"

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.integer(forKey: Self.thresholdKey)
        threshold = LidAwakePolicy.thresholds.contains(saved) ? saved : LidAwakePolicy.defaultThreshold
    }

    // MARK: Control

    /// What `CaffeineService` wants. Idempotent; the work happens only on a change.
    func want(_ on: Bool) {
        wanted = on
        reconcile()
    }

    /// Undoes it with a password, for when the watchdog is gone.
    func revertNow() {
        revert(prompt: L10n.t("lid.prompt.revert"))
    }

    /// On the way out. The watchdog would see Lithe gone within seconds anyway;
    /// the release file makes it certain, including for a dialog still waiting
    /// for its password.
    func prepareForQuit() {
        guard let session else { return }
        FileManager.default.createFile(atPath: session.releaseFile.path, contents: nil)
    }

    /// Asks for notifications once sleep really is off, not at first launch and
    /// not on top of the password dialog. macOS asks only the first time.
    private func prepareNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // MARK: Launch

    /// A record left from an earlier run: that run did not end cleanly.
    func recoverAtLaunch() {
        guard let record = Self.readRecord() else {
            Self.sweepReleaseFiles()
            return
        }
        // A second Lithe — a build from `dist` next to the installed one —
        // still holding it is not a leftover.
        let ownerAlive = record.pid != getpid()
            && NSRunningApplication(processIdentifier: record.pid)?.bundleIdentifier == Bundle.main.bundleIdentifier
        guard !ownerAlive else { return }

        phase = .releasing
        Task { [weak self] in
            // A watchdog that outlived its Lithe looks every two seconds and
            // lets go by itself; give it that turn before asking for a password.
            try? await Task.sleep(for: .seconds(5))
            let disabled = await Self.readSleepDisabled()
            self?.recovered(
                LidAwakePolicy.recovery(hasRecord: true, ownerAlive: false, sleepDisabled: disabled),
                record: record
            )
        }
    }

    private func recovered(_ recovery: LidAwakePolicy.Recovery, record: Record) {
        switch recovery {
        case .forget:
            Self.dropRecord()
            Self.sweepReleaseFiles()
            phase = .off
            reconcile()
        case .revert:
            session = record
            phase = .stuck
            afterRevert = { [weak self] in self?.notice = L10n.t("lid.notice.recovered") }
            revert(prompt: L10n.t("lid.prompt.recover"))
        case .nothing:
            // pmset could not be read: keep the record and look again next time.
            phase = .off
            reconcile()
        }
    }

    // MARK: State machine

    private func reconcile() {
        switch phase {
        case .off where wanted: engage()
        case .on where !wanted: release()
        default: break
        }
    }

    private func engage() {
        let power = PowerReading.current()
        if LidAwakePolicy.shouldLetGo(onBattery: power.onBattery, percent: power.percent, threshold: threshold) {
            notice = L10n.t("lid.notice.lowBattery")
            return
        }
        let record = Record(session: UUID().uuidString, pid: getpid())
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: record.releaseFile)
            // Written before the password, not after: if Lithe dies with the
            // dialog up and the password is typed anyway, the next launch still
            // knows whose setting it is.
            try JSONEncoder().encode(record).write(to: Self.recordFile, options: .atomic)
        } catch {
            refuse(L10n.t("lid.notice.failed", error.localizedDescription))
            return
        }

        session = record
        phase = .engaging
        notice = nil
        let threshold = threshold
        let releaseFile = record.releaseFile.path
        let prompt = L10n.t("lid.prompt.engage")
        runAdmin({
            // The watchdog compares what `ps` says about Lithe, so the name is
            // taken from `ps` too: a path through a symlink would otherwise
            // never match, and sleep would come back two seconds in.
            let listed = Shell.result("/bin/ps", ["-p", "\(record.pid)", "-o", "comm="])
                .trimmingCharacters(in: .newlines)
            let executable = listed.isEmpty ? (Bundle.main.executablePath ?? "") : listed
            return LidAwakePolicy.adminScript(
                command: LidAwakePolicy.engageCommand(LidAwakePolicy.Watch(
                    pid: record.pid,
                    executable: executable,
                    releaseFile: releaseFile,
                    threshold: threshold
                )),
                prompt: prompt
            )
        }) { [weak self] outcome in
            self?.engaged(outcome)
        }
    }

    /// Off the main thread, and off Swift's own thread pool as well: the
    /// password dialog can stay up for minutes, and a pool thread blocked that
    /// long is one fewer for everything else.
    private func runAdmin(
        _ script: @escaping @Sendable () -> String,
        then handle: @escaping @Sendable @MainActor (AdminScript.Outcome) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = AdminScript.run(script())
            Task { @MainActor in handle(outcome) }
        }
    }

    private func engaged(_ outcome: AdminScript.Outcome) {
        switch outcome {
        case .done:
            phase = .on
            startMonitor()
            prepareNotifications()
            // Stay awake may have been switched off while the dialog was up.
            reconcile()
        case .cancelled:
            Self.dropRecord()
            session = nil
            phase = .off
            refuse(L10n.t("lid.notice.declined"))
        case .failed(let message):
            Self.dropRecord()
            session = nil
            phase = .off
            refuse(L10n.t("lid.notice.failed", message))
        }
    }

    private func refuse(_ message: String) {
        wanted = false
        notice = message
        onRefused?()
    }

    /// No password: the watchdog does it. Then `pmset -g` is read until sleep is
    /// back, so the badge goes away only when it is true.
    private func release() {
        guard let session else {
            phase = .off
            return
        }
        phase = .releasing
        stopMonitor()
        FileManager.default.createFile(atPath: session.releaseFile.path, contents: nil)
        Task { [weak self] in
            let back = await Self.waitForSleepAllowed(timeout: 12)
            self?.released(back)
        }
    }

    private func released(_ back: Bool) {
        if back {
            Self.dropRecord()
            session = nil
            phase = .off
            reconcile()
        } else {
            phase = .stuck
            notice = L10n.t("lid.notice.stuck")
        }
    }

    private func revert(prompt: String) {
        guard phase == .stuck || phase == .on else { return }
        phase = .releasing
        stopMonitor()
        let script = LidAwakePolicy.adminScript(command: LidAwakePolicy.releaseCommand(), prompt: prompt)
        runAdmin({ script }) { [weak self] outcome in
            self?.reverted(outcome)
        }
    }

    private func reverted(_ outcome: AdminScript.Outcome) {
        let afterwards = afterRevert
        afterRevert = nil
        switch outcome {
        case .done:
            // A watchdog of this session may still be alive; the file tells it
            // to stop rather than wait for Lithe to quit.
            if let session {
                FileManager.default.createFile(atPath: session.releaseFile.path, contents: nil)
            }
            Self.dropRecord()
            session = nil
            phase = .off
            notice = nil
            afterwards?()
            reconcile()
        case .cancelled:
            phase = .stuck
            notice = L10n.t("lid.notice.stuck")
        case .failed(let message):
            phase = .stuck
            notice = L10n.t("lid.notice.failed", message)
        }
    }

    // MARK: Battery

    private func startMonitor() {
        monitor?.cancel()
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled, let self else { return }
                await check()
            }
        }
    }

    private func stopMonitor() {
        monitor?.cancel()
        monitor = nil
    }

    private func check() async {
        guard phase == .on else { return }
        let power = PowerReading.current()
        if LidAwakePolicy.shouldLetGo(onBattery: power.onBattery, percent: power.percent, threshold: threshold) {
            // Not wanted again until Stay awake is next switched on: the
            // battery will not have recovered by the next turn of the loop.
            wanted = false
            notice = L10n.t("lid.notice.released")
            notify(L10n.t("lid.notify.title"), L10n.t("lid.notify.body", power.percent ?? 0))
            release()
            return
        }
        // The watchdog may have let go on its own — its battery reading ran
        // ahead of this one, or someone ran pmset by hand.
        if await Self.readSleepDisabled() == false, phase == .on {
            stopMonitor()
            Self.dropRecord()
            session = nil
            wanted = false
            phase = .off
            notice = L10n.t("lid.notice.lost")
        }
    }

    private func notify(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: "lithe.lidAwake", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    // MARK: Reading pmset

    nonisolated static func readSleepDisabled() async -> Bool? {
        await Task.detached {
            LidAwakePolicy.sleepDisabled(inPmsetOutput: Shell.result("/usr/bin/pmset", ["-g"]))
        }.value
    }

    nonisolated private static func waitForSleepAllowed(timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if await readSleepDisabled() == false { return true }
            try? await Task.sleep(for: .seconds(1))
        }
        return await readSleepDisabled() == false
    }

    // MARK: Files

    /// Written while Lithe holds sleep off. Its presence at launch means the
    /// last session did not end cleanly.
    private struct Record: Codable {
        let session: String
        let pid: Int32

        var releaseFile: URL {
            LidAwake.folder.appendingPathComponent("release-\(session)")
        }
    }

    nonisolated private static var folder: URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? URL(fileURLWithPath: NSHomeDirectory())
        return base
            .appendingPathComponent("Lithe", isDirectory: true)
            .appendingPathComponent("LidAwake", isDirectory: true)
    }

    nonisolated private static var recordFile: URL {
        folder.appendingPathComponent("record.json")
    }

    private static func readRecord() -> Record? {
        guard let data = try? Data(contentsOf: recordFile) else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }

    private static func dropRecord() {
        try? FileManager.default.removeItem(at: recordFile)
    }

    /// Release files are left in place after use — a watchdog that has not
    /// looked yet still needs its own — and cleared at the next launch, when
    /// every earlier watchdog has lost its Lithe and stopped.
    private static func sweepReleaseFiles() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name.hasPrefix("release-") {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }
}

// MARK: - Power source

/// The battery as `IOPowerSources` reports it: no process started, cheap
/// enough for a loop.
struct PowerReading {
    let onBattery: Bool
    let percent: Int?

    static func current() -> PowerReading {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return PowerReading(onBattery: false, percent: nil)
        }
        let providing = IOPSGetProvidingPowerSourceType(blob).map { $0.takeUnretainedValue() as String }
        var percent: Int?
        if let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for source in sources {
                guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                      (info[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                      let capacity = info[kIOPSCurrentCapacityKey] as? Int,
                      let max = info[kIOPSMaxCapacityKey] as? Int, max > 0
                else { continue }
                percent = Int((Double(capacity) / Double(max) * 100).rounded())
                break
            }
        }
        return PowerReading(onBattery: providing == kIOPSBatteryPowerValue, percent: percent)
    }
}

// MARK: - Administrator commands

/// Runs AppleScript in a separate `osascript`, the way the repairs do:
/// `NSAppleScript` is main-thread only, and this blocks until the password
/// dialog is answered. Call it off the main thread.
///
/// The password never reaches Lithe: the system shows its own dialog.
enum AdminScript {

    enum Outcome: Sendable {
        case done
        /// The dialog was closed (AppleScript error -128): a decision, not a failure.
        case cancelled
        case failed(String)
    }

    nonisolated static func run(_ source: String) -> Outcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        do { try process.run() } catch { return .failed(error.localizedDescription) }

        let data = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus != 0 else { return .done }

        let message = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if message.contains("(-128)") { return .cancelled }
        return .failed(String(message.prefix(200)))
    }
}
