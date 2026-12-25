import Foundation

/// The backlight of the Mac's own keyboard.
///
/// There is no public way to set it. CoreBrightness, which System Settings
/// itself uses, is looked up at run time, and every method is checked for before
/// it is called; without them the light is simply not offered.
@MainActor
final class KeyboardLight {

    static let shared = KeyboardLight()

    private typealias Getter = @convention(c) (NSObject, Selector, UInt64) -> Float
    private typealias Setter = @convention(c) (NSObject, Selector, Float, UInt64) -> Bool

    private static let get = NSSelectorFromString("brightnessForKeyboard:")
    private static let set = NSSelectorFromString("setBrightness:forKeyboard:")
    private static let list = NSSelectorFromString("copyKeyboardBacklightIDs")

    private let client: NSObject?

    private init() {
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY) != nil,
              let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type
        else {
            client = nil
            return
        }
        let made = type.init()
        client = [Self.get, Self.set, Self.list].allSatisfy(made.responds(to:)) ? made : nil
    }

    /// The lit keyboards, asked each time: an external one may come and go.
    private var keyboards: [UInt64] {
        let found = client?.perform(Self.list)?.takeRetainedValue() as? [NSNumber]
        return found?.map(\.uint64Value) ?? []
    }

    var isAvailable: Bool { !keyboards.isEmpty }

    /// 0...1, or nil where no keyboard has a light.
    var level: Double? {
        get {
            guard let client, let keyboard = keyboards.first else { return nil }
            let read = unsafeBitCast(client.method(for: Self.get), to: Getter.self)
            return Double(read(client, Self.get, keyboard))
        }
        set {
            guard let client, let newValue else { return }
            let write = unsafeBitCast(client.method(for: Self.set), to: Setter.self)
            for keyboard in keyboards { _ = write(client, Self.set, Float(min(max(newValue, 0), 1)), keyboard) }
        }
    }
}
