import Foundation

/// The arithmetic behind Lithe's brightness scale, kept free of any display so
/// it can be tested.
///
/// A level runs from `lowest` to 100. From 0 up it is backlight. Below zero the
/// backlight has nothing left to give and the picture is darkened instead: the
/// level then maps to the share of the signal that is let through, which never
/// falls under the floor.
public enum BrightnessScale {

    /// The bottom of the scale: a third of the slider lies below zero.
    public static let lowest: Double = -50

    /// The hardware reading under which the backlight counts as "at the bottom".
    /// Monitors round, and a panel that reports 1 after being told 0 is still
    /// as dim as it goes.
    public static let bottomTolerance: Double = 1.5

    /// Share of the signal let through, 0…1, for a level.
    ///
    /// - Parameter softwareOnly: the display has no backlight control, so its
    ///   whole 0…100 range is darkening and 100 is the untouched picture.
    public static func factor(level: Double, floor: Double, softwareOnly: Bool) -> Double {
        let floor = min(max(floor, 0), 1)
        if softwareOnly {
            let share = min(max(level, 0), 100) / 100
            return floor + (1 - floor) * share
        }
        guard level < 0 else { return 1 }
        let depth = min(level / lowest, 1)
        return 1 - depth * (1 - floor)
    }

    /// Backlight value for a 0…100 level, on a panel whose backlight must not
    /// go under `minimum` — the built-in display switches off at zero.
    public static func raw(fromPercent percent: Double, minimum: Double) -> Double {
        let share = min(max(percent, 0), 100) / 100
        return minimum + (1 - minimum) * share
    }

    public static func percent(fromRaw raw: Double, minimum: Double) -> Double {
        guard minimum < 1 else { return 0 }
        return min(max((raw - minimum) / (1 - minimum), 0), 1) * 100
    }

    /// The level to come back to after a relaunch or a reconnect.
    ///
    /// A saved darkening returns only while the backlight is still at the
    /// bottom. If the brightness was raised some other way in the meantime, the
    /// person has plainly asked for a brighter screen and gets it.
    public static func restored(hardware: Double, savedDim: Double?, allowsBelowZero: Bool) -> Double {
        guard allowsBelowZero, let savedDim, savedDim < 0, hardware <= bottomTolerance else { return hardware }
        return max(savedDim, lowest)
    }

    // MARK: Above 100

    /// The top of the scale on a display with HDR headroom: the mirror of
    /// `lowest`, so the slider carries the same marked stretch at either end.
    /// From 100 up the backlight is already at its top and the picture itself
    /// is lifted into the range the panel otherwise keeps for HDR highlights.
    public static let highest: Double = 100 - lowest

    /// What the picture is multiplied by at the top of the scale. Twice SDR
    /// white is what an XDR panel holds across the whole screen (500 to 1000
    /// nits); asking for more would only clip.
    public static let peakBoost: Double = 2

    /// Headroom at or under this means the display has not switched into
    /// extended range yet.
    public static let headroomThreshold: Double = 1.05

    /// Asked for while the headroom is still opening: enough over 1 to wake the
    /// extended range, little enough that the brief clip it causes is hard to see.
    public static let wakeBoost: Double = 1.1

    /// Under this share of charge, on battery, the boost turns itself off.
    public static let boostBatteryFloor: Double = 0.2

    /// The multiplier a level asks for, 1 up to `peakBoost`.
    public static func boost(level: Double) -> Double {
        guard level > 100 else { return 1 }
        let height = min((level - 100) / (highest - 100), 1)
        return 1 + height * (peakBoost - 1)
    }

    /// The multiplier that can be applied right now: what the level asks for,
    /// held to the headroom the display reports so that nothing clips.
    public static func appliedBoost(level: Double, headroom: Double) -> Double {
        let wanted = boost(level: level)
        guard wanted > 1 else { return 1 }
        guard headroom > headroomThreshold else { return min(wanted, wakeBoost) }
        return min(wanted, headroom)
    }

    /// Whether the power situation allows a boost at all. Unknown charge, or a
    /// Mac on the charger, never blocks it.
    public static func boostAllowed(onBattery: Bool, charge: Double?) -> Bool {
        guard onBattery, let charge else { return true }
        return charge >= boostBatteryFloor
    }

    /// A boost lives for the session only and is never saved. When the
    /// displays are read again (a panel opening, a reconnect) one in progress
    /// is kept only while the backlight is still at its top and the display can
    /// still take it; brightness lowered with the keys in the meantime ends it.
    public static func keptBoost(current: Double?, hardware: Double, canBoost: Bool) -> Double? {
        guard canBoost, let current, current > 100, hardware >= 100 - bottomTolerance else { return nil }
        return min(current, highest)
    }
}
