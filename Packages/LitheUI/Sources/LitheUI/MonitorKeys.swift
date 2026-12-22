import CoreGraphics
import Foundation

/// The brightness and volume keys, and which of them Lithe takes.
///
/// macOS drives its own displays and speakers with these keys and leaves an
/// external monitor alone. Lithe takes a key only when the system would do
/// nothing useful with it; everything else goes through untouched.
public enum MonitorKey: Equatable, Hashable, Sendable {
    case brightnessUp, brightnessDown, volumeUp, volumeDown, mute

    public var isVolume: Bool {
        switch self {
        case .volumeUp, .volumeDown, .mute: return true
        case .brightnessUp, .brightnessDown: return false
        }
    }

    // MARK: Reading an event

    /// A special key as the system-defined event packs it: the key in the high
    /// half of `data1`, its state in the byte under that.
    public struct Press: Equatable, Sendable {
        public let key: MonitorKey
        public let isDown: Bool
        /// The key is being held and this is the keyboard saying so again.
        public let isRepeat: Bool

        public init(key: MonitorKey, isDown: Bool, isRepeat: Bool = false) {
            self.key = key
            self.isDown = isDown
            self.isRepeat = isRepeat
        }

        public init?(data1: Int) {
            // The numbers are `NX_KEYTYPE_…` from IOKit's ev_keymap.h.
            switch (data1 >> 16) & 0xFFFF {
            case 0: key = .volumeUp
            case 1: key = .volumeDown
            case 2: key = .brightnessUp
            case 3: key = .brightnessDown
            case 7: key = .mute
            default: return nil
            }
            isDown = (data1 >> 8) & 0xFF == 0x0A
            isRepeat = data1 & 1 == 1
        }

        /// The brightness keys of some keyboards arrive as ordinary keys.
        public init?(keyCode: Int64, isDown: Bool, isRepeat: Bool = false) {
            switch keyCode {
            case 144: key = .brightnessUp
            case 145: key = .brightnessDown
            default: return nil
            }
            self.isDown = isDown
            self.isRepeat = isRepeat
        }
    }

    // MARK: One press, one owner

    /// Decides once per press whose key it is. The pointer can cross to another
    /// display while a key is held, and the modifiers can change; the repeats
    /// and the release still go where the press went. An app that saw a key go
    /// down and never come up would think it is held for good.
    public struct Hold: Equatable, Sendable {

        public enum Verdict: Equatable, Sendable {
            /// The system's.
            case pass
            /// Lithe's, with nothing to do for it.
            case swallow
            case act(uuid: String, step: Double)
        }

        /// Keys whose press was Lithe's.
        private var kept: Set<MonitorKey> = []

        public init() {}

        /// - Parameters:
        ///   - target: the display the key would be for right now.
        ///   - step: nil for modifiers that mean something else to macOS.
        public mutating func decide(_ press: Press, target: String?, step: Double?) -> Verdict {
            let key = press.key
            guard press.isDown else {
                return kept.remove(key) == nil ? .pass : .swallow
            }
            if press.isRepeat {
                guard kept.contains(key) else { return .pass }
                // Muting is not something to do ten times.
                guard key != .mute, let target, let step else { return .swallow }
                return .act(uuid: target, step: step)
            }
            // A new press, even if the last release never arrived.
            guard let target, let step else {
                kept.remove(key)
                return .pass
            }
            kept.insert(key)
            return .act(uuid: target, step: step)
        }

        /// The tap was off for a while: whatever was held may have been let go.
        public mutating func reset() { kept = [] }
    }

    // MARK: How far

    /// One sixteenth as the system does it, half of that with Shift, a quarter
    /// with Shift and Option. Nil for combinations that mean something else to
    /// macOS: Option alone opens System Settings.
    public static func step(shift: Bool, option: Bool, control: Bool, command: Bool) -> Double? {
        guard !control, !command else { return nil }
        switch (shift, option) {
        case (false, false): return 6.25
        case (true, false): return 6.25 / 2
        case (true, true): return 6.25 / 4
        case (false, true): return nil
        }
    }

    // MARK: Whose key it is

    /// What the callback needs to decide by itself. It must not ask the window
    /// server or CoreAudio anything, so this is prepared ahead of time.
    public struct Routing: Equatable, Sendable {

        public struct Display: Equatable, Sendable {
            public let uuid: String
            /// In the global space events use: origin at the top left.
            public let frame: CGRect
            /// The system leaves this display's brightness alone and Lithe can
            /// set it.
            public let takesBrightness: Bool

            public init(uuid: String, frame: CGRect, takesBrightness: Bool) {
                self.uuid = uuid
                self.frame = frame
                self.takesBrightness = takesBrightness
            }
        }

        public var displays: [Display]
        /// The monitor whose own speakers are playing, when the system cannot
        /// set their volume.
        public var volumeDisplay: String?

        public init(displays: [Display] = [], volumeDisplay: String? = nil) {
            self.displays = displays
            self.volumeDisplay = volumeDisplay
        }

        /// Which monitor's speakers an output is, when the monitor is the only
        /// one who can set how loud they are.
        ///
        /// - Parameter monitors: those that answered about their volume. The
        ///   sound device and the display carry the same name, both from the
        ///   monitor itself; with a single monitor there is nothing to tell apart.
        /// - Parameter externals: how many external displays are connected,
        ///   those that did not answer included. The sound may be a silent one's.
        public static func speaker(
            output: String, isDisplay: Bool, systemSetsVolume: Bool,
            monitors: [(uuid: String, name: String)], externals: Int
        ) -> String? {
            guard isDisplay, !systemSetsVolume else { return nil }
            let named = monitors.filter { $0.name.compare(output, options: .caseInsensitive) == .orderedSame }
            if named.count == 1 { return named[0].uuid }
            return monitors.count == 1 && externals == 1 ? monitors[0].uuid : nil
        }

        /// The display a key is for, or nil when it is the system's.
        public func target(of key: MonitorKey, at point: CGPoint) -> String? {
            if key.isVolume { return volumeDisplay }
            guard let display = displays.first(where: { $0.frame.contains(point) }) else { return nil }
            return display.takesBrightness ? display.uuid : nil
        }
    }
}
