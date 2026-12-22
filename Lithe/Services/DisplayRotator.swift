import CoreGraphics
import Foundation

/// Turns a display's picture, for a monitor that stands on its side.
///
/// The only switch for this is private: System Settings goes through
/// MonitorPanel, which hands the angle to SkyLight. Both are looked up at run
/// time, so a system without them loses the setting and nothing else.
enum DisplayRotator {

    static let angles = [0, 90, 180, 270]

    private typealias Setter = @convention(c) (CGDirectDisplayID, Int32) -> Int32

    private static let setter: Setter? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let symbol = dlsym(handle, "SLSSetDisplayRotation")
        else { return nil }
        return unsafeBitCast(symbol, to: Setter.self)
    }()

    /// Displays macOS itself would offer the setting on: not the built-in panel,
    /// and not every monitor. Reads the window server, so not for a view body.
    static func rotatable() async -> Set<CGDirectDisplayID> {
        guard setter != nil else { return [] }
        return await Watchdog.run(seconds: 4, fallback: []) {
            guard dlopen("/System/Library/PrivateFrameworks/MonitorPanel.framework/MonitorPanel", RTLD_NOW) != nil,
                  let type = NSClassFromString("MPDisplayMgr") as? NSObject.Type
            else { return [] }
            let manager = type.init()
            guard manager.responds(to: NSSelectorFromString("displays")),
                  let displays = manager.value(forKey: "displays") as? [NSObject]
            else { return [] }
            return Set(displays.compactMap { display in
                // Asked first: an unknown key is an exception, not a nil.
                guard display.responds(to: NSSelectorFromString("displayID")),
                      display.responds(to: NSSelectorFromString("canChangeOrientation")),
                      (display.value(forKey: "canChangeOrientation") as? Bool) == true
                else { return nil }
                return (display.value(forKey: "displayID") as? NSNumber)?.uint32Value
            })
        }
    }

    /// Clockwise, in degrees.
    static func rotate(_ displayID: CGDirectDisplayID, to degrees: Int) async -> Bool {
        guard let setter, angles.contains(degrees) else { return false }
        return await Watchdog.run(seconds: 10, fallback: false) {
            let status = setter(displayID, Int32(degrees))
            if status != 0 { Log.display.error("rotation to \(degrees) refused (\(status)) for \(displayID)") }
            return status == 0
        }
    }
}
