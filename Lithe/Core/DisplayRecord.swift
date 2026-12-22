import CoreGraphics
import Foundation
import LitheUI

/// What the system has on a display beyond what CoreGraphics says.
///
/// `CoreDisplay_DisplayCreateInfoDictionary` is not in the headers, so it is
/// looked up at runtime: without it, one answer is missing and nothing fails.
enum DisplayRecord {

    private typealias Getter = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?

    private static let getter: Getter? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_NOW),
              let symbol = dlsym(handle, "CoreDisplay_DisplayCreateInfoDictionary")
        else { return nil }
        return unsafeBitCast(symbol, to: Getter.self)
    }()

    private static func read(_ displayID: CGDirectDisplayID) -> [String: Any]? {
        getter?(displayID)?.takeRetainedValue() as? [String: Any]
    }

    /// The chip's output the display is on, `dispext0`.
    static func port(of displayID: CGDirectDisplayID) -> String? {
        (read(displayID)?["IODisplayLocation"] as? String).flatMap(DisplayPort.name)
    }

    /// A monitor on a cable, so its name is its maker's. Displays over AirPlay
    /// and ones made by software are named by people, often after themselves.
    static func isNamedByMaker(_ displayID: CGDirectDisplayID) -> Bool {
        guard let record = read(displayID) else { return false }
        func isOn(_ key: String) -> Bool { (record[key] as? NSNumber)?.boolValue ?? false }
        return record["IODisplayLocation"] is String && !isOn("kCGDisplayIsAirPlay") && !isOn("kCGDisplayIsVirtualDevice")
    }
}
