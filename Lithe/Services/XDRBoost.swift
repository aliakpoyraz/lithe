import AppKit
import IOKit.ps
import Metal
import QuartzCore
import LitheUI

/// Lifts the picture past SDR white on displays that keep headroom for HDR:
/// the MacBook Pro's Liquid Retina XDR, the Pro Display XDR, a monitor running
/// in HDR mode.
///
/// Such a panel shows ordinary content well under what it can do and keeps the
/// rest for HDR highlights. Two parts do the lifting:
///
/// 1. A tiny click-through window in the display's bottom-left corner, hidden
///    by the rounded corner on a MacBook, whose single pixel is an
///    extended-range value above 1. Extended-range content on screen is what
///    makes the window server open the display's headroom.
/// 2. While the headroom is open, the display's transfer table is the original
///    one multiplied by the boost, so ordinary content is scaled into it.
///
/// An earlier version stretched that pixel over the whole screen with a
/// multiply compositing filter instead. The window server does not blend a
/// window's layer filter with other windows, so the screen went white (seen
/// live on a 14" XDR panel, with "multiply" and with "multiplyBlendMode").
///
/// The multiplier is held to the headroom the display reports at that moment, so
/// nothing clips. While the headroom is still opening, a small wake value is
/// asked for; if it never opens — Low Power Mode, an HDR monitor switched back to
/// SDR — the boost gives up and says so.
///
/// The windows belong to this process: when Lithe quits or crashes they go with
/// it, and the picture is plain SDR again at once.
@MainActor
enum XDRBoost {

    /// Why a boost ended without being asked to.
    enum Stop: String {
        case battery, heat, unavailable
    }

    /// Told when a display never opened its headroom, with the display's UUID.
    static var onUnavailable: (@MainActor (String) -> Void)?

    private final class Boost {
        let window: NSWindow
        let view: BoostView
        var displayID: CGDirectDisplayID
        var level: Double = 100
        /// Set while the headroom is closed; the boost gives up after `wakeTimeout`.
        var waitingSince: Date? = Date()
        /// The display's own transfer table, read before the first write and
        /// written back when the boost ends.
        let base: TransferTable?
        /// The multiplier last written, so an unchanged one is not rewritten.
        var written: Double = 1

        init(window: NSWindow, view: BoostView, displayID: CGDirectDisplayID) {
            self.window = window
            self.view = view
            self.displayID = displayID
            self.base = TransferTable.read(displayID)
        }
    }

    private static var boosts: [String: Boost] = [:]
    private static var tick: Timer?
    /// How long the headroom gets to open before the boost gives up.
    private static let wakeTimeout: TimeInterval = 10
    /// How often the headroom is read again and the multiplier redrawn.
    private static let tickInterval: TimeInterval = 0.5

    static var isActive: Bool { !boosts.isEmpty }

    /// Whether the display can show anything brighter than SDR white at all.
    static func supports(_ displayID: CGDirectDisplayID) -> Bool {
        guard let screen = nsScreen(for: displayID) else { return false }
        return screen.maximumPotentialExtendedDynamicRangeColorComponentValue > 1
    }

    /// Lifts a display to what `level` asks for; 100 or under takes the lift away.
    static func apply(level: Double, to screen: ScreenInfo) {
        guard BrightnessScale.boost(level: level) > 1, let target = nsScreen(for: screen.displayID) else {
            remove(screen.uuid)
            return
        }
        guard let boost = boosts[screen.uuid] ?? makeBoost(displayID: screen.displayID) else { return }
        boosts[screen.uuid] = boost
        boost.displayID = screen.displayID
        boost.level = level
        boost.window.setFrame(triggerFrame(on: target), display: false)
        boost.window.orderFrontRegardless()
        refresh(boost, on: target)
        startTick()
    }

    /// Hands every display back untouched.
    static func clearAll() {
        for uuid in Array(boosts.keys) { remove(uuid) }
    }

    // MARK: Following the headroom

    private static func refresh(_ boost: Boost, on target: NSScreen) {
        let headroom = Double(target.maximumExtendedDynamicRangeColorComponentValue)
        if headroom > BrightnessScale.headroomThreshold {
            boost.waitingSince = nil
        } else if boost.waitingSince == nil {
            boost.waitingSince = Date()
        }
        // Drawn on every pass rather than only on a change: a drawable can be
        // dropped by the window server (a space switch, a wake), and clearing a
        // single pixel is the whole cost. The trigger asks for all the headroom
        // there is; how much of it is used is the table's business.
        boost.view.render(max(headroom, BrightnessScale.headroomThreshold + 0.25))

        // Only while the headroom is open: a table above 1 on a display in SDR
        // would just clip to white.
        let factor = boost.waitingSince == nil
            ? BrightnessScale.appliedBoost(level: boost.level, headroom: headroom)
            : 1
        write(factor, for: boost)
    }

    private static func write(_ factor: Double, for boost: Boost) {
        // Rewritten on every pass while boosted: ColorSync puts the display's
        // own table back after a wake or a reconfiguration, and nothing says so.
        guard let base = boost.base, factor > 1 || boost.written != 1 else { return }
        if base.scaled(by: factor).write(to: boost.displayID) {
            boost.written = factor
        } else {
            Log.display.error("XDR boost: transfer table write refused on \(boost.displayID)")
        }
    }

    /// A one-point square in the bottom-left corner, inside the rounded corner
    /// of a MacBook panel.
    private static func triggerFrame(on screen: NSScreen) -> NSRect {
        NSRect(x: screen.frame.minX, y: screen.frame.minY, width: 1, height: 1)
    }

    private static func startTick() {
        guard tick == nil else { return }
        tick = Timer.scheduledTimer(withTimeInterval: tickInterval, repeats: true) { _ in
            Task { @MainActor in XDRBoost.step() }
        }
    }

    private static func step() {
        for (uuid, boost) in boosts {
            guard let target = nsScreen(for: boost.displayID) else {
                remove(uuid)
                continue
            }
            refresh(boost, on: target)
            if let since = boost.waitingSince, Date().timeIntervalSince(since) > wakeTimeout {
                Log.display.info("XDR headroom never opened on \(boost.displayID); boost dropped")
                remove(uuid)
                onUnavailable?(uuid)
            }
        }
        if boosts.isEmpty {
            tick?.invalidate()
            tick = nil
        }
    }

    // MARK: Windows

    private static func makeBoost(displayID: CGDirectDisplayID) -> Boost? {
        guard let view = BoostView.make() else {
            Log.display.error("XDR boost: no Metal device")
            return nil
        }
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.hasShadow = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.animationBehavior = .none
        // The same level as the darkening window, which a screen never has at
        // the same time: above menus and the Dock, so those are lifted too.
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        // Out of screenshots and screen sharing: what is captured is the
        // picture, not how brightly this panel happens to show it.
        window.sharingType = .none
        window.contentView = view
        return Boost(window: window, view: view, displayID: displayID)
    }

    private static func remove(_ uuid: String) {
        guard let boost = boosts.removeValue(forKey: uuid) else { return }
        if boost.written != 1 { _ = boost.base?.write(to: boost.displayID) }
        boost.window.close()
    }

    private static func nsScreen(for displayID: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { screen in
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
                .uint32Value == displayID
        }
    }
}

// MARK: - The multiplying layer

/// A view backed by a one-pixel Metal layer in extended linear sRGB. Its single
/// pixel, above 1, is what keeps the display's headroom open.
private final class BoostView: NSView {

    private let metal = CAMetalLayer()
    private let queue: MTLCommandQueue

    static func make() -> BoostView? {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        return BoostView(device: device, queue: queue)
    }

    private init(device: MTLDevice, queue: MTLCommandQueue) {
        self.queue = queue
        super.init(frame: .zero)

        metal.device = device
        metal.pixelFormat = .rgba16Float
        metal.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        metal.wantsExtendedDynamicRangeContent = true
        metal.isOpaque = false
        metal.framebufferOnly = true
        metal.drawableSize = CGSize(width: 1, height: 1)
        metal.contentsGravity = .resize

        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func makeBackingLayer() -> CALayer { metal }

    /// AppKit must never draw into the layer; its content is the Metal pixel.
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {}

    func render(_ value: Double) {
        metal.drawableSize = CGSize(width: 1, height: 1)
        guard let drawable = metal.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: value, green: value, blue: value, alpha: 1)
        buffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

// MARK: - Transfer table

/// A display's gamma ramp, 256 steps a channel.
private struct TransferTable {
    var red: [CGGammaValue]
    var green: [CGGammaValue]
    var blue: [CGGammaValue]

    static let capacity: UInt32 = 256

    static func read(_ displayID: CGDirectDisplayID) -> TransferTable? {
        var red = [CGGammaValue](repeating: 0, count: Int(capacity))
        var green = red, blue = red
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(displayID, capacity, &red, &green, &blue, &count) == .success,
              count > 1 else { return nil }
        let n = Int(count)
        return TransferTable(red: Array(red.prefix(n)), green: Array(green.prefix(n)), blue: Array(blue.prefix(n)))
    }

    /// Every step multiplied; values above 1 are meant — in extended range the
    /// display shows them in its headroom.
    func scaled(by factor: Double) -> TransferTable {
        let f = CGGammaValue(factor)
        return TransferTable(red: red.map { $0 * f }, green: green.map { $0 * f }, blue: blue.map { $0 * f })
    }

    func write(to displayID: CGDirectDisplayID) -> Bool {
        CGSetDisplayTransferByTable(displayID, UInt32(red.count), red, green, blue) == .success
    }
}

// MARK: - Battery and heat

/// The two things that end a boost on their own: a battery running low while
/// unplugged, and a Mac that is already hot. Watched through notifications, so
/// nothing polls while no boost is on.
@MainActor
enum BoostGuard {

    private static var handler: (@MainActor () -> Void)?
    private static var source: CFRunLoopSource?
    private static var thermalObserver: NSObjectProtocol?

    /// What blocks a boost right now, if anything.
    static func current() -> XDRBoost.Stop? {
        switch ProcessInfo.processInfo.thermalState {
        case .serious, .critical: return .heat
        default: break
        }
        let battery = internalBattery()
        guard BrightnessScale.boostAllowed(onBattery: battery.onBattery, charge: battery.charge) else { return .battery }
        return nil
    }

    /// Calls `changed` whenever the power source or the thermal state changes.
    static func observe(_ changed: @escaping @MainActor () -> Void) {
        handler = changed
        if source == nil,
           let created = IOPSNotificationCreateRunLoopSource({ _ in
               Task { @MainActor in BoostGuard.handler?() }
           }, nil)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), created, .defaultMode)
            source = created
        }
        if thermalObserver == nil {
            thermalObserver = NotificationCenter.default.addObserver(
                forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
            ) { _ in
                Task { @MainActor in BoostGuard.handler?() }
            }
        }
    }

    /// Whether the Mac runs on its own battery, and how full that is, 0…1.
    private static func internalBattery() -> (onBattery: Bool, charge: Double?) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return (false, nil) }

        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?
                    .takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            else { continue }
            let onBattery = description[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
            guard let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0
            else { return (onBattery, nil) }
            return (onBattery, Double(current) / Double(maximum))
        }
        return (false, nil)
    }
}
