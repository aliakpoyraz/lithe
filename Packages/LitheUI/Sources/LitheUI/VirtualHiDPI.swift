import Foundation

/// The arithmetic behind the virtual HiDPI display, kept free of any display so
/// it can be tested.
///
/// The trick itself lives in the app: a virtual display draws the desktop at
/// twice the resolution and the physical panel mirrors it. What is decided here
/// is *which* desktop sizes are worth offering for a given panel — sizes on the
/// panel's own aspect ratio, so the mirror fills the glass without bars, and
/// small enough that the doubled backing store stays within what the GPU is
/// asked to scan out.
public enum VirtualHiDPI {

    /// A logical desktop size in points.
    public struct Size: Hashable, Sendable, CustomStringConvertible {
        public let width: Int
        public let height: Int

        public init(width: Int, height: Int) {
            self.width = width
            self.height = height
        }

        /// The backing store a HiDPI mode of this size draws into.
        public var backing: Size { Size(width: width * 2, height: height * 2) }

        public var description: String { "\(width) × \(height)" }
    }

    /// How much of the panel's width each offered desktop is. 1 keeps the
    /// desktop the size it was and only doubles the drawing; 0.75 is the
    /// "looks like 1080p" of a 1440p panel; 0.5 is pixel-doubled.
    public static let widthShares: [Double] = [1, 0.9, 0.8, 0.75, 0.625, 0.5]

    /// Largest backing store offered: 8K UHD. A 4K panel at its own size
    /// already needs all of it, and those panels get HiDPI from macOS anyway.
    public static let maxBacking = Size(width: 7680, height: 4320)

    /// Smallest desktop worth offering, the same floor the mode list uses.
    public static let minimum = Size(width: 640, height: 480)

    /// Above this the reduced aspect ratio is too coarse to step along —
    /// 1366 × 768 reduces to 683 : 384 — and sizes are rounded instead.
    static let latticeLimit = 64

    /// Desktop sizes worth offering for a panel, largest first.
    ///
    /// - Parameter panel: the panel's own pixel grid, i.e. its largest 1× mode.
    public static func candidates(forPanel panel: Size) -> [Size] {
        guard panel.width > 0, panel.height > 0 else { return [] }

        let divisor = gcd(panel.width, panel.height)
        let unit = Size(width: panel.width / divisor, height: panel.height / divisor)
        let usesLattice = unit.width <= latticeLimit && unit.height <= latticeLimit

        var result: [Size] = []
        for share in widthShares {
            let ideal = Double(panel.width) * share
            let size = usesLattice
                ? latticeSize(unit: unit, ideal: ideal)
                : roundedSize(panel: panel, ideal: ideal)

            guard size.width <= panel.width, size.height <= panel.height else { continue }
            guard size.width >= minimum.width, size.height >= minimum.height else { continue }
            guard size.backing.width <= maxBacking.width,
                  size.backing.height <= maxBacking.height else { continue }
            if !result.contains(size) { result.append(size) }
        }
        return result
    }

    /// The candidates macOS does not already offer as HiDPI modes. An empty
    /// result means the virtual display has nothing to add for this panel.
    public static func missing(from candidates: [Size], offered: Set<Size>) -> [Size] {
        candidates.filter { !offered.contains($0) }
    }

    /// A 32-bit identity derived from a display UUID, the same on every launch.
    ///
    /// The virtual display's own UUID is built from its vendor, product and
    /// serial number. Deriving the serial from the physical panel keeps that
    /// UUID stable, so macOS remembers the virtual display's arrangement the way
    /// it remembers a real one. `Hasher` would not do: it is seeded per process.
    public static func stableSerial(for uuid: String) -> UInt32 {
        // FNV-1a.
        var hash: UInt32 = 2_166_136_261
        for byte in uuid.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        // Zero reads as "no serial" to the window server.
        return hash == 0 ? 1 : hash
    }

    // MARK: Helpers

    /// A whole multiple of the aspect ratio near `ideal`, with both sides even
    /// so the desktop halves cleanly.
    private static func latticeSize(unit: Size, ideal: Double) -> Size {
        let step = (unit.width.isMultiple(of: 2) && unit.height.isMultiple(of: 2)) ? 1 : 2
        let multiple = max(step, Int((ideal / Double(unit.width * step)).rounded()) * step)
        return Size(width: unit.width * multiple, height: unit.height * multiple)
    }

    /// For ratios with no usable lattice: width to a multiple of eight, height
    /// following the panel's ratio to the nearest even number. The panel's own
    /// size is kept exactly.
    private static func roundedSize(panel: Size, ideal: Double) -> Size {
        if Int(ideal.rounded()) >= panel.width { return panel }
        let width = Int((ideal / 8).rounded()) * 8
        let height = Int((Double(width) * Double(panel.height) / Double(panel.width) / 2).rounded()) * 2
        return Size(width: width, height: height)
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int {
        var (a, b) = (abs(a), abs(b))
        while b != 0 { (a, b) = (b, a % b) }
        return max(a, 1)
    }
}
