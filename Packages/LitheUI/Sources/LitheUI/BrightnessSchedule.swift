import Foundation

/// A day of brightness: at these moments, to these levels.
///
/// The arithmetic only. What it is applied to, and when it keeps quiet, is the
/// app's.
public struct BrightnessSchedule: Codable, Equatable, Sendable {

    public enum Moment: Codable, Equatable, Hashable, Sendable {
        case sunrise
        case sunset
        /// Minutes after midnight, by the clock on the wall.
        case time(Int)
    }

    public struct Rule: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var moment: Moment
        /// On Lithe's own scale: under zero the picture is darkened too.
        public var level: Double
        public var isOn: Bool

        public init(id: UUID = UUID(), moment: Moment, level: Double, isOn: Bool = true) {
            self.id = id
            self.moment = moment
            self.level = level
            self.isOn = isOn
        }

        /// A schedule can come from a settings file somebody else wrote, so what
        /// is outside the day or the scale is brought back in.
        public init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            var moment = try box.decode(Moment.self, forKey: .moment)
            if case .time(let minute) = moment { moment = .time(min(max(minute, 0), 1439)) }
            self.init(
                id: try box.decode(UUID.self, forKey: .id),
                moment: moment,
                level: min(max(try box.decode(Double.self, forKey: .level), BrightnessScale.lowest), 100),
                isOn: try box.decode(Bool.self, forKey: .isOn)
            )
        }
    }

    public var rules: [Rule]
    /// `SunPlace.id`; nil until one is chosen, and then the time zone's guess.
    public var place: String?
    /// The displays that follow it.
    public var displays: Set<String>

    public init(rules: [Rule] = BrightnessSchedule.standardRules, place: String? = nil, displays: Set<String> = []) {
        self.rules = rules
        self.place = place
        self.displays = displays
    }

    public static var standardRules: [Rule] {
        [
            Rule(moment: .sunrise, level: 100),
            Rule(moment: .sunset, level: 40),
            Rule(moment: .time(23 * 60), level: -10),
        ]
    }

    /// How long a change takes. A jump is seen; this is not.
    public static let glide = 10.0

    // MARK: A day

    /// One change as it falls on a given day.
    public struct Change: Equatable, Sendable {
        public let minute: Double
        public let level: Double
        public let rule: UUID
    }

    /// The day's changes in order. A rule tied to a sun that does not rise or
    /// set is left out; of two at the same minute the later one in the list wins.
    public func changes(sun: (sunrise: Double, sunset: Double)?) -> [Change] {
        var byMinute: [Double: Change] = [:]
        for rule in rules where rule.isOn {
            let minute: Double
            switch rule.moment {
            case .sunrise:
                guard let sun else { continue }
                minute = sun.sunrise
            case .sunset:
                guard let sun else { continue }
                minute = sun.sunset
            case .time(let value):
                minute = Double(min(max(value, 0), 1439))
            }
            byMinute[minute] = Change(minute: minute, level: rule.level, rule: rule.id)
        }
        return byMinute.values.sorted { $0.minute < $1.minute }
    }

    /// The level at a minute of the day. Before the first change it is still
    /// the last one's, carried over from the evening before.
    public static func level(at minute: Double, in changes: [Change]) -> Double? {
        guard let last = changes.last else { return nil }
        guard let index = changes.lastIndex(where: { $0.minute <= minute }) else {
            // The night's change may still be on its way across midnight.
            let since = minute + 1440 - last.minute
            let before = changes.count > 1 ? changes[changes.count - 2].level : last.level
            return blend(from: before, to: last.level, after: since)
        }
        let previous = index > 0 ? changes[index - 1].level : last.level
        return blend(from: previous, to: changes[index].level, after: minute - changes[index].minute)
    }

    private static func blend(from: Double, to: Double, after minutes: Double) -> Double {
        let share = min(max(minutes / glide, 0), 1)
        return from + (to - from) * share
    }

    /// How long nothing can change, in seconds: ten while a change is on its
    /// way, otherwise until the next one, looking in every ten minutes in case
    /// the clock or the sun moved.
    public static func pause(at minute: Double, in changes: [Change]) -> TimeInterval {
        let gliding = changes.contains { change in
            let since = minute - change.minute
            return (0..<glide).contains(since) || (0..<glide).contains(since + 1440)
        }
        if gliding { return 10 }
        let next = changes.first { $0.minute > minute }?.minute ?? 1440
        return min(max((next - minute) * 60, 1), 600)
    }

    /// The 24 columns of the day's picture, each at the middle of its hour.
    public static func hours(of changes: [Change]) -> [Double] {
        guard !changes.isEmpty else { return [] }
        return (0..<24).compactMap { level(at: Double($0) * 60 + 30, in: changes) }
    }

    // MARK: With a calendar

    public var sunPlace: SunPlace { SunPlace.named(place) ?? .guess() }

    /// Sunrise and sunset as minutes of the local day.
    public func sunMinutes(on date: Date, calendar: Calendar = .current) -> (sunrise: Double, sunset: Double)? {
        let place = sunPlace
        guard let day = SunTimes.day(date, latitude: place.latitude, longitude: place.longitude, calendar: calendar) else { return nil }
        return (Self.minute(of: day.sunrise, calendar: calendar), Self.minute(of: day.sunset, calendar: calendar))
    }

    public func level(at date: Date, calendar: Calendar = .current) -> Double? {
        Self.level(at: Self.minute(of: date, calendar: calendar), in: changes(sun: sunMinutes(on: date, calendar: calendar)))
    }

    public func pause(at date: Date, calendar: Calendar = .current) -> TimeInterval {
        Self.pause(at: Self.minute(of: date, calendar: calendar), in: changes(sun: sunMinutes(on: date, calendar: calendar)))
    }

    /// When a schedule that was overruled by hand speaks again: at the first
    /// change of a day that has not begun yet. Not at midnight — someone who
    /// raised the brightness at half past eleven is still sitting there at
    /// twelve — and for a change made at half past twelve that is this morning.
    public func resumes(after date: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: date)
        if let first = firstChange(on: today, calendar: calendar), date < first { return first }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86400)
        return firstChange(on: tomorrow, calendar: calendar) ?? tomorrow
    }

    private func firstChange(on day: Date, calendar: Calendar) -> Date? {
        guard let first = changes(sun: sunMinutes(on: day, calendar: calendar)).first?.minute else { return nil }
        return calendar.date(bySettingHour: Int(first) / 60, minute: Int(first) % 60, second: 0, of: day)
            ?? day.addingTimeInterval(first * 60)
    }

    static func minute(of date: Date, calendar: Calendar) -> Double {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double((parts.hour ?? 0) * 60 + (parts.minute ?? 0)) + Double(parts.second ?? 0) / 60
    }
}
