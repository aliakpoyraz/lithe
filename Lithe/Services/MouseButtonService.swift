import AppKit
import CoreGraphics
import Foundation
import LitheUI
import Observation
import os

/// Gives a mouse's extra buttons something to do.
///
/// macOS hands the middle, back and forward buttons to apps as they are, and
/// most apps — Safari and Finder among them — ignore the side two. Lithe takes
/// the press and does what it was told instead: back, forward, Mission Control
/// and the like.
///
/// A trackpad or a Magic Mouse has no such buttons, so nothing of theirs ever
/// reaches this; left and right clicks are never touched either.
@MainActor
@Observable
final class MouseButtonService {

    private static let mapKey = "mouseButtonMap"

    /// Set while the event tap is installed and armed.
    private(set) var isRunning = false
    /// Accessibility permission. Without it macOS refuses the tap.
    var isTrusted: Bool { AccessibilityAccess.shared.isGranted }

    /// Stored rather than computed, so `@Observable` sees it change.
    var map: MouseButtonMap {
        didSet {
            guard map != oldValue else { return }
            defaults.set(map.stored, forKey: Self.mapKey)
            apply()
        }
    }

    private let defaults: UserDefaults
    private let engine = MouseButtonEngine()

    /// Shared: the buttons are set in the window but have to work from launch,
    /// and two instances would be two taps on the same buttons.
    @MainActor static let shared = MouseButtonService()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        map = MouseButtonMap(stored: defaults.dictionary(forKey: Self.mapKey))
        engine.setMap(map)
        AccessibilityAccess.shared.register("mouseButtons", .init(
            isWanted: { [weak self] in self?.map.isActive ?? false },
            changed: { [weak self] in self?.permissionChanged($0) }
        ))
        if map.isActive { start() }
    }

    // MARK: Lifecycle

    func start() {
        guard isTrusted else {
            isRunning = false
            return
        }
        isRunning = engine.install()
        engine.setArmed(isRunning)
    }

    func stop() {
        // Disarmed, not removed: creating a tap is what re-raises the
        // permission alert (see `EventTap`).
        engine.setArmed(false)
        isRunning = false
    }

    // MARK: Internals

    private func apply() {
        engine.setMap(map)
        if map.isActive { start() } else { stop() }
        AccessibilityAccess.shared.wantsChanged()
    }

    private func permissionChanged(_ granted: Bool) {
        if granted {
            if map.isActive { start() }
        } else {
            engine.uninstall()
            isRunning = false
        }
    }
}

// MARK: - Engine

/// The button tap (see `EventTap`).
///
/// The callback only reads two fields, asks `MouseButtonGate`, and hands the
/// action to a queue; it never calls into the window server itself.
final class MouseButtonEngine: @unchecked Sendable {

    private struct State {
        var map = MouseButtonMap.off
        var gate = MouseButtonGate()
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let actions = DispatchQueue(label: "com.aliakpoyraz.lithe.mouse.actions", qos: .userInteractive)
    private let tap = EventTap(name: "mousebuttons", events: [.otherMouseDown, .otherMouseUp, .otherMouseDragged])

    func setMap(_ map: MouseButtonMap) {
        state.withLock { $0.map = map }
    }

    func install() -> Bool {
        tap.handler = { [unowned self] type, event in handle(type: type, event: event) }
        return tap.install()
    }

    func setArmed(_ armed: Bool) {
        if !armed { state.withLock { $0.gate.reset() } }
        tap.setArmed(armed)
    }

    func uninstall() {
        state.withLock { $0.gate.reset() }
        tap.uninstall()
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // Re-armed every time, like the scroll tap: the callback is too small to
        // be the reason it timed out, and a dead tap is a dead button.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            tap.revive()
            return Unmanaged.passUnretained(event)
        }

        let phase: MouseButtonGate.Phase
        switch type {
        case .otherMouseDown: phase = .down
        case .otherMouseDragged: phase = .dragged
        case .otherMouseUp: phase = .up
        default: return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == MouseActions.marker {
            return Unmanaged.passUnretained(event)
        }

        let button = event.getIntegerValueField(.mouseEventButtonNumber)
        let decision = state.withLock { state in
            let map = state.map
            return state.gate.decide(phase, button: button, map: map)
        }
        switch decision {
        case .pass:
            return Unmanaged.passUnretained(event)
        case .swallow:
            return nil
        case .perform(let action):
            actions.async { MouseActions.perform(action) }
            return nil
        }
    }
}

// MARK: - Actions

/// What the actions actually do. Runs on the engine's action queue, never in
/// the tap callback.
enum MouseActions {

    /// Stamped on Lithe's own events, the same mark the scroll engine uses.
    static let marker: Int64 = 0x4B_4C_50_41  // "KLPA"

    static func perform(_ action: MouseAction) {
        switch action {
        case .none:
            return
        // ⌘[ and ⌘] by key position, not by character: on a Turkish or German
        // layout the bracket needs Option, and macOS matches the shortcuts of
        // such layouts by the key that sits where the bracket does on a US one.
        case .back:
            shortcut(0x21)  // kVK_ANSI_LeftBracket
        case .forward:
            shortcut(0x1E)  // kVK_ANSI_RightBracket
        case .missionControl:
            if !dock("com.apple.expose.awake") { open("/System/Applications/Mission Control.app") }
        case .appExpose:
            _ = dock("com.apple.expose.front.awake")
        case .showDesktop:
            _ = dock("com.apple.showdesktop.awake")
        case .launchpad:
            // Launchpad became the Apps launcher in macOS 26; both are a small
            // app that opens the real thing.
            let apps = "/System/Applications/Apps.app"
            if FileManager.default.fileExists(atPath: apps) {
                open(apps)
            } else if !dock("com.apple.launchpad.toggle") {
                open("/System/Applications/Launchpad.app")
            }
        }
    }

    private static func shortcut(_ key: CGKeyCode) {
        let source = CGEventSource(stateID: .hidSystemState)
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: isDown) else { return }
            event.flags = .maskCommand
            event.setIntegerValueField(.eventSourceUserData, value: marker)
            event.post(tap: .cghidEventTap)
        }
    }

    /// The Dock's own trigger for Mission Control, App Exposé and the like —
    /// what its hot corners call. Private, so looked up rather than linked: if
    /// a release drops it, the action falls back or does nothing, it does not
    /// stop Lithe from launching.
    private static func dock(_ name: String) -> Bool {
        typealias Send = @convention(c) (CFString, Int) -> Void
        guard let framework = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY),
              let symbol = dlsym(framework, "CoreDockSendNotification")
        else {
            Log.scroll.error("CoreDockSendNotification unavailable")
            return false
        }
        unsafeBitCast(symbol, to: Send.self)(name as CFString, 0)
        return true
    }

    private static func open(_ path: String) {
        let url = URL(fileURLWithPath: path)
        DispatchQueue.main.async {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
