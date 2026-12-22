import AppKit
import CoreGraphics
import Foundation
import Observation

/// Takes a display out of the desktop without touching its cable: the MacBook's
/// own panel while the lid is open, or a monitor another computer needs.
///
/// macOS has no setting for this. SkyLight's display-enable switch takes a
/// display out of the desktop the way unplugging it would (`DisplayEnabler`).
///
/// Safety, in the order it matters:
///
/// - The last display in use is never turned off. That is checked against the
///   window server's own list right before the call, not a cached one.
/// - When no other display is left online — the monitor unplugged, switched off
///   — everything held off comes back at once, from the reconfiguration callback.
/// - Quitting brings them back. The change is also made for this app only, so the
///   window server is entitled to undo it by itself when the process goes away.
/// - A record goes to disk before a display goes off, so whatever a crash leaves
///   behind is undone on the next launch.
///
/// It is a state, not a preference: nothing is turned off again by itself when
/// a monitor is plugged in.
@MainActor
@Observable
final class DetachedDisplays {

    static let shared = DetachedDisplays()

    /// A display Lithe holds off, kept on disk for exactly as long.
    struct Record: Codable, Equatable, Identifiable {
        let displayID: CGDirectDisplayID
        let uuid: String
        /// Absent in records written before 1.2, which were only ever the
        /// built-in panel's.
        var name: String?
        var isExternal: Bool?

        var id: String { uuid }
        var isBuiltIn: Bool { isExternal != true }
    }

    private(set) var records: [Record] = []
    /// A call to the window server is in flight.
    private(set) var isBusy = false
    /// Displays whose last change did not take, by UUID.
    private(set) var failed: Set<String> = []

    var isBuiltInOff: Bool { records.contains(where: \.isBuiltIn) }
    var externals: [Record] { records.filter { !$0.isBuiltIn } }
    var builtInFailed: Bool { !failed.isDisjoint(with: builtInUUIDs) }

    /// Whether this system has the switch at all.
    var isAvailable: Bool { DisplayEnabler.isAvailable }

    /// Every built-in panel seen, so its failure can be told from a monitor's
    /// after it has left the list.
    @ObservationIgnored private var builtInUUIDs: Set<String> = []
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    /// Our own change sets off a burst of callbacks. For a moment after it, a
    /// panel still listed as lit is the old picture, not the system relighting it.
    @ObservationIgnored private var changedAt = Date.distantPast
    @ObservationIgnored private let fileURL: URL
    /// Where 1.0 and 1.1 kept the built-in panel's.
    @ObservationIgnored private let oldFileURL: URL

    private init() {
        fileURL = Self.fileURL("detached-displays.json")
        oldFileURL = Self.fileURL("builtin-display-off.json")
        CGDisplayRegisterReconfigurationCallback({ _, flags, _ in
            guard flags.contains(.removeFlag) || flags.contains(.addFlag)
                    || flags.contains(.disabledFlag) || flags.contains(.enabledFlag)
            else { return }
            Task { @MainActor in DetachedDisplays.shared.displaysChanged() }
        }, nil)
    }

    // MARK: Reading

    /// Whether the built-in panel's switch belongs on screen: it is lit, or
    /// Lithe holds it off.
    func isRelevant(_ screens: [ScreenInfo]) -> Bool {
        isBuiltInOff || screens.contains(where: \.isBuiltIn)
    }

    /// The built-in panel is lit, is not part of a mirror, and another display
    /// would be left to carry the desktop.
    func canTurnOffBuiltIn(_ screens: [ScreenInfo]) -> Bool {
        screens.contains(where: \.isBuiltIn) && whyNotBuiltIn(screens) == nil
    }

    /// Why the panel cannot be turned off right now, as a strings key.
    func whyNotBuiltIn(_ screens: [ScreenInfo]) -> String? {
        guard isAvailable else { return "builtin.unavailable" }
        guard let builtIn = screens.first(where: \.isBuiltIn) else { return nil }
        if Self.isMirrored(builtIn, in: screens) { return "builtin.mirrored" }
        guard screens.contains(where: { !$0.isBuiltIn && !$0.isMirrored }) else { return "builtin.needsExternal" }
        return nil
    }

    /// A monitor can go when it is not part of a mirror and another display
    /// stays.
    func canDetach(_ screen: ScreenInfo, among screens: [ScreenInfo]) -> Bool {
        isAvailable && !Self.isMirrored(screen, in: screens)
            && screens.contains { $0.uuid != screen.uuid && !$0.isMirrored }
    }

    private static func isMirrored(_ screen: ScreenInfo, in screens: [ScreenInfo]) -> Bool {
        screen.isMirrored || screens.contains { $0.mirrorSource == screen.displayID }
    }

    // MARK: Changing

    /// The built-in switch's setter.
    func setBuiltInOff(_ off: Bool, screens: [ScreenInfo]) {
        Task {
            if off, let builtIn = screens.first(where: \.isBuiltIn) {
                await turnOff(builtIn)
            } else if !off, let record = records.first(where: \.isBuiltIn) {
                await turnOn([record])
            }
        }
    }

    func turnOff(_ screen: ScreenInfo) async {
        guard !isBusy, isAvailable, !records.contains(where: { $0.uuid == screen.uuid }) else { return }
        failed.remove(screen.uuid)
        if screen.isBuiltIn { builtInUUIDs.insert(screen.uuid) }
        // Fresh from the window server: the list the panel was drawn from may
        // be a second old, and the monitor may have gone in that second.
        guard Self.hasOtherLitDisplay(than: screen.displayID) else {
            Log.display.error("detach: refused, nothing else would be left lit")
            failed.insert(screen.uuid)
            return
        }

        let record = Record(
            displayID: screen.displayID, uuid: screen.uuid,
            name: screen.name, isExternal: !screen.isBuiltIn
        )
        // Written first: a crash between the two must still leave a trace.
        guard save(records + [record]) else {
            failed.insert(screen.uuid)
            return
        }
        // Held before the call, so the callbacks the call itself sets off
        // already know the display is meant to be off.
        records.append(record)
        isBusy = true
        changedAt = Date()
        let displayID = screen.displayID
        let ok = await Watchdog.run(seconds: 8, fallback: false) {
            DisplayEnabler.set(displayID, enabled: false)
        }
        isBusy = false

        if !ok {
            // A timeout may still have gone through; whatever happened, put it back.
            await turnOn([record])
            failed.insert(screen.uuid)
        }
    }

    func turnOn(_ wanted: [Record]) async {
        guard !wanted.isEmpty, !isBusy else { return }
        isBusy = true
        changedAt = Date()
        for record in wanted {
            failed.remove(record.uuid)
            let candidates = Self.candidates(for: record)
            let ok = await Watchdog.run(seconds: 8, fallback: false) {
                // Every candidate is tried; enabling a display that is already on
                // does nothing.
                candidates.map { DisplayEnabler.set($0, enabled: true) }.contains(true)
            }
            if await Self.isBack(record, accepted: ok) {
                forget(record)
            } else {
                Log.display.error("detach: could not turn a display back on")
                failed.insert(record.uuid)
            }
        }
        isBusy = false
    }

    /// The window server taking the call is not yet a picture on the monitor,
    /// so a monitor is given a few seconds to show one. The built-in panel is
    /// taken at its word: with the lid closed it stays dark and is still back.
    private static func isBack(_ record: Record, accepted: Bool) async -> Bool {
        if isLit(record) { return true }
        guard accepted else { return false }
        guard !record.isBuiltIn else { return true }
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(250))
            if isLit(record) { return true }
        }
        return false
    }

    // MARK: Launch and exit

    /// A previous run left something off — a crash, a forced quit. Put it back.
    func recoverAtLaunch() {
        let saved = load()
        guard records.isEmpty, !saved.isEmpty else { return }
        Log.display.info("\(saved.count) display(s) left off by a previous run; turning them back on")
        records = saved
        builtInUUIDs.formUnion(saved.filter(\.isBuiltIn).map(\.uuid))
        Task {
            await turnOn(saved)
            // A monitor that has since been unplugged has nothing to come back
            // to, and the change ended with the run that made it.
            for record in externals where failed.contains(record.uuid) {
                failed.remove(record.uuid)
                forget(record)
            }
        }
    }

    /// On the way out. Synchronous, because the process is about to end, and
    /// bounded, because a wedged window server must not hold the quit forever.
    /// If it does not finish in time the record stays, and the next launch
    /// tries again.
    func restoreForExit() {
        let saved = records.isEmpty ? load() : records
        guard !saved.isEmpty else { return }
        let candidates = saved.flatMap(Self.candidates)
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            for displayID in candidates { _ = DisplayEnabler.set(displayID, enabled: true) }
            done.signal()
        }
        if done.wait(timeout: .now() + 3) == .success {
            saved.forEach(forget)
        }
    }

    // MARK: Following the displays

    private var hasOtherOnlineDisplay: Bool {
        let held = Set(records.flatMap(Self.candidates))
        return Self.displays(active: false).contains { !held.contains($0) }
    }

    private func displaysChanged() {
        guard !records.isEmpty else { return }
        // Nothing else left to show the desktop on: back now, not after a delay.
        if !hasOtherOnlineDisplay {
            Task { await turnOn(records) }
        }
        settleTask?.cancel()
        settleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.settle()
        }
    }

    /// Once the burst is over: bring everything back if nothing else is lit, or
    /// let go of what the system lit again by itself (some wakes do, and so does
    /// plugging a monitor in anew).
    private func settle() {
        guard !records.isEmpty, !isBusy else { return }
        if !hasOtherOnlineDisplay {
            Task { await turnOn(records) }
        } else if Date().timeIntervalSince(changedAt) > 5 {
            for record in records where Self.isLit(record) {
                Log.display.info("a detached display is lit again; forgetting that it was turned off")
                failed.remove(record.uuid)
                forget(record)
            }
        }
    }

    private func forget(_ record: Record) {
        records.removeAll { $0.uuid == record.uuid }
        if records.isEmpty {
            try? FileManager.default.removeItem(at: fileURL)
            try? FileManager.default.removeItem(at: oldFileURL)
        } else {
            _ = save(records)
        }
    }

    // MARK: Window server queries

    /// Another display that is drawing right now and is not a mirror of this one.
    private static func hasOtherLitDisplay(than displayID: CGDirectDisplayID) -> Bool {
        displays(active: true).contains { other in
            other != displayID && CGDisplayMirrorsDisplay(other) != displayID
        }
    }

    /// Online rather than active when asked for: a monitor that dozes off with
    /// the Mac must not bring the panel back.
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

    /// The display is part of the desktop again.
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
    private static func fileURL(_ name: String) -> URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? URL(fileURLWithPath: NSHomeDirectory())
        return base.appendingPathComponent("Lithe", isDirectory: true).appendingPathComponent(name)
    }

    private func save(_ list: [Record]) -> Bool {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try JSONEncoder().encode(list).write(to: fileURL, options: .atomic)
            return true
        } catch {
            Log.display.error("detach: record not written, not turning off: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    private func load() -> [Record] {
        let decoder = JSONDecoder()
        let list = (try? Data(contentsOf: fileURL)).flatMap { try? decoder.decode([Record].self, from: $0) } ?? []
        let old = (try? Data(contentsOf: oldFileURL)).flatMap { try? decoder.decode(Record.self, from: $0) }
        return list + [old].compactMap { $0 }.filter { record in !list.contains { $0.uuid == record.uuid } }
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
