import AppKit
import CoreGraphics
import Foundation
import LitheUI
import Observation
import os

/// The keyboard's brightness and volume keys, on a monitor macOS leaves alone.
///
/// Brightness follows the pointer: over an external monitor the keys drive that
/// monitor, over the built-in or an Apple display they stay the system's.
/// Volume follows the sound: only when it comes out of a monitor whose volume
/// macOS cannot set does the monitor get the key. With headphones on, the keys
/// do what they always did.
@MainActor
@Observable
final class MonitorKeyService {

    static let shared = MonitorKeyService()

    private static let enabledKey = "monitor.keys"

    private(set) var isRunning = false

    var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            isEnabled ? start() : stop()
            AccessibilityAccess.shared.wantsChanged()
        }
    }

    @ObservationIgnored private let engine = MonitorKeyEngine()

    private init() {
        isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        engine.act = { key, uuid, step in
            Task { @MainActor in MonitorKeyService.shared.perform(key, on: uuid, step: step) }
        }
        AccessibilityAccess.shared.register("monitorKeys", .init(
            isWanted: { [weak self] in self?.isEnabled ?? false },
            changed: { [weak self] in self?.permissionChanged($0) }
        ))
    }

    /// At launch, once the displays are known.
    func activate() {
        if isEnabled { start() }
    }

    private func start() {
        guard AccessibilityAccess.shared.isGranted else {
            isRunning = false
            return
        }
        followDisplays()
        isRunning = engine.install()
        engine.setArmed(isRunning)
    }

    private func stop() {
        engine.setArmed(false)
        isRunning = false
    }

    private func permissionChanged(_ granted: Bool) {
        if granted {
            if isEnabled { start() }
        } else {
            engine.uninstall()
            isRunning = false
        }
    }

    // MARK: Whose key it is

    /// Keeps the tap's copy of the picture current. The tap may not ask the
    /// window server or CoreAudio anything itself.
    private func followDisplays() {
        guard isEnabled else { return }
        let routing = withObservationTracking {
            Self.routing()
        } onChange: {
            // Called before the change lands; the next turn sees it done.
            Task { @MainActor in MonitorKeyService.shared.followDisplays() }
        }
        engine.setRouting(routing)
    }

    private static func routing() -> MonitorKey.Routing {
        let brightness = BrightnessService.shared
        return .init(
            displays: DisplayCenter.shared.screens.filter { !$0.isMirrored }.map { screen in
                let backend = brightness.backend(for: screen)
                return .init(
                    uuid: screen.uuid, frame: screen.frame,
                    takesBrightness: backend == .ddc || backend == .software
                )
            },
            volumeDisplay: MonitorService.shared.speaker
        )
    }

    // MARK: Doing it

    private func perform(_ key: MonitorKey, on uuid: String, step: Double) {
        let monitor = MonitorService.shared
        switch key {
        case .brightnessUp, .brightnessDown:
            let delta = key == .brightnessUp ? step : -step
            if let screen = BrightnessService.shared.step(delta, on: uuid) { HUDService.shared.showBrightness(of: screen) }
        case .volumeUp, .volumeDown:
            monitor.stepVolume((key == .volumeUp ? step : -step) / 100, of: uuid)
            HUDService.shared.showVolume(of: uuid)
        case .mute:
            monitor.toggleMute(of: uuid)
            HUDService.shared.showVolume(of: uuid)
        }
    }
}

/// The tap thread's half: tells the monitor keys from every other key and
/// decides, without asking anyone, whether to keep one.
private final class MonitorKeyEngine: @unchecked Sendable {

    /// `NX_SYSDEFINED`, which `CGEventType` has no name for, and its subtype for
    /// the special keys.
    private static let systemDefined = CGEventType(rawValue: 14)
    private static let specialKeys: Int64 = 8
    /// Where an event keeps an `NSEvent`'s `subtype` and `data1`. Read directly
    /// because making an `NSEvent` off the main thread is not safe.
    private static let subtypeField = CGEventField(rawValue: 99)
    private static let dataField = CGEventField(rawValue: 149)

    /// Set once, before the tap exists.
    var act: @Sendable (MonitorKey, String, Double) -> Void = { _, _, _ in }

    private let tap: EventTap
    private let routing = OSAllocatedUnfairLock(initialState: MonitorKey.Routing())
    /// Whose key each one being held is. Tap thread only.
    private var hold = MonitorKey.Hold()

    init() {
        tap = EventTap(name: "monitorKeys", events: [Self.systemDefined, .keyDown, .keyUp].compactMap { $0 })
        tap.handler = { [unowned self] type, event in handle(type, event) }
    }

    func install() -> Bool { tap.install() }
    func setArmed(_ armed: Bool) { tap.setArmed(armed) }
    func uninstall() { tap.uninstall() }

    func setRouting(_ value: MonitorKey.Routing) {
        routing.withLock { $0 = value }
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            hold.reset()
            tap.revive()
            return pass
        default:
            break
        }
        // Every other key goes on its way without a second look.
        guard let press = Self.press(type, event) else { return pass }

        let flags = event.flags
        let place = event.location
        let step = MonitorKey.step(
            shift: flags.contains(.maskShift), option: flags.contains(.maskAlternate),
            control: flags.contains(.maskControl), command: flags.contains(.maskCommand)
        )
        switch hold.decide(press, target: routing.withLock { $0.target(of: press.key, at: place) }, step: step) {
        case .pass:
            return pass
        case .swallow:
            return nil
        case .act(let target, let step):
            act(press.key, target, step)
            return nil
        }
    }

    private static func press(_ type: CGEventType, _ event: CGEvent) -> MonitorKey.Press? {
        switch type {
        case .keyDown, .keyUp:
            return .init(
                keyCode: event.getIntegerValueField(.keyboardEventKeycode), isDown: type == .keyDown,
                isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            )
        case systemDefined:
            guard let subtypeField, let dataField, event.getIntegerValueField(subtypeField) == specialKeys else { return nil }
            return .init(data1: Int(truncatingIfNeeded: event.getIntegerValueField(dataField)))
        default:
            return nil
        }
    }
}
