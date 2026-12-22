import Foundation

/// When the sun comes up and goes down, worked out here from a place and a day.
///
/// The usual sunrise equation, good to a minute or two away from the poles,
/// which is far finer than anyone needs their monitor dimmed. It exists so that
/// following the sun needs neither the Location permission nor the network.
public enum SunTimes {

    public struct Day: Equatable, Sendable {
        public let sunrise: Date
        public let sunset: Date
    }

    /// Nil where the sun does not rise or does not set that day.
    public static func day(_ date: Date, latitude: Double, longitude: Double, calendar: Calendar) -> Day? {
        // Noon of the local day keeps the day number right in every time zone.
        let noon = calendar.startOfDay(for: date).addingTimeInterval(12 * 3600)
        let julian = noon.timeIntervalSince1970 / 86400 + 2440587.5
        let cycle = (julian - 2451545.0 + longitude / 360).rounded()
        let meanNoon = cycle - longitude / 360

        let anomaly = (357.5291 + 0.98560028 * meanNoon).truncatingRemainder(dividingBy: 360)
        let m = radians(anomaly)
        let centre = 1.9148 * sin(m) + 0.02 * sin(2 * m) + 0.0003 * sin(3 * m)
        let ecliptic = radians((anomaly + centre + 180 + 102.9372).truncatingRemainder(dividingBy: 360))
        let transit = 2451545.0 + meanNoon + 0.0053 * sin(m) - 0.0069 * sin(2 * ecliptic)

        let declination = asin(sin(ecliptic) * sin(radians(23.4397)))
        let phi = radians(latitude)
        // −0.833°: the upper edge of the disc, bent up by the air.
        let cosine = (sin(radians(-0.833)) - sin(phi) * sin(declination)) / (cos(phi) * cos(declination))
        guard (-1...1).contains(cosine) else { return nil }
        let half = acos(cosine) / (2 * .pi)

        func moment(_ julian: Double) -> Date { Date(timeIntervalSince1970: (julian - 2440587.5) * 86400) }
        return Day(sunrise: moment(transit - half), sunset: moment(transit + half))
    }

    private static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
}

/// A city to take the sun from. Names are the same in both languages but for a
/// few, which carry their own.
public struct SunPlace: Equatable, Hashable, Identifiable, Sendable {

    public let id: String
    public let latitude: Double
    public let longitude: Double
    /// The Mac's own time zone picks the first city that names it.
    let zone: String

    init(_ id: String, _ latitude: Double, _ longitude: Double, _ zone: String) {
        self.id = id
        self.latitude = latitude
        self.longitude = longitude
        self.zone = zone
    }

    public static let all: [SunPlace] = [
        .init("İstanbul", 41.01, 28.98, "Europe/Istanbul"),
        .init("Ankara", 39.93, 32.86, "Europe/Istanbul"),
        .init("İzmir", 38.42, 27.14, "Europe/Istanbul"),
        .init("Antalya", 36.90, 30.70, "Europe/Istanbul"),
        .init("Bursa", 40.19, 29.06, "Europe/Istanbul"),
        .init("Adana", 37.00, 35.32, "Europe/Istanbul"),
        .init("Gaziantep", 37.07, 37.38, "Europe/Istanbul"),
        .init("Trabzon", 41.00, 39.72, "Europe/Istanbul"),
        .init("Diyarbakır", 37.91, 40.24, "Europe/Istanbul"),
        .init("Van", 38.49, 43.38, "Europe/Istanbul"),
        .init("Amsterdam", 52.37, 4.90, "Europe/Amsterdam"),
        .init("Athens", 37.98, 23.73, "Europe/Athens"),
        .init("Baku", 40.41, 49.87, "Asia/Baku"),
        .init("Bangkok", 13.76, 100.50, "Asia/Bangkok"),
        .init("Beijing", 39.90, 116.41, "Asia/Shanghai"),
        .init("Berlin", 52.52, 13.41, "Europe/Berlin"),
        .init("Buenos Aires", -34.60, -58.38, "America/Argentina/Buenos_Aires"),
        .init("Cairo", 30.04, 31.24, "Africa/Cairo"),
        .init("Cape Town", -33.92, 18.42, "Africa/Johannesburg"),
        .init("Chicago", 41.88, -87.63, "America/Chicago"),
        .init("Denver", 39.74, -104.99, "America/Denver"),
        .init("Dubai", 25.20, 55.27, "Asia/Dubai"),
        .init("Dublin", 53.35, -6.26, "Europe/Dublin"),
        .init("Helsinki", 60.17, 24.94, "Europe/Helsinki"),
        .init("Hong Kong", 22.32, 114.17, "Asia/Hong_Kong"),
        .init("Jakarta", -6.21, 106.85, "Asia/Jakarta"),
        .init("Kyiv", 50.45, 30.52, "Europe/Kyiv"),
        .init("Lagos", 6.52, 3.38, "Africa/Lagos"),
        .init("Lisbon", 38.72, -9.14, "Europe/Lisbon"),
        .init("London", 51.51, -0.13, "Europe/London"),
        .init("Los Angeles", 34.05, -118.24, "America/Los_Angeles"),
        .init("Madrid", 40.42, -3.70, "Europe/Madrid"),
        .init("Mexico City", 19.43, -99.13, "America/Mexico_City"),
        .init("Moscow", 55.76, 37.62, "Europe/Moscow"),
        .init("Mumbai", 19.08, 72.88, "Asia/Kolkata"),
        .init("Nairobi", -1.29, 36.82, "Africa/Nairobi"),
        .init("New York", 40.71, -74.01, "America/New_York"),
        .init("Oslo", 59.91, 10.75, "Europe/Oslo"),
        .init("Paris", 48.86, 2.35, "Europe/Paris"),
        .init("Prague", 50.08, 14.44, "Europe/Prague"),
        .init("Rome", 41.90, 12.50, "Europe/Rome"),
        .init("São Paulo", -23.55, -46.63, "America/Sao_Paulo"),
        .init("Seoul", 37.57, 126.98, "Asia/Seoul"),
        .init("Singapore", 1.35, 103.82, "Asia/Singapore"),
        .init("Stockholm", 59.33, 18.07, "Europe/Stockholm"),
        .init("Sydney", -33.87, 151.21, "Australia/Sydney"),
        .init("Tehran", 35.69, 51.39, "Asia/Tehran"),
        .init("Tokyo", 35.68, 139.65, "Asia/Tokyo"),
        .init("Toronto", 43.65, -79.38, "America/Toronto"),
        .init("Vienna", 48.21, 16.37, "Europe/Vienna"),
        .init("Warsaw", 52.23, 21.01, "Europe/Warsaw"),
        .init("Zurich", 47.38, 8.54, "Europe/Zurich"),
    ]

    public static func named(_ id: String?) -> SunPlace? {
        id.flatMap { id in all.first { $0.id == id } }
    }

    /// A first guess from the time zone. Without a match, the city closest to
    /// the zone's own meridian: the hours come out right even if the season's
    /// swing is another country's.
    public static func guess(for zone: TimeZone = .current) -> SunPlace {
        if let match = all.first(where: { $0.zone == zone.identifier }) { return match }
        let meridian = Double(zone.secondsFromGMT()) / 240
        return all.min { abs($0.longitude - meridian) < abs($1.longitude - meridian) } ?? all[0]
    }
}
