import AppKit
import CoreGraphics
import Foundation
import Observation
import LitheUI

/// What keeping and undoing mean for a change that was more than a mode
/// switch. The confirm-or-revert countdown in `DisplayCenter` calls these
/// instead of putting a mode back.
struct RevertHooks {
    /// The person said the picture is fine.
    let keep: @MainActor () -> Void
    /// The countdown ran out, or the person asked to undo.
    let undo: @MainActor () async -> Void
    /// The change on trial is which way round the display is.
    var isRotation = false
}

/// HiDPI for a display macOS offers none on, by way of a virtual display.
///
/// macOS decides per panel which HiDPI modes exist, and on most 1440p and 1080p
/// monitors the answer is "none worth having". It does not limit virtual
/// displays the same way. So Lithe creates one (`CGVirtualDisplay`, the private
/// class behind AirPlay and Sidecar displays) whose modes include the wanted
/// size at 2×, puts it in that mode, and mirrors the physical panel to it. The
/// desktop is drawn into the doubled backing store and the panel shows it
/// scaled down onto its own pixel grid.
///
/// Three things keep this from stranding someone in front of a black screen:
/// the mirror is set for the session only, so it cannot outlive Lithe; turning
/// it on arms the same 15-second confirm-or-revert countdown a risky mode
/// change gets; and it is remembered for the arrangement only once confirmed.
@MainActor
@Observable
final class VirtualDisplayService {

    @MainActor static let shared = VirtualDisplayService()

    /// One virtual display standing in for a physical panel.
    struct Session {
        let physicalUUID: String
        let physicalName: String
        let target: VirtualHiDPI.Size
        /// The display exists for exactly as long as this object does.
        let display: CGVirtualDisplay
        /// The panel's mode before Lithe moved it onto its own pixel grid for
        /// mirroring; nil when it was there already. Put back on the way out.
        let replacedMode: ScreenMode?

        var virtualID: CGDirectDisplayID { display.displayID }
    }

    /// Live virtual displays, by the UUID of the panel they stand in for.
    private(set) var sessions: [String: Session] = [:]
    /// Panels whose virtual display is being set up or taken down.
    private(set) var busy: Set<String> = []
    /// Last failure per panel, shown under its switch.
    private(set) var errors: [String: String] = [:]

    /// Vendor number of every virtual display Lithe makes. Bit 15 is set, which
    /// no EDID manufacturer code can have, so a real monitor never matches it.
    nonisolated static let vendorID: UInt32 = 0xE4A1

    /// Created but not yet in `sessions` — already online, already able to
    /// trigger a reconfiguration.
    @ObservationIgnored private var inFlight: Set<CGDirectDisplayID> = []
    @ObservationIgnored private var lastLayout: DisplaySetKey?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var isRestoring = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        /// `[layout key: [Saved]]` as JSON.
        static let saved = "virtualHiDPI.saved"
        /// Set while a restore is running. Still set at launch means the last
        /// one never finished.
        static let restoring = "virtualHiDPI.restoring"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The private classes are weakly linked; a macOS without them hides the
    /// feature rather than crashing on first use.
    nonisolated static var isAvailable: Bool {
        ["CGVirtualDisplay", "CGVirtualDisplayDescriptor", "CGVirtualDisplaySettings", "CGVirtualDisplayMode"]
            .allSatisfy { NSClassFromString($0) != nil }
    }

    // MARK: Queries

    func session(for screen: ScreenInfo) -> Session? { sessions[screen.uuid] }

    func isBusy(_ screen: ScreenInfo) -> Bool { busy.contains(screen.uuid) }

    func error(for screen: ScreenInfo) -> String? { errors[screen.uuid] }

    /// One of Lithe's own virtual displays.
    func isVirtual(_ screen: ScreenInfo) -> Bool {
        screen.vendorID == Self.vendorID
            || inFlight.contains(screen.displayID)
            || sessions.values.contains { $0.virtualID == screen.displayID }
    }

    /// The panel a virtual display stands in for.
    func physicalName(forVirtual screen: ScreenInfo) -> String? {
        sessions.values.first { $0.virtualID == screen.displayID }?.physicalName
    }

    /// Sizes worth offering for a display, and the ones among them macOS does
    /// not already offer as HiDPI — hidden SkyLight modes count as offered,
    /// since Lithe's own resolution menu can reach them.
    func targets(among modes: [ScreenMode]) -> (all: [VirtualHiDPI.Size], missing: [VirtualHiDPI.Size]) {
        guard let panel = ModeService.panelPixelSize(among: modes) else { return ([], []) }
        let all = VirtualHiDPI.candidates(forPanel: .init(width: panel.width, height: panel.height))
        let offered = Set(
            modes
                .filter { $0.isHiDPI && !$0.isHidden && !$0.isStretched && !$0.isTelevision }
                .map { VirtualHiDPI.Size(width: $0.width, height: $0.height) }
        )
        return (all, VirtualHiDPI.missing(from: all, offered: offered))
    }

    // MARK: Lifecycle

    /// Starts watching the display list and, once the desktop has settled after
    /// login, brings back what was kept for this arrangement.
    func start() {
        guard !started, Self.isAvailable else { return }
        started = true
        registerForReconfiguration()
        // Escape hatch for a kept setting that now comes up black: holding
        // Shift while Lithe launches skips the restore for this session.
        let skipRestore = NSEvent.modifierFlags.contains(.shift)
        if skipRestore { Log.display.info("virtual HiDPI: Shift held at launch, not restoring") }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !skipRestore else { return }
            await self?.restoreForCurrentLayout()
        }
    }

    /// Takes every virtual display down with its mirror undone, so quitting
    /// leaves the panels as they were. Each wait is capped: a wedged window
    /// server must not keep the app from quitting.
    func shutdown() {
        for session in sessions.values {
            guard let physicalID = onlineID(for: session.physicalUUID) else { continue }
            let virtualID = session.virtualID
            let restoring = session.replacedMode
            let done = DispatchSemaphore(value: 0)
            DispatchQueue.global(qos: .userInitiated).async {
                _ = Self.unmirror(physicalID, from: virtualID, restoring: restoring)
                done.signal()
            }
            _ = done.wait(timeout: .now() + 2)
        }
        sessions.removeAll()
    }

    // MARK: Switching

    /// Creates the virtual display, mirrors the panel to it and arms the
    /// countdown. Remembered for this arrangement only once confirmed.
    func turnOn(_ screen: ScreenInfo, target: VirtualHiDPI.Size) async {
        await enable(screen, target: target, confirm: true)
    }

    func turnOff(_ screen: ScreenInfo) async {
        let center = DisplayCenter.shared
        if let pending = center.pendingRevert, pending.screenUUID == screen.uuid, pending.hooks != nil {
            // Still unconfirmed: the countdown's own undo is the way out, and it
            // also clears the banner.
            await center.revertPendingMode()
        } else {
            await disable(screen.uuid)
            center.refreshNow()
        }
        forget(screen.uuid)
    }

    @discardableResult
    private func enable(_ screen: ScreenInfo, target: VirtualHiDPI.Size, confirm: Bool) async -> Bool {
        let uuid = screen.uuid
        guard sessions[uuid] == nil, !busy.contains(uuid), !screen.isBuiltIn, !isVirtual(screen) else {
            return false
        }
        // Someone else's mirror. Rearranging it is not this switch's business.
        guard !screen.isMirrored else { return fail(uuid, "vhidpi.error.mirrored") }

        busy.insert(uuid)
        defer { busy.remove(uuid) }
        errors[uuid] = nil

        let physicalID = screen.displayID
        let modes = ModeService.modes(for: physicalID)
        let previous = ModeService.current(for: physicalID)
        let rate = previous.map { $0.refreshRate.rounded() } ?? 0
        let refreshRate = rate > 0 ? rate : 60

        guard let display = makeDisplay(for: screen, target: target, refreshRate: refreshRate) else {
            return fail(uuid, "vhidpi.error.create")
        }
        let virtualID = display.displayID
        inFlight.insert(virtualID)
        defer { inFlight.remove(virtualID) }

        // On every failure below, `display` going out of scope is what removes
        // the virtual display again.
        guard let virtualMode = await waitForMode(target, on: virtualID, refreshRate: refreshRate) else {
            return fail(uuid, "vhidpi.error.mode")
        }

        let panelMode = Self.panelGridMode(among: modes, current: previous)
        let origin = CGDisplayBounds(physicalID).origin
        // The window server can refuse the one-transaction setup (1010,
        // invalid operation) while the new display is still settling, or when
        // the panel's own mode change rides in the same transaction. Seen live:
        // two refusals in a row, then success. So: one full try, then retries
        // that do it step by step after a short wait.
        var mirrored = false
        for attempt in 0..<3 {
            if attempt > 0 {
                Log.display.warning("virtual HiDPI: mirror attempt \(attempt, privacy: .public) refused, retrying in steps")
                try? await Task.sleep(for: .milliseconds(400 * attempt))
            }
            mirrored = await Watchdog.run(seconds: 12, fallback: false) {
                attempt == 0
                    ? Self.mirror(physicalID, onto: virtualID, virtualMode: virtualMode, panelMode: panelMode, origin: origin)
                    : Self.mirrorInSteps(physicalID, onto: virtualID, virtualMode: virtualMode,
                                         panelMode: panelMode, previous: previous, origin: origin)
            }
            if mirrored { break }
        }
        guard mirrored else { return fail(uuid, "vhidpi.error.mirror") }

        sessions[uuid] = Session(
            physicalUUID: uuid,
            physicalName: screen.name,
            target: target,
            display: display,
            replacedMode: panelMode == nil ? nil : previous
        )
        Log.display.info("virtual HiDPI on for \(screen.name, privacy: .public): \(target.description, privacy: .public)")

        let center = DisplayCenter.shared
        center.refreshNow()
        if confirm {
            let applied = ModeService.current(for: virtualID) ?? virtualMode
            center.armRevert(
                screen: screen,
                previous: previous ?? applied,
                applied: applied,
                hooks: RevertHooks(
                    keep: { [weak self] in self?.remember(uuid, target: target) },
                    undo: { [weak self] in await self?.disable(uuid) }
                )
            )
        }
        return true
    }

    /// Undoes the mirror and lets the virtual display go. What was kept for
    /// the arrangement stays kept; `turnOff` is the one that forgets.
    private func disable(_ uuid: String) async {
        guard let session = sessions[uuid] else { return }
        busy.insert(uuid)
        defer { busy.remove(uuid) }

        if let physicalID = onlineID(for: uuid) {
            let virtualID = session.virtualID
            let restoring = session.replacedMode
            let ok = await Watchdog.run(seconds: 12, fallback: false) {
                Self.unmirror(physicalID, from: virtualID, restoring: restoring)
            }
            if !ok {
                // Releasing the display below still ends the mirror: macOS drops
                // a mirror whose source has gone.
                Log.display.error("virtual HiDPI: unmirror failed, releasing the display anyway")
            }
        }
        sessions[uuid] = nil
        Log.display.info("virtual HiDPI off for \(session.physicalName, privacy: .public)")
    }

    private func fail(_ uuid: String, _ key: String) -> Bool {
        errors[uuid] = L10n.t(key)
        Log.display.error("virtual HiDPI: \(key, privacy: .public)")
        return false
    }

    // MARK: The virtual display

    private func makeDisplay(
        for screen: ScreenInfo,
        target: VirtualHiDPI.Size,
        refreshRate: Double
    ) -> CGVirtualDisplay? {
        let backing = target.backing
        let serial = VirtualHiDPI.stableSerial(for: screen.uuid)

        let descriptor = CGVirtualDisplayDescriptor()
        descriptor.setDispatchQueue(DispatchQueue.main)
        descriptor.name = "\(screen.name) HiDPI"
        descriptor.maxPixelsWide = UInt32(backing.width)
        descriptor.maxPixelsHigh = UInt32(backing.height)
        // The panel's own size, so the virtual display reports the same density.
        let millimetres = CGDisplayScreenSize(screen.displayID)
        descriptor.sizeInMillimeters = millimetres.width > 0
            ? millimetres
            // No size in the EDID: about 100 ppi, an ordinary desktop monitor.
            : CGSize(width: Double(target.width) * 0.25, height: Double(target.height) * 0.25)
        descriptor.vendorID = Self.vendorID
        descriptor.productID = serial & 0xFFFF
        descriptor.serialNum = serial
        // sRGB primaries, D65 white.
        descriptor.redPrimary = CGPoint(x: 0.640, y: 0.330)
        descriptor.greenPrimary = CGPoint(x: 0.300, y: 0.600)
        descriptor.bluePrimary = CGPoint(x: 0.150, y: 0.060)
        descriptor.whitePoint = CGPoint(x: 0.3127, y: 0.3290)
        descriptor.terminationHandler = { [weak self] _, display in
            let id = display.displayID
            // Delivered on the queue set above.
            MainActor.assumeIsolated { self?.displayTerminated(id) }
        }

        guard let display = CGVirtualDisplay(descriptor: descriptor),
              display.displayID != kCGNullDirectDisplay
        else { return nil }

        // The doubled size is what the 2× mode draws into. The plain size is
        // there in case a macOS reads the list as points rather than pixels;
        // the mode is picked by its logical size afterwards either way. A high
        // refresh rate is asked for first and 60 Hz is the fallback.
        for rate in refreshRate == 60 ? [60.0] : [refreshRate, 60] {
            let settings = CGVirtualDisplaySettings()
            settings.hiDPI = 1
            settings.modes = [
                CGVirtualDisplayMode(width: UInt32(backing.width), height: UInt32(backing.height), refreshRate: rate),
                CGVirtualDisplayMode(width: UInt32(target.width), height: UInt32(target.height), refreshRate: rate),
            ]
            if display.applySettings(settings) { return display }
            Log.display.warning("virtual HiDPI: settings refused at \(rate, privacy: .public) Hz")
        }
        return nil
    }

    /// The new display's mode list fills in asynchronously.
    private func waitForMode(
        _ target: VirtualHiDPI.Size,
        on displayID: CGDirectDisplayID,
        refreshRate: Double
    ) async -> ScreenMode? {
        for _ in 0..<30 {
            if let mode = Self.hiDPIMode(target, among: ModeService.modes(for: displayID), refreshRate: refreshRate) {
                return mode
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }

    private func displayTerminated(_ displayID: CGDirectDisplayID) {
        guard let uuid = sessions.first(where: { $0.value.virtualID == displayID })?.key else { return }
        Log.display.warning("virtual HiDPI: the window server ended the virtual display")
        sessions[uuid] = nil
        DisplayCenter.shared.refreshNow()
    }

    private func onlineID(for uuid: String) -> CGDirectDisplayID? {
        ScreenInfo.online().first { $0.uuid == uuid }?.displayID
    }

    // MARK: Mode choice

    /// The 2× mode at the wanted size, at the refresh rate closest to the
    /// panel's.
    nonisolated static func hiDPIMode(
        _ target: VirtualHiDPI.Size,
        among modes: [ScreenMode],
        refreshRate: Double
    ) -> ScreenMode? {
        modes
            .filter { $0.isHiDPI && $0.width == target.width && $0.height == target.height }
            .min { a, b in
                let da = abs(a.refreshRate - refreshRate)
                let db = abs(b.refreshRate - refreshRate)
                if da != db { return da < db }
                return !a.isExtended && b.isExtended
            }
    }

    /// The panel's own 1× grid, when its backing store is not that already.
    ///
    /// Mirroring scales the virtual desktop onto the panel's backing store. On
    /// the panel's own grid that is the only scaling; from any other size the
    /// picture would be resampled twice.
    nonisolated static func panelGridMode(among modes: [ScreenMode], current: ScreenMode?) -> ScreenMode? {
        guard let panel = ModeService.panelPixelSize(among: modes) else { return nil }
        if let current, current.pixelWidth == panel.width, current.pixelHeight == panel.height {
            return nil
        }
        let wanted = current?.refreshRate ?? 60
        return modes
            .filter {
                !$0.isHiDPI && $0.pixelWidth == panel.width && $0.pixelHeight == panel.height
                    && !$0.isHidden && !$0.isStretched && !$0.isTelevision
            }
            .min { a, b in
                let da = abs(a.refreshRate - wanted)
                let db = abs(b.refreshRate - wanted)
                if da != db { return da < db }
                if a.isNativeTiming != b.isNativeTiming { return a.isNativeTiming }
                return !a.isExtended && b.isExtended
            }
    }

    // MARK: Display configuration

    /// One transaction: the virtual display into its HiDPI mode and into the
    /// panel's place, the panel onto its own grid, the panel mirroring it.
    nonisolated private static func mirror(
        _ physicalID: CGDirectDisplayID,
        onto virtualID: CGDirectDisplayID,
        virtualMode: ScreenMode,
        panelMode: ScreenMode?,
        origin: CGPoint
    ) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }

        guard stage(virtualMode, on: virtualID, in: config) else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        if let panelMode, !stage(panelMode, on: physicalID, in: config) {
            // Not fatal: the picture is only resampled once more.
            Log.display.warning("virtual HiDPI: panel stays off its own grid")
        }
        // The pair takes the panel's place, and the menu bar with it if it was there.
        CGConfigureDisplayOrigin(config, virtualID, Int32(origin.x), Int32(origin.y))

        let mirror = CGConfigureDisplayMirrorOfDisplay(config, physicalID, virtualID)
        guard mirror == .success else {
            Log.display.error("CGConfigureDisplayMirrorOfDisplay failed (\(mirror.rawValue))")
            CGCancelDisplayConfiguration(config)
            return false
        }
        // Session only: the virtual display ends with Lithe, and a saved
        // arrangement pointing at it would outlive it.
        let complete = CGCompleteDisplayConfiguration(config, .forSession)
        if complete != .success {
            Log.display.error("virtual HiDPI: mirror configuration failed (\(complete.rawValue))")
        }
        return complete == .success
    }

    /// The same setup as `mirror`, one change per transaction: the virtual
    /// display's mode and place, then the panel's grid, then the mirror. If the
    /// mirror is still refused the panel gets its old mode back.
    nonisolated private static func mirrorInSteps(
        _ physicalID: CGDirectDisplayID,
        onto virtualID: CGDirectDisplayID,
        virtualMode: ScreenMode,
        panelMode: ScreenMode?,
        previous: ScreenMode?,
        origin: CGPoint
    ) -> Bool {
        func transaction(_ body: (CGDisplayConfigRef) -> Bool) -> Bool {
            var config: CGDisplayConfigRef?
            guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
            guard body(config) else {
                CGCancelDisplayConfiguration(config)
                return false
            }
            let result = CGCompleteDisplayConfiguration(config, .forSession)
            if result != .success { Log.display.error("virtual HiDPI: step refused (\(result.rawValue))") }
            return result == .success
        }

        guard transaction({ config in
            guard stage(virtualMode, on: virtualID, in: config) else { return false }
            CGConfigureDisplayOrigin(config, virtualID, Int32(origin.x), Int32(origin.y))
            return true
        }) else { return false }

        var panelChanged = false
        if let panelMode {
            panelChanged = transaction { stage(panelMode, on: physicalID, in: $0) }
            if !panelChanged { Log.display.warning("virtual HiDPI: panel stays off its own grid") }
        }

        let mirrored = transaction { config in
            CGConfigureDisplayMirrorOfDisplay(config, physicalID, virtualID) == .success
        }
        if !mirrored, panelChanged, let previous {
            _ = transaction { stage(previous, on: physicalID, in: $0) }
        }
        return mirrored
    }

    /// The panel back on its own, in the place the pair held, with its old mode
    /// if Lithe changed it.
    nonisolated private static func unmirror(
        _ physicalID: CGDirectDisplayID,
        from virtualID: CGDirectDisplayID,
        restoring: ScreenMode?
    ) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }

        let place = CGDisplayBounds(virtualID).origin
        let unmirror = CGConfigureDisplayMirrorOfDisplay(config, physicalID, kCGNullDirectDisplay)
        guard unmirror == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        CGConfigureDisplayOrigin(config, physicalID, Int32(place.x), Int32(place.y))
        // Out of the way for the moment it still exists, so the panel — not the
        // display about to vanish — is the one left in that place.
        CGConfigureDisplayOrigin(config, virtualID, Int32(rightEdge()), Int32(place.y))
        if let restoring, !stage(restoring, on: physicalID, in: config) {
            Log.display.warning("virtual HiDPI: previous panel mode no longer available")
        }
        return CGCompleteDisplayConfiguration(config, .forSession) == .success
    }

    /// The right edge of the desktop.
    nonisolated private static func rightEdge() -> CGFloat {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return 0 }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return 0 }
        return ids.prefix(Int(count)).map { CGDisplayBounds($0).maxX }.max() ?? 0
    }

    /// Stages a mode chosen earlier, re-resolved against the live list: mode
    /// IDs are renumbered by every reconfiguration.
    nonisolated private static func stage(
        _ mode: ScreenMode,
        on displayID: CGDirectDisplayID,
        in config: CGDisplayConfigRef
    ) -> Bool {
        guard let live = ModeService.resolve(mode, on: displayID) else { return false }
        switch live.source {
        case .skyLight:
            return SkyLightModes.stage(modeNumber: live.id, for: displayID, in: config)
        case .coreGraphics:
            let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
            let raw = (CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode])?
                .first { $0.ioDisplayModeID == live.id }
            guard let raw else { return false }
            return CGConfigureDisplayWithDisplayMode(config, displayID, raw, nil) == .success
        }
    }

    // MARK: Kept per arrangement

    private struct Saved: Codable, Hashable {
        let physicalUUID: String
        let width: Int
        let height: Int
        /// The macOS build it was confirmed on. Optional so entries saved
        /// before this field decode; nil counts as "different build".
        var systemBuild: String? = nil

        var target: VirtualHiDPI.Size { .init(width: width, height: height) }
    }

    nonisolated static var systemBuild: String {
        ProcessInfo.processInfo.operatingSystemVersionString
    }

    private var saved: [String: [Saved]] {
        get {
            defaults.data(forKey: Key.saved)
                .flatMap { try? JSONDecoder().decode([String: [Saved]].self, from: $0) } ?? [:]
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: Key.saved)
        }
    }

    /// The arrangement of real panels. Lithe's own virtual displays are left
    /// out, or turning one on would itself make a new arrangement.
    private func layoutKey() -> DisplaySetKey {
        DisplaySetKey(ScreenInfo.online().filter { !isVirtual($0) })
    }

    private func remember(_ uuid: String, target: VirtualHiDPI.Size) {
        guard sessions[uuid] != nil else { return }
        let key = layoutKey().description
        var all = saved
        var entries = all[key] ?? []
        entries.removeAll { $0.physicalUUID == uuid }
        entries.append(Saved(physicalUUID: uuid, width: target.width, height: target.height, systemBuild: Self.systemBuild))
        all[key] = entries
        saved = all
    }

    private func forget(_ uuid: String) {
        let key = layoutKey().description
        var all = saved
        all[key]?.removeAll { $0.physicalUUID == uuid }
        if all[key]?.isEmpty == true { all[key] = nil }
        saved = all
    }

    private func restoreForCurrentLayout() async {
        guard !isRestoring else { return }
        isRestoring = true
        defer { isRestoring = false }

        let key = layoutKey()
        lastLayout = key
        guard let entries = saved[key.description], !entries.isEmpty else { return }

        // A restore that never finished took the app down with it. Walking into
        // the same wall at every launch would make Lithe unlaunchable.
        if defaults.bool(forKey: Key.restoring) {
            Log.display.error("virtual HiDPI: last restore never finished, forgetting it")
            var all = saved
            all[key.description] = nil
            saved = all
            defaults.set(false, forKey: Key.restoring)
            return
        }
        defaults.set(true, forKey: Key.restoring)
        defer { defaults.set(false, forKey: Key.restoring) }

        for entry in entries {
            guard sessions[entry.physicalUUID] == nil,
                  let screen = ScreenInfo.online().first(where: { $0.uuid == entry.physicalUUID })
            else { continue }
            // Confirmed when it was kept. Asking again at every launch would
            // undo it whenever nobody happened to be looking — unless macOS
            // changed since, when the private API may behave differently and
            // the countdown is the only way back from a black screen.
            let sameSystem = entry.systemBuild == Self.systemBuild
            await enable(screen, target: entry.target, confirm: !sameSystem)
        }
    }

    // MARK: Reconfiguration

    private func registerForReconfiguration() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        CGDisplayRegisterReconfigurationCallback({ _, flags, userInfo in
            guard let userInfo, !flags.contains(.beginConfigurationFlag) else { return }
            let service = Unmanaged<VirtualDisplayService>.fromOpaque(userInfo).takeUnretainedValue()
            Task { @MainActor in service.displaysDidChange() }
        }, context)
    }

    private func displaysDidChange() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled, let self else { return }
            await self.settle()
        }
    }

    /// A panel that left takes its virtual display with it — otherwise the
    /// desktop would carry on on a display nobody can see. A newly appeared
    /// arrangement gets back what was kept for it.
    private func settle() async {
        let online = Set(ScreenInfo.online().map(\.uuid))
        let gone = sessions.keys.filter { !online.contains($0) && !busy.contains($0) }
        for uuid in gone {
            Log.display.info("virtual HiDPI: panel disconnected, releasing its virtual display")
            sessions[uuid] = nil
        }
        if !gone.isEmpty { DisplayCenter.shared.refreshNow() }

        guard layoutKey() != lastLayout, busy.isEmpty else { return }
        await restoreForCurrentLayout()
    }
}
