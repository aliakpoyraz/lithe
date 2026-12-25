import CoreFoundation
import CoreGraphics
import Foundation
import IOKit
import LitheUI
import os

/// Where the fingers are on the trackpad, from the driver itself.
///
/// The public API only tells an app about touches in its own windows, so this
/// goes through MultitouchSupport, the private framework macOS's own gestures
/// are built on. It is looked up at run time: if a future macOS drops it the
/// feature reports itself unavailable instead of Lithe refusing to launch. It
/// needs no permission and no event tap, and with nobody touching the trackpad
/// no code runs at all.
///
/// Frames arrive on the framework's own thread, a hundred and more a second.
/// They are read there, and only what an edge slide makes of them goes to the
/// main thread, as many as have piled up in one go.
///
/// Unchecked: `start` and `stop` are called on the main actor only, and all
/// that the callback shares with them is behind the lock.
final class TrackpadReader: @unchecked Sendable {

    static let shared = TrackpadReader()

    typealias Device = UnsafeMutableRawPointer

    private struct State {
        var slide = EdgeSlide(edges: [])
        /// Surface size in millimetres, for the devices being listened to.
        var sizes: [Device: CGSize] = [:]
        /// The trackpad the slide is on.
        var current: Device?
        var lastFrame = 0.0
        var waiting: [EdgeSlide.Output] = []
        var isScheduled = false
    }

    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private var devices: CFArray?
    private var actuators: [Device: CFTypeRef] = [:]

    /// Set and called on the main thread only.
    nonisolated(unsafe) var onSlide: (@MainActor (EdgeSlide.Output) -> Void)?

    // MARK: The framework

    private struct API {
        typealias Callback = @convention(c) (Device?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32
        let list: @convention(c) () -> Unmanaged<CFArray>?
        let register: @convention(c) (Device, Callback) -> Void
        let unregister: @convention(c) (Device, Callback) -> Void
        let start: @convention(c) (Device, Int32) -> Int32
        let stop: @convention(c) (Device) -> Int32
        let size: @convention(c) (Device, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32
        let identifier: @convention(c) (Device, UnsafeMutablePointer<UInt64>) -> Int32
        /// Missing haptics are no reason to go without the rest.
        let actuator: (@convention(c) (UInt64) -> Unmanaged<CFTypeRef>?)?
        let open: (@convention(c) (CFTypeRef) -> Int32)?
        let close: (@convention(c) (CFTypeRef) -> Int32)?
        let actuate: (@convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32)?

        init?() {
            guard let handle = dlopen(
                "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY
            ) else { return nil }
            func find<T>(_ name: String, _ type: T.Type) -> T? {
                dlsym(handle, name).map { unsafeBitCast($0, to: type) }
            }
            guard let list = find("MTDeviceCreateList", (@convention(c) () -> Unmanaged<CFArray>?).self),
                  let register = find("MTRegisterContactFrameCallback", (@convention(c) (Device, Callback) -> Void).self),
                  let unregister = find("MTUnregisterContactFrameCallback", (@convention(c) (Device, Callback) -> Void).self),
                  let start = find("MTDeviceStart", (@convention(c) (Device, Int32) -> Int32).self),
                  let stop = find("MTDeviceStop", (@convention(c) (Device) -> Int32).self),
                  let size = find("MTDeviceGetSensorSurfaceDimensions", (@convention(c) (Device, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32).self),
                  let identifier = find("MTDeviceGetDeviceID", (@convention(c) (Device, UnsafeMutablePointer<UInt64>) -> Int32).self)
            else { return nil }
            self.list = list
            self.register = register
            self.unregister = unregister
            self.start = start
            self.stop = stop
            self.size = size
            self.identifier = identifier
            actuator = find("MTActuatorCreateFromDeviceID", (@convention(c) (UInt64) -> Unmanaged<CFTypeRef>?).self)
            open = find("MTActuatorOpen", (@convention(c) (CFTypeRef) -> Int32).self)
            close = find("MTActuatorClose", (@convention(c) (CFTypeRef) -> Int32).self)
            actuate = find("MTActuatorActuate", (@convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32).self)
        }
    }

    private let api = API()

    /// The driver's record of one finger. Only the first fields are used, but
    /// the size of the whole is what finds the second finger.
    private struct Contact {
        var frame: Int32
        var timestamp: Double
        var identifier: Int32
        var phase: Int32
        var finger: Int32
        var hand: Int32
        /// 0...1 from the bottom left.
        var x: Float, y: Float
        var speed: (Float, Float)
        var size: Float, pressure: Float
        var angle: Float, major: Float, minor: Float
        var absolute: (Float, Float, Float, Float)
        var unknown: (Int32, Int32)
        var density: Float

        /// Making contact and touching; the other phases hover or lift.
        var isDown: Bool { phase == 3 || phase == 4 }
    }

    // MARK: Listening

    var isSupported: Bool { api != nil && MemoryLayout<Contact>.stride == 96 }

    /// Whether a trackpad is connected, without listening to it.
    @MainActor
    var hasTrackpad: Bool {
        guard isSupported, let api, let list = api.list()?.takeRetainedValue() else { return false }
        return !trackpads(in: list, api).isEmpty
    }

    /// The trackpads in the driver's list, with their size in millimetres.
    private func trackpads(in list: CFArray, _ api: API) -> [Device: CGSize] {
        var sizes: [Device: CGSize] = [:]
        for index in 0..<CFArrayGetCount(list) {
            guard let pointer = CFArrayGetValueAtIndex(list, index) else { continue }
            let device = Device(mutating: pointer)
            var width: Int32 = 0, height: Int32 = 0
            _ = api.size(device, &width, &height)
            // A Magic Mouse is in this list too, and is taller than it is wide.
            guard width > height, height > 0 else { continue }
            sizes[device] = CGSize(width: Double(width) / 100, height: Double(height) / 100)
        }
        return sizes
    }

    /// Listens to every trackpad there is now. Call again when one comes or the
    /// Mac wakes: the driver forgets its listeners over sleep.
    /// - Returns: whether there is a trackpad at all.
    @MainActor
    @discardableResult
    func start(edges: Set<TrackpadEdge>) -> Bool {
        stop()
        guard isSupported, let api, let list = api.list()?.takeRetainedValue() else { return false }

        let sizes = trackpads(in: list, api)
        guard !sizes.isEmpty else { return false }

        devices = list
        state.withLockUnchecked {
            $0.slide = EdgeSlide(edges: edges)
            $0.sizes = sizes
        }
        for device in sizes.keys {
            api.register(device, trackpadFrame)
            _ = api.start(device, 0)
            openActuator(of: device, api)
        }
        return true
    }

    @MainActor
    func stop() {
        guard let api else { return }
        let listening = state.withLockUnchecked { state in
            defer {
                state.sizes = [:]
                state.current = nil
            }
            if let output = state.slide.reset() { state.waiting.append(output) }
            return Array(state.sizes.keys)
        }
        for device in listening {
            api.unregister(device, trackpadFrame)
            _ = api.stop(device)
        }
        for actuator in actuators.values { _ = api.close?(actuator) }
        actuators = [:]
        devices = nil
        deliver()
    }

    @MainActor
    func setEdges(_ edges: Set<TrackpadEdge>) {
        state.withLockUnchecked { $0.slide.edges = edges }
    }

    /// Seconds since the trackpad was last heard from.
    var silence: Double {
        state.withLockUnchecked { ProcessInfo.processInfo.systemUptime - $0.lastFrame }
    }

    /// Ends a slide whose finger the driver has stopped talking about.
    @MainActor
    func reset() {
        state.withLockUnchecked { state in
            if let output = state.slide.reset() { state.waiting.append(output) }
        }
        deliver()
    }

    // MARK: Frames

    fileprivate func frame(of device: Device, _ contacts: UnsafeRawPointer?, _ count: Int) {
        let needsDelivery = state.withLockUnchecked { state -> Bool in
            guard let size = state.sizes[device] else { return false }
            // Two trackpads at once: the one being slid on is listened to.
            if let current = state.current, current != device, state.slide.sliding != nil { return false }
            state.current = device
            state.lastFrame = ProcessInfo.processInfo.systemUptime

            var touches: [EdgeTouch] = []
            if let contacts, count > 0 {
                for contact in UnsafeRawBufferPointer(start: contacts, count: count * 96).bindMemory(to: Contact.self)
                where contact.isDown && (-0.1...1.1).contains(contact.x) && (-0.1...1.1).contains(contact.y) {
                    touches.append(EdgeTouch(
                        id: contact.identifier,
                        x: Double(contact.x) * size.width,
                        y: Double(contact.y) * size.height
                    ))
                }
            }
            guard let output = state.slide.frame(
                touches, width: size.width, height: size.height, at: state.lastFrame
            ) else { return false }

            if case .moved(let edge, let more) = output, case .moved(edge, let before)? = state.waiting.last {
                state.waiting[state.waiting.count - 1] = .moved(edge, before + more)
            } else {
                state.waiting.append(output)
            }
            defer { state.isScheduled = true }
            return !state.isScheduled
        }
        if needsDelivery {
            DispatchQueue.main.async { MainActor.assumeIsolated { TrackpadReader.shared.deliver() } }
        }
    }

    @MainActor
    private func deliver() {
        let outputs = state.withLockUnchecked { state in
            defer {
                state.waiting = []
                state.isScheduled = false
            }
            return state.waiting
        }
        for output in outputs { onSlide?(output) }
    }

    // MARK: Haptics

    @MainActor
    private func openActuator(of device: Device, _ api: API) {
        var identifier: UInt64 = 0
        guard api.identifier(device, &identifier) == 0,
              let actuator = api.actuator?(identifier)?.takeRetainedValue(),
              api.open?(actuator) == 0
        else { return }
        actuators[device] = actuator
    }

    /// A tick under the finger. AppKit's own only works for the app in front.
    @MainActor
    func tick(_ tick: EdgeLevel.Tick) {
        guard let device = state.withLockUnchecked({ $0.current }), let actuator = actuators[device] else { return }
        // Of the driver's own patterns, the weak one and the medium one.
        _ = api?.actuate?(actuator, tick == .step ? 3 : 4, 0, 0, 0)
    }
}

private func trackpadFrame(
    _ device: TrackpadReader.Device?, _ contacts: UnsafeRawPointer?, _ count: Int32, _ time: Double, _ frame: Int32
) -> Int32 {
    if let device { TrackpadReader.shared.frame(of: device, contacts, Int(count)) }
    return 0
}
