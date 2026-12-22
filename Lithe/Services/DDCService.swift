import CoreGraphics
import Foundation
import IOKit
import LitheUI

/// Brightness, contrast, volume and the input in use, over DDC/CI.
///
/// On Apple Silicon the only route to a monitor's I2C bus is `IOAVService`, taken
/// from the `DCPAVServiceProxy` node that the display controller publishes. The
/// public `IOFramebuffer` I2C interface used on Intel does not exist here.
///
/// Wire format is the DDC/CI standard, wrapped by IOAVService's own addressing:
/// every packet goes to chip `0x37` at sub-address `0x51`, and the checksum seed
/// is `0x6E ^ 0x51` (destination address XOR sub-address) rather than the plain
/// `0x6E` used on a raw bus.
///
/// All I2C work happens on one serial queue. Monitors drop concurrent DDC traffic,
/// and a slider that fires per-frame would otherwise flood the bus.
final class DDCService: @unchecked Sendable {

    static let shared = DDCService()

    /// VCP feature codes (DDC/CI spec, Table 8-1).
    enum VCP: UInt8 {
        case brightness = 0x10
        case contrast   = 0x12
        /// Which connector the monitor is showing. See `MonitorInput`.
        case input      = 0x60
        case volume     = 0x62
        /// 1 is muted, 2 is not.
        case mute       = 0x8D
    }

    struct Reading {
        let current: UInt16
        let max: UInt16

        /// 0-100 regardless of the monitor's internal range.
        var percent: Int {
            guard max > 0 else { return 0 }
            return Int((Double(current) / Double(max) * 100).rounded())
        }
    }

    private let queue = DispatchQueue(label: "com.aliakpoyraz.lithe.ddc", qos: .userInitiated)

    private init() {}

    /// Whether this machine has a DDC path at all.
    var isSupported: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }

    // MARK: Public API

    /// Reads a VCP feature. Returns nil when the monitor does not answer.
    func read(_ feature: VCP, from displayID: CGDirectDisplayID) async -> Reading? {
        #if arch(arm64)
        if let cached = cache.value(for: displayID, feature: feature) { return cached }
        return await withCheckedContinuation { continuation in
            queue.async {
                let result = self.readSync(feature, displayID)
                if let result { self.cache.store(result, for: displayID, feature: feature) }
                continuation.resume(returning: result)
            }
        }
        #else
        return nil
        #endif
    }

    /// The same, asked up to three times. Behind some docks a monitor misses
    /// the first question or two after waking and answers the next.
    func readPatiently(_ feature: VCP, from displayID: CGDirectDisplayID) async -> Reading? {
        for attempt in 0..<3 {
            if attempt > 0 { try? await Task.sleep(for: .milliseconds(120)) }
            if Task.isCancelled { return nil }
            if attempt > 0 { findAgain(displayID) }
            if let reading = await read(feature, from: displayID) { return reading }
        }
        return nil
    }

    /// Writes a value as it is: an input's code, or muted and not muted.
    @discardableResult
    func write(_ feature: VCP, value: UInt16, to displayID: CGDirectDisplayID) async -> Bool {
        #if arch(arm64)
        return await withCheckedContinuation { continuation in
            queue.async {
                let ok = self.writeSync(feature, value, displayID)
                // What was read before no longer holds, and what the monitor
                // made of this is its own business: ask again next time.
                self.cache.forget(displayID, feature: feature)
                continuation.resume(returning: ok)
            }
        }
        #else
        return false
        #endif
    }

    /// Writes a 0-100 percentage, scaled into the monitor's own range.
    @discardableResult
    func write(_ feature: VCP, percent: Int, to displayID: CGDirectDisplayID) async -> Bool {
        #if arch(arm64)
        let clamped = min(max(percent, 0), 100)
        let maxValue = await read(feature, from: displayID)?.max ?? 100
        let raw = UInt16((Double(clamped) / 100 * Double(maxValue)).rounded())

        return await withCheckedContinuation { continuation in
            queue.async {
                let ok = self.writeSync(feature, raw, displayID)
                if ok {
                    self.cache.store(
                        Reading(current: raw, max: maxValue), for: displayID, feature: feature
                    )
                }
                continuation.resume(returning: ok)
            }
        }
        #else
        return false
        #endif
    }

    /// Drops cached services and readings. Call after any display reconfiguration —
    /// the IORegistry nodes are rebuilt and old handles go stale.
    func invalidate() {
        cache.clear()
        #if arch(arm64)
        serviceLock.lock()
        serviceMap = nil
        serviceLock.unlock()
        #endif
    }

    /// Lets go of a pairing made while the monitor was silent, so that asking
    /// again really asks it again.
    private func findAgain(_ displayID: CGDirectDisplayID) {
        #if arch(arm64)
        serviceLock.lock()
        defer { serviceLock.unlock() }
        if serviceMap?[displayID] == nil || silent.contains(displayID) { serviceMap = nil }
        #endif
    }

    // MARK: Reading cache

    /// A DDC round trip costs ~40 ms of mandated wait, so repeated reads while a
    /// menu is open must not hit the bus.
    private let cache = ReadingCache()

    private final class ReadingCache: @unchecked Sendable {
        private struct Key: Hashable {
            let displayID: CGDirectDisplayID
            let feature: UInt8
        }
        private struct Entry {
            let reading: Reading
            let time: Date
        }

        private let lock = NSLock()
        private var storage: [Key: Entry] = [:]
        private let ttl: TimeInterval = 5

        func value(for displayID: CGDirectDisplayID, feature: VCP) -> Reading? {
            lock.lock()
            defer { lock.unlock() }
            guard let entry = storage[Key(displayID: displayID, feature: feature.rawValue)],
                  Date().timeIntervalSince(entry.time) < ttl
            else { return nil }
            return entry.reading
        }

        func store(_ reading: Reading, for displayID: CGDirectDisplayID, feature: VCP) {
            lock.lock()
            storage[Key(displayID: displayID, feature: feature.rawValue)] =
                Entry(reading: reading, time: Date())
            lock.unlock()
        }

        func forget(_ displayID: CGDirectDisplayID, feature: VCP) {
            lock.lock()
            storage[Key(displayID: displayID, feature: feature.rawValue)] = nil
            lock.unlock()
        }

        func clear() {
            lock.lock()
            storage.removeAll()
            lock.unlock()
        }
    }

    #if arch(arm64)

    // MARK: Apple Silicon transport

    private static let chipAddress: UInt32 = 0x37
    private static let subAddress: UInt32 = 0x51
    /// DDC destination address XOR the sub-address IOAVService prepends for us.
    private static let checksumSeed: UInt8 = 0x6E ^ 0x51
    /// The spec's minimum wait between a Get request and its reply.
    private static let replyDelay: TimeInterval = 0.04

    private var serviceMap: [CGDirectDisplayID: IOAVServiceRef]?
    /// Displays whose endpoint did not answer the probe.
    private var silent: Set<CGDirectDisplayID> = []
    private let serviceLock = NSLock()

    private func writeSync(_ feature: VCP, _ value: UInt16, _ displayID: CGDirectDisplayID) -> Bool {
        guard let service = service(for: displayID) else { return false }

        // Set VCP Feature: length-flagged 0x84, opcode 0x03, code, value hi, value lo.
        var packet: [UInt8] = [
            0x84, 0x03, feature.rawValue,
            UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF),
        ]
        packet.append(Self.checksum(packet))

        let result = IOAVServiceWriteI2C(
            service, Self.chipAddress, Self.subAddress, &packet, UInt32(packet.count)
        )
        if result != kIOReturnSuccess {
            Log.ddc.error("write VCP 0x\(String(feature.rawValue, radix: 16), privacy: .public) failed: \(result)")
        }
        return result == kIOReturnSuccess
    }

    private func readSync(_ feature: VCP, _ displayID: CGDirectDisplayID) -> Reading? {
        guard let service = service(for: displayID) else { return nil }

        // Get VCP Feature request: 0x82, opcode 0x01, code.
        var request: [UInt8] = [0x82, 0x01, feature.rawValue]
        request.append(Self.checksum(request))

        guard IOAVServiceWriteI2C(
            service, Self.chipAddress, Self.subAddress, &request, UInt32(request.count)
        ) == kIOReturnSuccess else { return nil }

        Thread.sleep(forTimeInterval: Self.replyDelay)

        // Reply: [src, len, 0x02, result, code echo, type, max hi, max lo, cur hi, cur lo, checksum]
        var reply = [UInt8](repeating: 0, count: 12)
        guard IOAVServiceReadI2C(
            service, Self.chipAddress, Self.subAddress, &reply, UInt32(reply.count)
        ) == kIOReturnSuccess else { return nil }

        // Byte 3 is the result code; anything but zero means "unsupported feature".
        guard reply[2] == 0x02, reply[3] == 0x00, reply[4] == feature.rawValue else {
            Log.ddc.debug("VCP 0x\(String(feature.rawValue, radix: 16), privacy: .public) not supported by display")
            return nil
        }

        return Reading(
            current: UInt16(reply[8]) << 8 | UInt16(reply[9]),
            max: UInt16(reply[6]) << 8 | UInt16(reply[7])
        )
    }

    private static func checksum(_ bytes: [UInt8]) -> UInt8 {
        bytes.reduce(checksumSeed, ^)
    }

    // MARK: Service discovery

    private func service(for displayID: CGDirectDisplayID) -> IOAVServiceRef? {
        serviceLock.lock()
        defer { serviceLock.unlock() }

        if serviceMap == nil { serviceMap = buildServiceMap() }
        return serviceMap?[displayID]
    }

    /// Pairs each external display with the I2C endpoint that drives it.
    ///
    /// Matching is by the output both are on (`DisplayPort`), because the
    /// IORegistry order does not track the window server's display order. Where
    /// the system does not say, a single display and a single endpoint left over
    /// belong together.
    ///
    /// An endpoint that misses the probe is kept for the display on its output:
    /// a monitor still waking up, or one that obeys without ever replying, can
    /// be written to all the same.
    private func buildServiceMap() -> [CGDirectDisplayID: IOAVServiceRef] {
        silent = []
        let externals = ScreenInfo.online().filter { $0.supportsDDC }
        guard !externals.isEmpty else { return [:] }

        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator
        ) == KERN_SUCCESS else {
            Log.ddc.error("no DCPAVServiceProxy nodes in IORegistry")
            return [:]
        }
        defer { IOObjectRelease(iterator) }

        var candidates: [(service: IOAVServiceRef, port: String?, answers: Bool)] = []
        var entry = IOIteratorNext(iterator)
        while entry != IO_OBJECT_NULL {
            defer {
                let consumed = entry
                entry = IOIteratorNext(iterator)
                IOObjectRelease(consumed)
            }

            // Skip the internal panel's controller. Some drivers omit the key
            // entirely, so a missing value is treated as a candidate.
            if let location = property(entry, "Location") as? String, location != "External" {
                continue
            }
            guard let service = IOAVServiceCreateWithService(kCFAllocatorDefault, entry) else {
                continue
            }
            var probe = [UInt8](repeating: 0, count: 32)
            let answers = IOAVServiceReadI2C(
                service, Self.chipAddress, Self.subAddress, &probe, 32
            ) == kIOReturnSuccess

            candidates.append((service, port(of: entry), answers))
        }

        if !candidates.contains(where: \.answers) { Log.ddc.error("no DCPAVServiceProxy answered I2C") }

        var map: [CGDirectDisplayID: IOAVServiceRef] = [:]
        var unpaired: [(id: CGDirectDisplayID, port: String?)] = []

        for screen in externals {
            let port = DisplayRecord.port(of: screen.displayID)
            guard let port, let index = candidates.firstIndex(where: { $0.port == port }) else {
                unpaired.append((screen.displayID, port))
                continue
            }
            let endpoint = candidates.remove(at: index)
            map[screen.displayID] = endpoint.service
            if !endpoint.answers { silent.insert(screen.displayID) }
        }

        // With more than one of either, guessing would mean dimming the wrong
        // monitor, so leave them unmapped. Two known outputs that differ are
        // not a pair either.
        let left = candidates.filter(\.answers)
        if unpaired.count == 1, left.count == 1, unpaired[0].port == nil || left[0].port == nil {
            map[unpaired[0].id] = left[0].service
        } else if !unpaired.isEmpty {
            Log.ddc.warning("\(unpaired.count) display(s) left unmatched to an I2C endpoint")
        }

        return map
    }

    private func port(of entry: io_service_t) -> String? {
        guard let path = IORegistryEntryCopyPath(entry, kIOServicePlane)?.takeRetainedValue() else { return nil }
        return DisplayPort.name(in: path as String)
    }

    private func property(_ entry: io_service_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
    }

    #endif
}
