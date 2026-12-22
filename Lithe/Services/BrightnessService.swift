import AppKit
import CoreGraphics
import Foundation
import Observation
import LitheUI

/// One brightness scale for every display, whatever drives its backlight.
///
/// The scale runs from `lowest` to 100. From 0 up it is the panel's own
/// backlight — through the system for the built-in display, over DDC for a
/// monitor. Below zero the backlight is already at its minimum and the picture
/// is darkened instead (`Dimmer`), which is how a display gets dimmer than its
/// own menu allows. A monitor that answers neither route still gets a slider:
/// its whole range is the darkening.
///
/// There is a floor. However far down the slider goes, `floor` of the signal is
/// always let through, so the screen never reaches a black the user cannot find
/// their way back from.
///
/// On a display with HDR headroom the scale also runs past 100, up to
/// `highest`: the backlight is at its top and the picture is lifted into the
/// range the panel keeps for HDR (`XDRBoost`). That stretch lasts for the session
/// only, is held to what the display can show, and ends by itself on a low
/// battery or a hot Mac.
@MainActor
@Observable
final class BrightnessService {

    static let shared = BrightnessService()

    /// Where a display's light is controlled.
    enum Backend: String {
        /// macOS owns the backlight: built-in panel, Apple displays.
        case system
        /// The monitor's own brightness over DDC/CI.
        case ddc
        /// No backlight control at all; only the picture can be darkened.
        case software
    }

    /// How the picture is darkened. The window comes first because it is the
    /// one that cannot fail: the colour table is written and reads back fine on
    /// the built-in XDR panel, and changes nothing you can see.
    enum Method: String, CaseIterable, Identifiable {
        case overlay, gamma
        var id: String { rawValue }
    }

    /// The bottom of the scale, a third of the way below zero.
    static let lowest = BrightnessScale.lowest
    /// The top of the scale on a display with HDR headroom.
    static let highest = BrightnessScale.highest
    /// Share of the signal that always gets through.
    static let floorChoices: [Double] = [0.4, 0.3, 0.2]

    private enum Key {
        static let allowsBelowZero = "brightness.allowsBelowZero"
        static let allowsAboveHundred = "brightness.allowsAboveHundred"
        static let floor = "brightness.floor"
        static let method = "brightness.method"
        /// Darkening below zero for displays with a backlight we control, 0…lowest.
        static let dim = "brightness.dimByUUID"
        /// The whole level for software-only displays, 0…100.
        static let soft = "brightness.softByUUID"
        /// The backlight last sent to each monitor over DDC, 0…100: what to go
        /// by when one stops answering.
        static let sent = "brightness.ddcByUUID"
        /// Monitors that never answer but may still obey; switched on by hand.
        static let blind = "brightness.blindUUIDs"
    }

    /// Who moved a level. The schedule steps aside for a person, not for itself.
    enum Source {
        case person, schedule, profile
    }

    private(set) var backends: [String: Backend] = [:]
    private(set) var levels: [String: Double] = [:]
    private(set) var allowsBelowZero: Bool
    private(set) var allowsAboveHundred: Bool
    private(set) var floor: Double
    private(set) var method: Method
    /// Displays that can show more than SDR white, by UUID.
    private(set) var boostCapable: Set<String> = []
    /// What keeps every display at 100 right now, if anything.
    private(set) var boostBlock: XDRBoost.Stop?
    /// Displays whose boost ended on its own, and why; shown under the slider
    /// until the level is touched again.
    private(set) var boostStops: [String: XDRBoost.Stop] = [:]
    /// Monitors that did not answer this time: their level is the last one sent,
    /// not one that was read.
    private(set) var unanswered: Set<String> = []
    private(set) var blind: Set<String>

    /// Told about every change a person makes; see `ScheduleService`.
    @ObservationIgnored var onTouched: ((String) -> Void)?
    /// Told once the displays have said what they are set to.
    @ObservationIgnored var onProbed: (() -> Void)?
    /// Whether a level reached a monitor over DDC.
    @ObservationIgnored var onWritten: ((String, Bool) -> Void)?

    @ObservationIgnored private var screens: [ScreenInfo] = []
    @ObservationIgnored private var probeTask: Task<Void, Never>?
    @ObservationIgnored private var ddcTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var watch: Timer?
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        defaults.register(defaults: [
            Key.allowsBelowZero: true,
            Key.allowsAboveHundred: true,
            Key.floor: 0.3,
            Key.method: Method.overlay.rawValue,
        ])
        allowsBelowZero = defaults.bool(forKey: Key.allowsBelowZero)
        allowsAboveHundred = defaults.bool(forKey: Key.allowsAboveHundred)
        // Read back as strictly as it is offered: a settings file can say anything.
        let savedFloor = defaults.double(forKey: Key.floor)
        floor = Self.floorChoices.contains(savedFloor) ? savedFloor : 0.3
        method = Method(rawValue: defaults.string(forKey: Key.method) ?? "") ?? .overlay
        blind = Set(defaults.stringArray(forKey: Key.blind) ?? [])

        // The window server resets transfer tables on wake and on some mode
        // changes, so whatever was dimmed has to be dimmed again.
        let reapply: @Sendable (Notification) -> Void = { _ in
            Task { @MainActor in BrightnessService.shared.reapplySoon() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main, using: reapply)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: reapply)
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: reapply)

        boostBlock = BoostGuard.current()
        BoostGuard.observe { BrightnessService.shared.refreshBoostGuard() }
        XDRBoost.onUnavailable = { uuid in BrightnessService.shared.boostEnded(uuid, .unavailable) }
    }

    // MARK: Reading

    func backend(for screen: ScreenInfo) -> Backend? { backends[screen.uuid] }

    func level(for screen: ScreenInfo) -> Double? { levels[screen.uuid] }

    func range(for screen: ScreenInfo) -> ClosedRange<Double> {
        let reachesBelow = allowsBelowZero && backends[screen.uuid] != .software
        let reachesAbove = allowsAboveHundred && boostBlock == nil && supportsBoost(screen)
        return (reachesBelow ? Self.lowest : 0)...(reachesAbove ? Self.highest : 100)
    }

    /// The display has HDR headroom, whether or not the stretch is in use.
    func supportsBoost(_ screen: ScreenInfo) -> Bool {
        boostCapable.contains(screen.uuid)
    }

    /// Why this display's boost ended on its own, until the level is touched.
    func boostStop(for screen: ScreenInfo) -> XDRBoost.Stop? {
        boostStops[screen.uuid]
    }

    /// Whether any display is lifted past 100 right now.
    var isBoosting: Bool {
        screens.contains { (levels[$0.uuid] ?? 0) > 100 }
    }

    /// Whether anything is being darkened right now.
    var isDimming: Bool {
        screens.contains { factor(for: $0) < 0.999 }
    }

    /// "62", "−20": the level as the slider shows it.
    func label(for screen: ScreenInfo) -> String {
        guard let level = levels[screen.uuid] else { return "" }
        let rounded = Int(level.rounded())
        return rounded < 0 ? "\u{2212}\(-rounded)" : "\(rounded)"
    }

    // MARK: Following the displays

    /// Called whenever the set of displays is rebuilt, and when a panel opens:
    /// finds out who controls each backlight and puts back any darkening.
    func sync(_ list: [ScreenInfo]) {
        screens = list.filter { !$0.isMirrored }
        probeTask?.cancel()
        probeTask = Task { await probe() }
    }

    private func probe() async {
        var nextBackends: [String: Backend] = [:]
        var nextLevels: [String: Double] = [:]
        let dim = stored(Key.dim)
        let soft = stored(Key.soft)
        var sent = stored(Key.sent)
        var silent: Set<String> = []
        let capable = Set(screens.filter { XDRBoost.supports($0.displayID) }.map(\.uuid))

        for screen in screens {
            let canBoost = allowsAboveHundred && boostBlock == nil && capable.contains(screen.uuid)
            let hardware: Double
            if let raw = SystemBrightness.get(screen.displayID) {
                nextBackends[screen.uuid] = .system
                hardware = percent(fromRaw: raw, screen)
                nextLevels[screen.uuid] = restored(hardware: hardware, dim: dim[screen.uuid])
            } else if screen.supportsDDC, DDCService.shared.isSupported,
                      let reading = await DDCService.shared.readPatiently(.brightness, from: screen.displayID) {
                nextBackends[screen.uuid] = .ddc
                hardware = Double(reading.percent)
                sent[screen.uuid] = hardware
                nextLevels[screen.uuid] = restored(hardware: hardware, dim: dim[screen.uuid])
            } else if screen.supportsDDC, DDCService.shared.isSupported,
                      let last = sent[screen.uuid] ?? (blind.contains(screen.uuid) ? 100 : nil) {
                // It has answered before, so its silence is the cable's or the
                // dock's. Writing usually still works; darkening the picture on
                // top of a backlight that is there would be the wrong answer.
                nextBackends[screen.uuid] = .ddc
                silent.insert(screen.uuid)
                hardware = last
                nextLevels[screen.uuid] = restored(hardware: hardware, dim: dim[screen.uuid])
            } else {
                nextBackends[screen.uuid] = .software
                hardware = 100
                nextLevels[screen.uuid] = min(max(soft[screen.uuid] ?? 100, 0), 100)
            }
            // A boost in progress survives the re-read every panel opening does;
            // it is never restored from disk.
            if let kept = BrightnessScale.keptBoost(current: levels[screen.uuid], hardware: hardware, canBoost: canBoost) {
                nextLevels[screen.uuid] = kept
            }
        }

        guard !Task.isCancelled else { return }
        backends = nextBackends
        levels = nextLevels
        boostCapable = capable
        unanswered = silent
        defaults.set(sent, forKey: Key.sent)
        reapply()
        onProbed?()
    }

    private func restored(hardware: Double, dim: Double?) -> Double {
        BrightnessScale.restored(hardware: hardware, savedDim: dim, allowsBelowZero: allowsBelowZero)
    }

    // MARK: Changing

    func setLevel(_ value: Double, for screen: ScreenInfo, by source: Source = .person) {
        let backend = backends[screen.uuid] ?? .software
        let bounds = range(for: screen)
        let level = min(max(value, bounds.lowerBound), bounds.upperBound)
        levels[screen.uuid] = level
        boostStops[screen.uuid] = nil

        // Above 100 the backlight stays at its top and the rest is the boost.
        let backlight = min(max(level, 0), 100)
        switch backend {
        case .system:
            SystemBrightness.set(screen.displayID, raw(fromPercent: backlight, screen))
        case .ddc:
            scheduleDDC(screen, percent: Int(backlight.rounded()))
        case .software:
            break
        }

        Dimmer.apply(factor(for: screen), to: screen, method: method)
        XDRBoost.apply(level: level, to: screen)
        persist(level, for: screen.uuid, backend)
        updateWatch()
        if source == .person { onTouched?(screen.uuid) }
    }

    /// One keyboard step, on the display the pointer is on.
    @discardableResult
    func step(_ delta: Double) -> ScreenInfo? {
        guard let screen = screenUnderPointer() else { return nil }
        return step(delta, on: screen.uuid)
    }

    @discardableResult
    func step(_ delta: Double, on uuid: String) -> ScreenInfo? {
        guard let screen = screens.first(where: { $0.uuid == uuid }), let level = levels[uuid] else { return nil }
        setLevel(level + delta, for: screen)
        return screen
    }

    /// Sends brightness to a monitor that never answered. Nothing on the Mac can
    /// tell whether it obeys, so the person looking at it decides.
    func setBlind(_ on: Bool, for screen: ScreenInfo) {
        if on {
            blind.insert(screen.uuid)
        } else {
            blind.remove(screen.uuid)
            var sent = stored(Key.sent)
            sent[screen.uuid] = nil
            defaults.set(sent, forKey: Key.sent)
        }
        defaults.set(blind.sorted(), forKey: Key.blind)
        sync(screens)
    }

    @discardableResult
    func setLevelUnderPointer(_ level: Double) -> ScreenInfo? {
        guard let screen = screenUnderPointer() else { return nil }
        setLevel(level, for: screen)
        return screen
    }

    /// Removes every darkening and every boost, and leaves the backlights where
    /// they are. This is the emergency exit behind ⌃⌥⌘0, so it takes the lift
    /// away too: a picture that cannot be read is the same problem whichever
    /// way it went wrong.
    func resetDimming() {
        for screen in screens {
            guard let level = levels[screen.uuid] else { continue }
            // Lifted by hand: the schedule must not lay it back a minute later.
            if factor(for: screen) < 1 { onTouched?(screen.uuid) }
            if backends[screen.uuid] == .software {
                levels[screen.uuid] = 100
                persist(100, for: screen.uuid, .software)
            } else if level < 0 {
                levels[screen.uuid] = 0
                persist(0, for: screen.uuid, .system)
            } else if level > 100 {
                levels[screen.uuid] = 100
            }
        }
        Dimmer.restoreSystemDefaults()
        XDRBoost.clearAll()
        updateWatch()
    }

    func setAllowsBelowZero(_ allowed: Bool) {
        allowsBelowZero = allowed
        defaults.set(allowed, forKey: Key.allowsBelowZero)
        guard !allowed else { return }
        for screen in screens where backends[screen.uuid] != .software {
            if let level = levels[screen.uuid], level < 0 { setLevel(0, for: screen) }
        }
    }

    func setAllowsAboveHundred(_ allowed: Bool) {
        allowsAboveHundred = allowed
        defaults.set(allowed, forKey: Key.allowsAboveHundred)
        guard !allowed else { return }
        for screen in screens {
            if let level = levels[screen.uuid], level > 100 { setLevel(100, for: screen) }
        }
    }

    func setFloor(_ value: Double) {
        floor = value
        defaults.set(value, forKey: Key.floor)
        reapply()
    }

    func setMethod(_ value: Method) {
        guard value != method else { return }
        Dimmer.clearAll(screens: screens)
        method = value
        defaults.set(value.rawValue, forKey: Key.method)
        reapply()
    }

    /// On the way out. The window server would restore the tables by itself, but
    /// doing it here means the screen is back before the menu bar icon is gone.
    func shutdown() {
        watch?.invalidate()
        Dimmer.clearAll(screens: screens)
        XDRBoost.clearAll()
    }

    // MARK: The boost guard

    /// The battery or the heat changed. Anything lifted comes down to 100 the
    /// moment either says so.
    func refreshBoostGuard() {
        boostBlock = BoostGuard.current()
        guard let block = boostBlock else {
            boostStops = boostStops.filter { $0.value == .unavailable }
            return
        }
        for screen in screens {
            if let level = levels[screen.uuid], level > 100 { boostEnded(screen.uuid, block) }
        }
    }

    /// A boost ended without being asked to: back to 100, with the reason kept
    /// for the line under the slider.
    func boostEnded(_ uuid: String, _ reason: XDRBoost.Stop) {
        guard let screen = screens.first(where: { $0.uuid == uuid }) else { return }
        if let level = levels[uuid], level > 100 { setLevel(100, for: screen) }
        boostStops[uuid] = reason
    }

    // MARK: The darkening

    /// Share of the signal let through for a display at its current level.
    private func factor(for screen: ScreenInfo) -> Double {
        guard let level = levels[screen.uuid] else { return 1 }
        return BrightnessScale.factor(level: level, floor: floor, softwareOnly: backends[screen.uuid] == .software)
    }

    private func reapply() {
        for screen in screens {
            Dimmer.apply(factor(for: screen), to: screen, method: method)
            XDRBoost.apply(level: levels[screen.uuid] ?? 100, to: screen)
        }
        updateWatch()
    }

    private func reapplySoon() {
        guard isDimming || isBoosting else { return }
        Task { @MainActor in
            // The reset arrives a moment after the notification does.
            try? await Task.sleep(for: .milliseconds(600))
            self.reapply()
        }
    }

    // MARK: Backlight plumbing

    /// The built-in backlight switches off entirely at zero. The scale stops one
    /// fine step above that, so the bottom of the slider is "as dim as the panel
    /// goes", never "off".
    private func minimumRaw(_ screen: ScreenInfo) -> Double {
        screen.isBuiltIn ? 1.0 / 64.0 : 0
    }

    private func raw(fromPercent percent: Double, _ screen: ScreenInfo) -> Double {
        BrightnessScale.raw(fromPercent: percent, minimum: minimumRaw(screen))
    }

    private func percent(fromRaw raw: Double, _ screen: ScreenInfo) -> Double {
        BrightnessScale.percent(fromRaw: raw, minimum: minimumRaw(screen))
    }

    /// DDC is a slow serial bus: a write per slider tick makes monitors stutter
    /// or drop the stream. One write per quiet 80 ms.
    private func scheduleDDC(_ screen: ScreenInfo, percent: Int) {
        ddcTasks[screen.uuid]?.cancel()
        let displayID = screen.displayID
        let uuid = screen.uuid
        ddcTasks[uuid] = Task {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            let ok = await DDCService.shared.write(.brightness, percent: percent, to: displayID)
            guard !Task.isCancelled else { return }
            onWritten?(uuid, ok)
        }
    }

    /// Whether a display macOS drives has been moved from where Lithe put it,
    /// with the Mac's own keys or in Control Center. Automatic brightness moves
    /// it too, and then nobody can tell the two apart.
    func wasMoved(_ screen: ScreenInfo, from level: Double) -> Bool {
        guard backends[screen.uuid] == .system, SystemBrightness.isAutomatic(screen.displayID) == false,
              let raw = SystemBrightness.get(screen.displayID)
        else { return false }
        return abs(percent(fromRaw: raw, screen) - min(max(level, 0), 100)) > 3
    }

    /// While a system-driven display is darkened, the brightness keys still
    /// work on its backlight. Raising it with them should lift the darkening
    /// too, so the backlight is polled — only then, and only every two seconds.
    /// The same goes the other way: lowering a boosted display with the keys
    /// ends the boost.
    private func updateWatch() {
        let needed = screens.contains { screen in
            guard backends[screen.uuid] == .system, let level = levels[screen.uuid] else { return false }
            return level < 0 || level > 100
        }
        if needed, watch == nil {
            watch = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                Task { @MainActor in BrightnessService.shared.checkBacklight() }
            }
        } else if !needed {
            watch?.invalidate()
            watch = nil
        }
    }

    private func checkBacklight() {
        for screen in screens where backends[screen.uuid] == .system {
            guard let level = levels[screen.uuid], level < 0 || level > 100,
                  let raw = SystemBrightness.get(screen.displayID)
            else { continue }
            let hardware = percent(fromRaw: raw, screen)
            if level < 0 {
                guard hardware > BrightnessScale.bottomTolerance else { continue }
                Dimmer.apply(1, to: screen, method: method)
            } else {
                guard hardware < 100 - BrightnessScale.bottomTolerance else { continue }
                XDRBoost.apply(level: hardware, to: screen)
            }
            levels[screen.uuid] = hardware
            persist(hardware, for: screen.uuid, .system)
            // Somebody pressed the Mac's own key, unless macOS did it by itself.
            if SystemBrightness.isAutomatic(screen.displayID) == false { onTouched?(screen.uuid) }
        }
        updateWatch()
    }

    private func screenUnderPointer() -> ScreenInfo? {
        let point = NSEvent.mouseLocation
        let hit = NSScreen.screens.first { $0.frame.contains(point) }
        let number = (hit?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        return screens.first { $0.displayID == number } ?? screens.first
    }

    // MARK: Persistence

    private func stored(_ key: String) -> [String: Double] {
        (defaults.dictionary(forKey: key) as? [String: Double] ?? [:])
            .filter { $0.value.isFinite }
            .mapValues { min(max($0, Self.lowest), 100) }
    }

    private func persist(_ level: Double, for uuid: String, _ backend: Backend) {
        // Only the darkening is saved. A boost is for this session: it costs
        // battery and heat, and nobody expects it back after a restart.
        if backend == .software {
            var soft = stored(Key.soft)
            soft[uuid] = min(level, 100)
            defaults.set(soft, forKey: Key.soft)
        } else {
            var dim = stored(Key.dim)
            dim[uuid] = min(level, 0)
            defaults.set(dim, forKey: Key.dim)
        }
        if backend == .ddc {
            var sent = stored(Key.sent)
            sent[uuid] = min(max(level, 0), 100)
            defaults.set(sent, forKey: Key.sent)
        }
    }
}
