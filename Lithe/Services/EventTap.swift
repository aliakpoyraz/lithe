import CoreGraphics
import Foundation
import os

/// One event tap on a thread of its own: the part the wheel, the mouse
/// buttons, the Dock edge and the monitor keys have in common.
///
/// The thread is the point. A tap whose callback waits on a busy main thread is
/// torn down by the system for timing out. And the callback must never call into
/// the window server: it would wait on the window server while the window server
/// waits on it, and every display freezes.
///
/// Three states. Installed and armed, the tap sees events. Disarmed, it stays
/// installed and sees none — creating a tap is what makes macOS put up its
/// permission alert, so a switch flipped twice must not create a second one.
/// Uninstalled, the port is gone: that is for a permission that was taken back,
/// where a tap left behind can hold up the input of the whole Mac.
///
/// Unchecked because `install`, `setArmed` and `uninstall` are serialised by the
/// caller on the main actor, and what the tap thread reads is behind a lock.
final class EventTap: @unchecked Sendable {

    typealias Handler = @Sendable (CGEventType, CGEvent) -> Unmanaged<CGEvent>?

    private struct State {
        var port: CFMachPort?
        var runLoop: CFRunLoop?
        var isArmed = false
    }

    private let name: String
    private let mask: CGEventMask
    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private(set) var thread: Thread?

    /// Runs on the tap thread for every event, and for the two notices that the
    /// system has switched the tap off (see `revive`).
    var handler: Handler = { _, event in Unmanaged.passUnretained(event) }

    init(name: String, events: [CGEventType]) {
        self.name = name
        mask = events.reduce(0) { $0 | CGEventMask(1 << $1.rawValue) }
    }

    /// Creates the tap, switched off. Safe to call again: an installed tap is
    /// kept as it is.
    ///
    /// - Parameter prepare: runs on the tap thread once the tap exists, before
    ///   its run loop starts.
    /// - Returns: false when macOS refused, which means the permission is missing.
    func install(prepare: (@Sendable () -> Void)? = nil) -> Bool {
        if thread != nil { return state.withLockUnchecked { $0.port != nil } }

        let created = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            let installed = create()
            if installed { prepare?() }
            created.signal()
            guard installed else { return }
            // Returns only when `uninstall` stops the run loop.
            CFRunLoopRun()
        }
        thread.name = "com.aliakpoyraz.lithe.\(name)"
        thread.qualityOfService = .userInteractive
        thread.start()
        self.thread = thread

        // The tap has to exist before the caller can report itself running.
        created.wait()
        guard state.withLockUnchecked({ $0.port != nil }) else {
            self.thread = nil
            Log.scroll.error("\(self.name, privacy: .public): event tap could not be created")
            return false
        }
        return true
    }

    func setArmed(_ armed: Bool) {
        let port = state.withLockUnchecked { state -> CFMachPort? in
            state.isArmed = armed
            return state.port
        }
        if let port { CGEvent.tapEnable(tap: port, enable: armed) }
    }

    /// Takes the tap out of the event stream for good and ends its thread. The
    /// next `install` builds a new one.
    func uninstall() {
        let (port, runLoop) = state.withLockUnchecked { state -> (CFMachPort?, CFRunLoop?) in
            defer { state = State() }
            return (state.port, state.runLoop)
        }
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        if let runLoop { CFRunLoopStop(runLoop) }
        thread = nil
    }

    /// The system switches a tap off when it blocks, and when the permission
    /// behind it goes away. The first is recovered from by switching it on
    /// again; after the second that would fight the system over the input of
    /// the whole Mac, so the permission is asked about first. That call is safe
    /// here: with the tap off, no event is waiting for this thread.
    func revive() {
        guard AccessibilityGrant.current() == .full else {
            Log.scroll.notice("\(self.name, privacy: .public): permission is gone, leaving the tap off")
            return
        }
        let port = state.withLockUnchecked { $0.isArmed ? $0.port : nil }
        if let port { CGEvent.tapEnable(tap: port, enable: true) }
    }

    private func create() -> Bool {
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            return Unmanaged<EventTap>.fromOpaque(userInfo).takeUnretainedValue().handler(type, event)
        }
        // Session level, not HID: a session tap that stalls cannot take the
        // hardware cursor down with it.
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: false)
        let runLoop = CFRunLoopGetCurrent()
        state.withLockUnchecked {
            $0.port = port
            $0.runLoop = runLoop
        }
        return true
    }
}
