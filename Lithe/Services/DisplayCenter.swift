import AppKit
import CoreGraphics
import NetworkKit
import Foundation
import Observation
import LitheUI

/// The single source of truth about what is plugged in right now.
///
/// It listens to window server reconfiguration events, rebuilds its snapshot, and
/// re-applies a saved profile when the new arrangement has one. The debounce is
/// not cosmetic: unplugging a display emits a burst of callbacks (begin, mode
/// change, desktop moved, end) and reading modes mid-burst returns garbage.
@MainActor
@Observable
final class DisplayCenter {

    // MARK: Observable state

    private(set) var screens: [ScreenInfo] = []
    private(set) var modesByUUID: [String: [ScreenMode]] = [:]
    private(set) var currentModeByUUID: [String: ScreenMode] = [:]
    /// Set while a reconfiguration is in flight, so the UI can disable controls.
    private(set) var isApplying = false
    /// Non-nil while an unproven mode is on screen awaiting confirmation.
    private(set) var pendingRevert: PendingRevert?
    /// Last thing that happened, shown at the bottom of the menu.
    private(set) var statusMessage: String?

    var settings = AppSettings()
    let profiles: ProfileStore

    /// Identifies the current arrangement — the key macOS itself keys settings on.
    var setKey: DisplaySetKey { DisplaySetKey(screens) }

    /// The lid is shut: an external display is driving the desktop and the
    /// built-in panel has dropped off the online list entirely — and not
    /// because Lithe turned it off with the lid open.
    var isClamshell: Bool {
        !screens.isEmpty && !screens.contains(where: \.isBuiltIn) && !DetachedDisplays.shared.isBuiltInOff
    }

    // MARK: Internals

    /// A mode macOS does not vouch for is applied on approval: if the picture is
    /// unreadable the countdown puts the old one back without the user having to
    /// see anything to click it.
    struct PendingRevert: Identifiable {
        let id = UUID()
        let screenUUID: String
        let screenName: String
        let previous: ScreenMode
        let applied: ScreenMode
        var secondsLeft: Int
        /// Set when the change was more than a mode; see `RevertHooks`.
        var hooks: RevertHooks?
    }

    private var refreshTask: Task<Void, Never>?
    private var revertTask: Task<Void, Never>?
    /// Reconfigurations we caused ourselves must not retrigger auto-apply.
    private var suppressAutoApplyUntil = Date.distantPast
    private var callbackRegistered = false
    /// The displays have just come back, so where they sit may be macOS's guess.
    private var placesInDoubt = false
    /// The window server announced a change since the profiles were last asked.
    private var hasReconfigured = false

    /// The one instance. The panel, the window and the palette all drive the
    /// same display state, and the window is built by AppKit — there is no
    /// SwiftUI environment to hand it down through.
    @MainActor static let shared = DisplayCenter()

    init(profiles: ProfileStore = ProfileStore()) {
        self.profiles = profiles
        refreshNow()
        syncBrightness()
        registerForReconfiguration()
    }

    deinit {
        // Deliberately not unregistering: the app lives for the whole login
        // session, and the callback holds an unretained pointer that only the
        // shared instance ever uses.
    }

    // MARK: Snapshot

    /// Rebuilds the snapshot immediately. Cheap enough to call from the UI.
    func refreshNow() {
        let online = ScreenInfo.online()
        screens = online

        var modes: [String: [ScreenMode]] = [:]
        var current: [String: ScreenMode] = [:]
        for screen in online {
            modes[screen.uuid] = ModeService.modes(for: screen.displayID)
            current[screen.uuid] = ModeService.current(for: screen.displayID)
        }
        modesByUUID = modes
        currentModeByUUID = current
    }

    /// Re-reads who controls each backlight. Separate from `refreshNow` because
    /// that runs on every panel redraw and this one talks to the DDC bus.
    func syncBrightness() {
        BrightnessService.shared.sync(screens)
        MonitorService.shared.sync(screens)
    }

    func modes(for screen: ScreenInfo) -> [ScreenMode] {
        modesByUUID[screen.uuid] ?? []
    }

    func currentMode(for screen: ScreenInfo) -> ScreenMode? {
        currentModeByUUID[screen.uuid]
    }

    // MARK: Derived queries
    //
    // These read the cached mode list rather than re-enumerating. SwiftUI
    // evaluates a view body far more often than displays change, and enumerating
    // SkyLight's 300-odd modes on every pass is not free.

    func scaleSibling(for screen: ScreenInfo, hiDPI: Bool) -> ScreenMode? {
        guard let current = currentMode(for: screen) else { return nil }
        return ModeService.scaleSibling(of: current, hiDPI: hiDPI, among: modes(for: screen))
    }

    func refreshSibling(for screen: ScreenInfo, fastest: Bool) -> ScreenMode? {
        guard let current = currentMode(for: screen) else { return nil }
        return ModeService.refreshSibling(of: current, fastest: fastest, among: modes(for: screen))
    }

    func peakRefreshRate(for screen: ScreenInfo) -> Double? {
        guard let current = currentMode(for: screen) else { return nil }
        return ModeService.peakRefreshRate(for: current, among: modes(for: screen))
    }

    func panelPixelSize(for screen: ScreenInfo) -> (width: Int, height: Int)? {
        ModeService.panelPixelSize(among: modes(for: screen))
    }

    /// How a mode's backing store lands on this panel's pixel grid.
    func rendering(of mode: ScreenMode, on screen: ScreenInfo) -> ModeService.Rendering? {
        guard let panel = panelPixelSize(for: screen) else { return nil }
        return ModeService.rendering(of: mode, panel: panel)
    }

    /// The best-looking mode at this display's native pixel grid: a 2× backing
    /// store over the panel's own resolution when one exists, otherwise 1:1.
    func sharpestMode(for screen: ScreenInfo) -> ScreenMode? {
        guard let panel = panelPixelSize(for: screen) else { return nil }
        let candidates = modes(for: screen).filter {
            !ModeService.rendering(of: $0, panel: panel).isSoft
        }
        // Prefer HiDPI (proper Retina metrics), then the highest refresh rate.
        return candidates.max { a, b in
            if a.isHiDPI != b.isHiDPI { return !a.isHiDPI }
            return a.refreshRate < b.refreshRate
        }
    }

    // MARK: Applying modes

    func apply(_ mode: ScreenMode, to screen: ScreenInfo) async {
        isApplying = true
        defer { isApplying = false }

        cancelPendingRevert()
        let previous = currentMode(for: screen)

        ArrangementService.shared.trust()
        suppressAutoApply(for: 6)
        let ok = await ModeService.apply(
            mode,
            to: screen.displayID,
            persistence: settings.persistModeChanges ? .permanent : .session
        )
        DDCService.shared.invalidate()
        refreshNow()

        guard ok else {
            status(L10n.t("status.applyFailed", screen.name))
            return
        }
        status(L10n.t("status.applied", screen.name, mode.summary))

        // Modes CoreGraphics withheld carry no safety guarantee from macOS. Arm
        // the countdown so a black or scrambled picture undoes itself.
        if needsConfirmation(mode), let previous, previous.id != mode.id {
            armRevert(screen: screen, previous: previous, applied: mode)
        }
    }

    private func needsConfirmation(_ mode: ScreenMode) -> Bool {
        mode.isExtended || !mode.isSafe
    }

    // MARK: Rotation

    /// Displays that can stand on their side, by UUID; filled in as they are met.
    private(set) var rotatable: Set<String> = []

    func findRotatable() async {
        let ids = await DisplayRotator.rotatable()
        rotatable = Set(screens.filter { ids.contains($0.displayID) }.map(\.uuid))
    }

    /// Turns a display, and turns it back unless somebody says it is right: a
    /// picture on its side is hard to undo with a pointer that moves sideways.
    func rotate(_ screen: ScreenInfo, to degrees: Int) async {
        guard degrees != screen.rotation, !isApplying else { return }
        let before = screen.rotation
        let previous = currentMode(for: screen)
        cancelPendingRevert()
        guard await turn(screen.uuid, to: degrees) else {
            status(L10n.t("status.applyFailed", screen.name))
            return
        }
        guard let previous, let now = screens.first(where: { $0.uuid == screen.uuid }),
              let applied = currentMode(for: now) else { return }
        armRevert(screen: now, previous: previous, applied: applied, hooks: RevertHooks(
            keep: {},
            undo: { [weak self] in _ = await self?.turn(screen.uuid, to: before) },
            isRotation: true
        ))
    }

    private func turn(_ uuid: String, to degrees: Int) async -> Bool {
        guard let displayID = ScreenInfo.displayID(forUUID: uuid) else { return false }
        // Often one step of something larger, which is not over when this is.
        let outer = isApplying
        isApplying = true
        defer { isApplying = outer }
        ArrangementService.shared.trust()
        suppressAutoApply(for: 8)
        let ok = await DisplayRotator.rotate(displayID, to: degrees)
        // The new mode list comes a moment after the turn.
        try? await Task.sleep(for: .seconds(1))
        DDCService.shared.invalidate()
        refreshNow()
        return ok
    }

    // MARK: Putting an arrangement back

    /// - Parameter wrong: the displays that moved. The others are only told
    ///   where they are, which holds them still while these go back.
    func restore(_ saved: Arrangement, _ wrong: Set<String>) async -> Bool {
        isApplying = true
        defer { isApplying = false }
        for uuid in wrong {
            guard let place = saved.places[uuid], let screen = screens.first(where: { $0.uuid == uuid }),
                  screen.rotation != place.rotation else { continue }
            _ = await turn(uuid, to: place.rotation)
        }

        suppressAutoApply(for: 8)
        let requests = saved.places.compactMap { uuid, place -> ModeService.Request? in
            guard let displayID = ScreenInfo.displayID(forUUID: uuid) else { return nil }
            let mode = ScreenMode.Fingerprint(text: place.mode).flatMap { wanted in
                currentModeByUUID[uuid]?.fingerprint == wanted ? nil : ModeService.match(wanted, on: displayID)
            }
            return .init(displayID: displayID, mode: mode, origin: CGPoint(x: place.x, y: place.y))
        }
        let ok = await ModeService.apply(
            requests, persistence: settings.persistModeChanges ? .permanent : .session
        )
        DDCService.shared.invalidate()
        refreshNow()
        if ok { status(L10n.t("arrangement.restored")) }
        return ok
    }

    // MARK: Confirm or revert

    /// Keeps the new mode and disarms the countdown.
    func confirmPendingMode() {
        let pending = pendingRevert
        cancelPendingRevert()
        pending?.hooks?.keep()
        if let pending {
            // Until now it was only on trial, and nothing had written it down.
            ArrangementService.shared.trust()
            Task { await ArrangementService.shared.settled() }
            status(L10n.t("status.kept", pending.screenName, pending.applied.summary))
        }
    }

    /// Puts the previous mode back immediately.
    func revertPendingMode() async {
        guard let pending = pendingRevert else { return }
        cancelPendingRevert()
        await performRevert(pending)
    }

    /// The actual restore. Kept separate from `revertPendingMode` so the
    /// countdown can call it without cancelling the task it is itself running on.
    private func performRevert(_ pending: PendingRevert) async {
        if let undo = pending.hooks?.undo {
            await undo()
            refreshNow()
            status(L10n.t("status.reverted", pending.screenName))
            return
        }
        guard let displayID = ScreenInfo.displayID(forUUID: pending.screenUUID) else {
            status(L10n.t("status.displayGone", pending.screenName))
            return
        }

        isApplying = true
        defer { isApplying = false }

        suppressAutoApply(for: 6)
        let ok = await ModeService.apply(
            pending.previous,
            to: displayID,
            persistence: settings.persistModeChanges ? .permanent : .session
        )
        DDCService.shared.invalidate()
        refreshNow()
        status(ok
               ? L10n.t("status.reverted", pending.screenName)
               : L10n.t("status.revertFailed", pending.screenName))
    }

    /// How long an unconfirmed change stays before it undoes itself.
    static let revertSeconds = 15

    func armRevert(screen: ScreenInfo, previous: ScreenMode, applied: ScreenMode, hooks: RevertHooks? = nil) {
        let pending = PendingRevert(
            screenUUID: screen.uuid,
            screenName: screen.name,
            previous: previous,
            applied: applied,
            secondsLeft: Self.revertSeconds,
            hooks: hooks
        )
        pendingRevert = pending
        // Asked in a window of its own as well: the panel may be closed and
        // the window's row may have gone with the display it was about.
        RevertPrompt.shared.show(forScreen: screen.uuid)

        revertTask = Task { @MainActor [weak self] in
            for remaining in stride(from: pending.secondsLeft - 1, through: 0, by: -1) {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                // A different countdown replaced this one, or the user answered.
                guard self.pendingRevert?.id == pending.id else { return }
                self.pendingRevert?.secondsLeft = remaining
            }
            guard !Task.isCancelled, let self, self.pendingRevert?.id == pending.id else { return }
            self.pendingRevert = nil
            self.revertTask = nil
            RevertPrompt.shared.close()
            await self.performRevert(pending)
        }
    }

    private func cancelPendingRevert() {
        revertTask?.cancel()
        revertTask = nil
        pendingRevert = nil
        RevertPrompt.shared.close()
    }

    // MARK: Profiles

    /// Captures the current arrangement, optionally including DDC values and the
    /// rest of the machine's state — sound, DPI, staying awake.
    func captureProfile(
        named name: String,
        includeBrightness: Bool,
        includeInput: Bool = false,
        includeAudio: Bool = false,
        includeDPI: Bool = false,
        includeCaffeine: Bool = false
    ) async -> Profile {
        var entries: [Profile.Entry] = []

        for screen in screens {
            guard let mode = currentMode(for: screen) else { continue }
            var entry = Profile.Entry(
                displayUUID: screen.uuid,
                displayName: screen.name,
                mode: mode.fingerprint
            )
            if !screens.contains(where: \.isMirrored) {
                entry.x = Int(screen.origin.x)
                entry.y = Int(screen.origin.y)
            }
            entry.rotation = screen.rotation
            if includeInput { entry.input = MonitorService.shared.states[screen.uuid]?.input }
            if includeBrightness {
                entry.level = BrightnessService.shared.level(for: screen)
                if screen.supportsDDC {
                    entry.contrast = await DDCService.shared
                        .read(.contrast, from: screen.displayID)?.percent
                }
            }
            entries.append(entry)
        }

        let audio = includeAudio ? AudioService.shared.currentOutput : nil
        let profile = Profile(
            name: name,
            setKey: setKey,
            entries: entries,
            restoresBrightness: includeBrightness,
            audioOutputUID: audio?.uid,
            audioOutputName: audio?.name,
            dpiMode: includeDPI ? Bypass.mode.rawValue : nil,
            caffeine: includeCaffeine ? CaffeineService.shared.isActive : nil
        )
        profiles.add(profile)
        status(L10n.t("status.profileSaved", name))
        return profile
    }

    /// The non-display half of a scene. Each part is skipped unless the scene
    /// actually carries it, so applying an old display-only profile leaves the
    /// sound and the DPI switch exactly where they were.
    private func applyExtras(of profile: Profile) {
        if let uid = profile.audioOutputUID {
            // A scene saved with headphones plugged in is applied often enough
            // with them unplugged; that is a no-op, not an error.
            AudioService.shared.selectDevice(uid: uid)
        }
        if let raw = profile.dpiMode, let mode = Bypass.Mode(rawValue: raw) {
            Bypass.mode = mode
        }
        if let caffeine = profile.caffeine {
            caffeine ? CaffeineService.shared.start() : CaffeineService.shared.stop()
        }
    }

    /// Default name for a new profile, based on what is connected.
    func suggestedProfileName() -> String {
        if isClamshell { return L10n.t("save.defaultName.clamshell") }
        if screens.count == 1 { return screens.first?.name ?? L10n.t("header.displayCount.one") }
        return L10n.t("save.defaultName.count", screens.count)
    }

    /// - Parameters:
    ///   - automatically: nobody pressed anything; the displays changed. The
    ///     input is then left alone: a monitor that has just come to this Mac
    ///     should not be sent away again.
    ///   - places: also put the displays where the profile has them.
    @discardableResult
    func apply(_ profile: Profile, automatically: Bool = false, places: Bool = true) async -> Bool {
        isApplying = true
        defer { isApplying = false }

        // With other displays connected its places would land on top of theirs.
        let places = places && profile.setKey == setKey
        if places {
            for entry in profile.entries {
                guard let rotation = entry.rotation,
                      let screen = screens.first(where: { $0.uuid == entry.displayUUID }),
                      screen.rotation != rotation else { continue }
                _ = await turn(entry.displayUUID, to: rotation)
            }
        }

        if !automatically { ArrangementService.shared.trust() }
        suppressAutoApply(for: 8)

        var requests: [ModeService.Request] = []
        var missing: [String] = []

        for entry in profile.entries {
            guard let displayID = ScreenInfo.displayID(forUUID: entry.displayUUID) else {
                missing.append(entry.displayName)
                continue
            }
            guard let mode = ModeService.match(entry.mode, on: displayID) else {
                missing.append(entry.displayName)
                continue
            }
            var request = ModeService.Request(displayID: displayID, mode: mode)
            if places, let x = entry.x, let y = entry.y { request.origin = CGPoint(x: x, y: y) }
            requests.append(request)
        }
        // Half an arrangement would be a new mix-up.
        if !missing.isEmpty { requests.indices.forEach { requests[$0].origin = nil } }

        let ok = await ModeService.apply(
            requests,
            persistence: settings.persistModeChanges ? .permanent : .session
        )

        DDCService.shared.invalidate()

        if ok { settleCountdown(with: profile, missing: missing, places: places) }
        // What the profile put in place is how it should be. One saved before
        // 1.2 knows no places, and then they are still the guard's to put right.
        if ok, automatically, !places || profile.entries.allSatisfy({ $0.x != nil }) {
            ArrangementService.shared.trust()
        }

        applyExtras(of: profile)

        if ok, profile.restoresBrightness {
            for entry in profile.entries {
                guard let displayID = ScreenInfo.displayID(forUUID: entry.displayUUID) else { continue }
                if let level = entry.level, let screen = screens.first(where: { $0.uuid == entry.displayUUID }) {
                    BrightnessService.shared.setLevel(level, for: screen, by: .profile)
                } else if let brightness = entry.brightness {
                    await DDCService.shared.write(.brightness, percent: brightness, to: displayID)
                }
                if let contrast = entry.contrast {
                    await DDCService.shared.write(.contrast, percent: contrast, to: displayID)
                }
            }
        }

        refreshNow()

        // Last of all: after this the monitor may be showing another computer.
        if ok, !automatically {
            for entry in profile.entries {
                guard let code = entry.input, let screen = screens.first(where: { $0.uuid == entry.displayUUID }),
                      let input = MonitorService.shared.inputs(for: screen.uuid).matching(code: code) else { continue }
                MonitorService.shared.switchInput(of: screen, to: input)
            }
        }

        if !missing.isEmpty {
            status(L10n.t(
                "status.profileMissingModes", profile.name, missing.joined(separator: ", ")
            ))
        } else {
            status(ok
                   ? L10n.t("status.profileApplied", profile.name)
                   : L10n.t("status.profileFailed", profile.name))
        }
        return ok && missing.isEmpty
    }

    /// A profile that set the display a countdown is about has answered it: the
    /// countdown would otherwise undo the profile a moment later. A virtual
    /// display's stays, since a profile says nothing about that.
    private func settleCountdown(with profile: Profile, missing: [String], places: Bool) {
        guard let pending = pendingRevert,
              let entry = profile.entries.first(where: { $0.displayUUID == pending.screenUUID }),
              !missing.contains(entry.displayName)
        else { return }
        if let hooks = pending.hooks {
            guard hooks.isRotation, places, entry.rotation != nil else { return }
        }
        cancelPendingRevert()
    }

    // MARK: Reconfiguration handling

    private func registerForReconfiguration() {
        guard !callbackRegistered else { return }
        callbackRegistered = true

        let context = Unmanaged.passUnretained(self).toOpaque()
        CGDisplayRegisterReconfigurationCallback({ _, flags, userInfo in
            guard let userInfo else { return }
            // Only the settled half of the event pair carries a usable state.
            guard flags.contains(.setModeFlag)
                    || flags.contains(.addFlag)
                    || flags.contains(.removeFlag)
                    || flags.contains(.enabledFlag)
                    || flags.contains(.disabledFlag)
                    || flags.contains(.desktopShapeChangedFlag)
            else { return }

            let center = Unmanaged<DisplayCenter>.fromOpaque(userInfo).takeUnretainedValue()
            let cameOrWent = flags.contains(.addFlag) || flags.contains(.removeFlag)
            Task { @MainActor in center.displaysDidChange(cameOrWent: cameOrWent) }
        }, context)
    }

    private func displaysDidChange(cameOrWent: Bool) {
        hasReconfigured = true
        if cameOrWent {
            placesInDoubt = true
            ArrangementService.shared.disturbed()
        }
        // Ride out the callback burst before reading anything.
        settle(after: .milliseconds(1200))
    }

    /// After a wake, which does not always announce itself as a change. Without
    /// one there is nothing for a profile to answer, only for the guard.
    func recheck(after delay: Duration) {
        placesInDoubt = true
        settle(after: delay)
    }

    private func settle(after delay: Duration) {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            // From here on this changes the displays itself. The callbacks that
            // sets off ask for a look of their own and must not cut this short.
            self.refreshTask = nil

            DDCService.shared.invalidate()
            self.refreshNow()
            await self.autoApplyIfNeeded()
            await ArrangementService.shared.settled()
            self.syncBrightness()
        }
    }

    private func autoApplyIfNeeded() async {
        // Where the displays sit is the profile's business only when they have
        // just come back. Someone dragging them around in System Settings means
        // it. Both notes are about this change, whatever comes of it.
        let places = placesInDoubt
        let isChange = hasReconfigured
        placesInDoubt = false
        hasReconfigured = false

        guard isChange, settings.autoApplyProfiles else { return }
        guard Date() >= suppressAutoApplyUntil else {
            Log.profile.debug("auto-apply suppressed: change was self-inflicted")
            return
        }
        guard !screens.isEmpty else { return }
        guard let profile = profiles.autoApplyProfile(for: setKey) else { return }

        // Already in the wanted state — applying would flash the desktop for nothing.
        guard !matchesCurrentState(profile, places: places) else {
            Log.profile.debug("auto-apply skipped: already matching")
            return
        }

        Log.profile.info("auto-applying profile \(profile.name, privacy: .public)")
        await apply(profile, automatically: true, places: places)
    }

    /// Whether everything is already as the profile has it; also marks the
    /// profile in use on the panel.
    func matchesCurrentState(_ profile: Profile, places: Bool = true) -> Bool {
        guard profile.setKey == setKey else { return false }
        for entry in profile.entries {
            guard let screen = screens.first(where: { $0.uuid == entry.displayUUID }),
                  let mode = currentMode(for: screen),
                  mode.fingerprint == entry.mode
            else { return false }
            guard places else { continue }
            if let rotation = entry.rotation, rotation != screen.rotation { return false }
            if let x = entry.x, let y = entry.y, x != Int(screen.origin.x) || y != Int(screen.origin.y) { return false }
        }
        return true
    }

    private func suppressAutoApply(for seconds: TimeInterval) {
        suppressAutoApplyUntil = Date().addingTimeInterval(seconds)
    }

    // MARK: Status line

    private func status(_ message: String) {
        statusMessage = message
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if self?.statusMessage == message { self?.statusMessage = nil }
        }
    }
}
