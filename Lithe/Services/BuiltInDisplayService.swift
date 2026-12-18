import AppKit
import CoreGraphics
import Foundation
import Observation

/// Turns the MacBook's own panel off while the lid is open and another display
/// is in use: what closing the lid does, without closing it.
///
/// macOS has no setting for this. SkyLight's display-enable switch takes a
/// display out of the desktop the way unplugging it would (`DisplayEnabler`).
///
/// Safety, in the order it matters:
///
/// - The last display in use is never turned off. That is checked against the
///   window server's own list right before the call, not a cached one.
/// - When no other display is left online — the monitor unplugged, switched off
///   — the panel comes back at once, from the reconfiguration callback.
/// - Quitting brings it back. The change is also made for this app only, so the
///   window server is entitled to undo it by itself when the process goes away.
/// - A record goes to disk before the panel goes off, so whatever a crash leaves
///   behind is undone on the next launch.
///
/// The switch is a state, not a preference: it is not turned back on by itself
/// when a monitor is plugged in again.
@MainActor
@Observable
final class BuiltInDisplayService {

    static let shared = BuiltInDisplayService()

    /// The panel Lithe holds off, kept on disk for exactly as long.
    struct Record: Codable, Equatable {
        let displayID: CGDirectDisplayID
        let uuid: String
    }

    private(set) var record: Record?
    /// A call to the window server is in flight.
    private(set) var isBusy = false
    /// The last change did not take.
    private(set) var failed = false

    var isOff: Bool { record != nil }

    /// Whether this system has the switch at all.
    var isAvailable: Bool { DisplayEnabler.isAvailable }

    @ObservationIgnored private var settleTask: Task<Void, Never>?
    /// Our own change sets off a burst of callbacks. For a moment after it, a
    /// panel still listed as lit is the old picture, not the system relighting it.
    @ObservationIgnored private var changedAt = Date.distantPast
    @ObservationIgnored private let fileURL: URL

    private init() {
        fileURL = Self.defaultFileURL()
        CGDisplayRegisterReconfigurationCallback({ _, flags, _ in
            guard flags.contains(.removeFlag) || flags.contains(.addFlag)
                    || flags.contains(.disabledFlag) || flags.contains(.enabledFlag)
            else { return }
            Task { @MainActor in BuiltInDisplayService.shared.displaysChanged() }
        }, nil)
    }

    // MARK: Reading

    /// Whether the switch belongs on screen: a built-in panel that is lit, or
    /// one Lithe holds off.
    func isRelevant(_ screens: [ScreenInfo]) -> Bool {
        isOff || screens.contains(where: \.isBuiltIn)
    }

    /// The built-in panel is lit, is not part of a mirror, and another display
    /// would be left to carry the desktop.
    func canTurnOff(_ screens: [ScreenInfo]) -> Bool {
        whyNot(screens) == nil
    }

    /// Why the panel cannot be turned off right now, as a strings key.
    func whyNot(_ screens: [ScreenInfo]) -> String? {
        guard isAvailable else { return "builtin.unavailable" }
        guard let builtIn = screens.first(where: \.isBuiltIn) else { return nil }
        if builtIn.isMirrored || screens.contains(where: { $0.mirrorSource == builtIn.displayID }) {
            return "builtin.mirrored"
        }
        guard screens.contains(where: { !$0.isBuiltIn && !$0.isMirrored }) else { return "builtin.needsExternal" }
        return nil
    }

    // MARK: Changing

    /// The switch's setter.
    func setOff(_ off: Bool, screens: [ScreenInfo]) {
        failed = false
        Task {
            if off, let builtIn = screens.first(where: \.isBuiltIn) {
                await turnOff(builtIn)
            } else if !off {
                await turnOn()
            }
        }
    }

    func turnOff(_ screen: ScreenInfo) async {
        guard screen.isBuiltIn, !isOff, !isBusy, isAvailable else { return }
        // Fresh from the window server: the list the panel was drawn from may
        // be a second old, and the monitor may have gone in that second.
        guard Self.hasOtherLitDisplay(than: screen.displayID) else {
            Log.display.error("built-in display: refused, nothing else would be left lit")
            failed = true
            return
        }

        let record = Record(displayID: screen.displayID, uuid: screen.uuid)
        // Written first: a crash between the two must still leave a trace.
        guard save(record) else {
            failed = true
            return
        }
        // Held before the call, so the callbacks the call itself sets off
        // already know the panel is meant to be off.
        self.record = record
        isBusy = true
        changedAt = Date()
        let displayID = screen.displayID
        let ok = await Watchdog.run(seconds: 8, fallback: false) {
            DisplayEnabler.set(displayID, enabled: false)
        }
        isBusy = false
        failed = !ok

        if !ok {
            // A timeout may still have gone through; whatever happened, put it back.
            await turnOn()
        }
    }

    func turnOn() async {
        guard let record = record ?? load(), !isBusy else { return }
        self.record = record
        isBusy = true
        changedAt = Date()
        let candidates = Self.candidates(for: record)
        let ok = await Watchdog.run(seconds: 8, fallback: false) {
            // Every candidate is tried; enabling a display that is already on
            // does nothing.
            candidates.map { DisplayEnabler.set($0, enabled: true) }.contains(true)
        }
        isBusy = false

        if ok || Self.isLit(record) {
            forget()
        } else {
            Log.display.error("built-in display: could not turn it back on")
            failed = true
        }
    }

    // MARK: Launch and exit

    /// A previous run left the panel off — a crash, a forced quit. Put it back.
    func recoverAtLaunch() {
        guard record == nil, let saved = load() else { return }
        Log.display.info("built-in display was left off by a previous run; turning it back on")
        record = saved
        Task { await turnOn() }
    }

    /// On the way out. Synchronous, because the process is about to end, and
    /// bounded, because a wedged window server must not hold the quit forever.
    /// If it does not finish in time the record stays, and the next launch
    /// tries again.
    func restoreForExit() {
        guard let record = record ?? load() else { return }
        let candidates = Self.candidates(for: record)
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            for displayID in candidates { _ = DisplayEnabler.set(displayID, enabled: true) }
            done.signal()
        }
        if done.wait(timeout: .now() + 3) == .success {
            forget()
        }
    }

    // MARK: Following the displays

    private func displaysChanged() {
        guard let record else { return }
        // Nothing else left to show the desktop on: back now, not after a delay.
        if !Self.hasOtherOnlineDisplay(than: record.displayID) {
            Task { await turnOn() }
        }
        settleTask?.cancel()
        settleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.settle()
        }
    }

    /// Once the burst is over: bring the panel back if it is alone, or let go of
    /// the record if the system lit it again by itself (some wakes do).
    private func settle() {
        guard let record, !isBusy else { return }
        if !Self.hasOtherOnlineDisplay(than: record.displayID) {
            Task { await turnOn() }
        } else if Date().timeIntervalSince(changedAt) > 5, Self.isLit(record) {
            Log.display.info("built-in display is lit again; forgetting that it was turned off")
            forget()
        }
    }

    private func forget() {
        record = nil
        try? FileManager.default.removeItem(at: fileURL)
    }

    // MARK: Window server queries

    /// Another display that is drawing right now and is not a mirror of this one.
    private static func hasOtherLitDisplay(than displayID: CGDirectDisplayID) -> Bool {
        displays(active: true).contains { other in
            other != displayID && CGDisplayMirrorsDisplay(other) != displayID
        }
    }

    /// Another display still connected, asleep or not. Online rather than active:
    /// a monitor that dozes off with the Mac must not bring the panel back.
    private static func hasOtherOnlineDisplay(than displayID: CGDirectDisplayID) -> Bool {
        displays(active: false).contains { $0 != displayID }
    }

    private static func displays(active: Bool) -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        let read = active ? CGGetActiveDisplayList : CGGetOnlineDisplayList
        guard read(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard read(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    /// The saved ID, and the one the UUID resolves to now if that differs.
    private static func candidates(for record: Record) -> [CGDirectDisplayID] {
        var ids = [record.displayID]
        if let current = ScreenInfo.displayID(forUUID: record.uuid), current != record.displayID {
            ids.append(current)
        }
        return ids
    }

    /// The panel is part of the desktop again.
    private static func isLit(_ record: Record) -> Bool {
        let ids = Set(candidates(for: record))
        let drawn = NSScreen.screens.contains { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return false }
            return ids.contains(number.uint32Value)
        }
        return drawn && ids.contains { CGDisplayIsActive($0) != 0 }
    }

    // MARK: The record

    /// Next to the profiles.
    private static func defaultFileURL() -> URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? URL(fileURLWithPath: NSHomeDirectory())
        return base
            .appendingPathComponent("Lithe", isDirectory: true)
            .appendingPathComponent("builtin-display-off.json")
    }

    private func save(_ record: Record) -> Bool {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try JSONEncoder().encode(record).write(to: fileURL, options: .atomic)
            return true
        } catch {
            Log.display.error("built-in display: record not written, not turning off: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    private func load() -> Record? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }
}

// MARK: - The private switch

/// SkyLight's switch for whether a display is part of the desktop.
///
/// Looked up at run time rather than linked: newer systems export it as
/// `SLSConfigureDisplayEnabled`, older ones as `CGSConfigureDisplayEnabled`
/// (re-exported through CoreGraphics), and a system with neither should cost
/// this one switch, not the launch.
///
/// Like `CGSConfigureDisplayMode`, it records into an open configuration
/// transaction: the first argument is the `CGDisplayConfigRef` from
/// `CGBeginDisplayConfiguration`, not a connection ID.
enum DisplayEnabler {

    private typealias Configure = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> Int32

    private static let configure: Configure? = {
        let images = [
            "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
            "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
        ]
        for path in images {
            guard let handle = dlopen(path, RTLD_NOW) else { continue }
            for name in ["SLSConfigureDisplayEnabled", "CGSConfigureDisplayEnabled"] {
                if let symbol = dlsym(handle, name) {
                    return unsafeBitCast(symbol, to: Configure.self)
                }
            }
        }
        return nil
    }()

    static var isAvailable: Bool { configure != nil }

    /// Blocking window server IPC: call it through `Watchdog` or off the main
    /// thread.
    ///
    /// Committed for this app only: the window server may undo it when Lithe
    /// goes away, and it is never written into the saved arrangement, so no
    /// restart can come back with a dark panel.
    static func set(_ displayID: CGDirectDisplayID, enabled: Bool) -> Bool {
        guard let configure else { return false }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            Log.display.error("CGBeginDisplayConfiguration failed")
            return false
        }
        let status = configure(config, displayID, enabled)
        guard status == 0 else {
            Log.display.error("display enable(\(enabled)) refused (\(status)) for \(displayID)")
            CGCancelDisplayConfiguration(config)
            return false
        }
        let complete = CGCompleteDisplayConfiguration(config, .forAppOnly)
        guard complete == .success else {
            Log.display.error("CGCompleteDisplayConfiguration failed (\(complete.rawValue)) for \(displayID)")
            return false
        }
        return true
    }
}
