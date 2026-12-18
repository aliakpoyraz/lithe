import Foundation

// The decisions behind Lithe's mouse handling, kept free of event taps so they
// can be tested. The taps themselves only read fields, ask these types, and
// write the answer back.

// MARK: - Wheel direction

/// One axis of a wheel event, in the three units macOS reports it in.
public struct WheelDelta: Equatable, Sendable {
    public var line: Int64
    public var point: Double
    public var fixed: Double

    public init(line: Int64, point: Double, fixed: Double) {
        self.line = line
        self.point = point
        self.fixed = fixed
    }

    public var flipped: WheelDelta {
        WheelDelta(line: -line, point: -point, fixed: -fixed)
    }
}

/// Both axes of a wheel event.
public struct WheelAxes: Equatable, Sendable {
    public var vertical: WheelDelta
    public var horizontal: WheelDelta

    public init(vertical: WheelDelta, horizontal: WheelDelta) {
        self.vertical = vertical
        self.horizontal = horizontal
    }

    /// The same movement with the chosen axes turned around. All three units
    /// of an axis flip together: an app reads whichever one it likes, and a
    /// half-flipped event scrolls one way in Safari and the other in Terminal.
    public func reversed(vertical flipsVertical: Bool, horizontal flipsHorizontal: Bool) -> WheelAxes {
        WheelAxes(
            vertical: flipsVertical ? vertical.flipped : vertical,
            horizontal: flipsHorizontal ? horizontal.flipped : horizontal
        )
    }
}

// MARK: - Buttons

/// The extra buttons of an ordinary mouse, by the number macOS gives them.
/// Left and right (0 and 1) are never touched.
public enum MouseButton: Int, CaseIterable, Identifiable, Sendable {
    case middle = 2
    case back = 3
    case forward = 4

    public var id: Int { rawValue }

    /// Stable name for preferences and string keys.
    public var key: String {
        switch self {
        case .middle: return "middle"
        case .back: return "back"
        case .forward: return "forward"
        }
    }
}

/// What a button can be told to do. Deliberately short: each one is a thing
/// people reach for the keyboard or the trackpad to do several times an hour.
public enum MouseAction: String, CaseIterable, Identifiable, Sendable {
    /// The button reaches apps as it always did.
    case none
    case back
    case forward
    case missionControl
    case appExpose
    case launchpad
    case showDesktop

    public var id: String { rawValue }
}

/// Which action each button has.
public struct MouseButtonMap: Equatable, Sendable {

    private var actions: [MouseButton: MouseAction]

    /// The side buttons go back and forward — what they are printed with — and
    /// the middle button keeps opening links in new tabs.
    public static let standard = MouseButtonMap(raw: [.middle: .none, .back: .back, .forward: .forward])

    /// Nothing mapped. The default until the person turns mapping on: apps
    /// such as VS Code and Chrome already handle the side buttons themselves,
    /// and an update must not start rewriting them (⌘[ outdents in editors).
    public static let off = MouseButtonMap(raw: [.middle: .none, .back: .none, .forward: .none])

    private init(raw: [MouseButton: MouseAction]) {
        actions = raw
    }

    /// Reads what was saved. Nothing saved means mapping is off; a button
    /// missing from a saved map, or saved with an action this version does not
    /// know, gets its standard action.
    public init(stored: [String: Any]?) {
        guard let stored else { self = .off; return }
        var actions: [MouseButton: MouseAction] = [:]
        for button in MouseButton.allCases {
            let saved = (stored[button.key] as? String).flatMap(MouseAction.init(rawValue:))
            actions[button] = saved ?? Self.standard[button]
        }
        self.actions = actions
    }

    public var stored: [String: String] {
        Dictionary(uniqueKeysWithValues: MouseButton.allCases.map { ($0.key, self[$0].rawValue) })
    }

    public subscript(button: MouseButton) -> MouseAction {
        get { actions[button] ?? .none }
        set { actions[button] = newValue }
    }

    /// `.none` for a button Lithe has nothing to do with, left and right included.
    public func action(forButtonNumber number: Int64) -> MouseAction {
        guard let button = MouseButton(rawValue: Int(number)) else { return .none }
        return self[button]
    }

    /// Whether any button needs the event tap at all.
    public var isActive: Bool {
        MouseButton.allCases.contains { self[$0] != .none }
    }
}

/// Decides, event by event, what happens to a button press.
///
/// A mapped button is taken whole: its press runs the action, and the drags and
/// the release that follow are swallowed too, so no app ever sees half of a
/// click. The press is what decides — a mapping changed while the button is
/// held does not leave an orphan release reaching an app, or swallow one that
/// belongs to a press the app did see.
public struct MouseButtonGate: Sendable {

    public enum Phase: Sendable {
        case down, dragged, up
    }

    public enum Decision: Equatable, Sendable {
        case pass
        case swallow
        case perform(MouseAction)
    }

    private var held: Set<Int64> = []

    public init() {}

    public mutating func decide(_ phase: Phase, button: Int64, map: MouseButtonMap) -> Decision {
        switch phase {
        case .down:
            let action = map.action(forButtonNumber: button)
            guard action != .none else {
                held.remove(button)
                return .pass
            }
            held.insert(button)
            return .perform(action)
        case .dragged:
            return held.contains(button) ? .swallow : .pass
        case .up:
            return held.remove(button) != nil ? .swallow : .pass
        }
    }

    /// Forgets presses in flight, for when the tap is switched off mid-click.
    public mutating func reset() {
        held.removeAll()
    }
}
