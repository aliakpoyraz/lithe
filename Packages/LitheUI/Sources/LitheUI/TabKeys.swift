import CoreGraphics

/// The keys that move to the next or the previous tab in a browser.
///
/// ⌃⇥ is the one they all know, but in several of them it goes to the tab used
/// last rather than to the one alongside, and three of those in a row lead
/// nowhere. So it is only used where there is nothing better.
public enum TabKeys: Equatable, Sendable {
    /// ⌥⌘→, in everything built on Chromium and in Firefox.
    case sideways
    /// ⌥⌘↓, where the tabs are in a list down the side.
    case downwards
    /// ⌃⇥, in Safari and the others built on WebKit.
    case controlTab

    /// - Parameter browser: its bundle identifier.
    public init(browser: String) {
        let isOf: ([String]) -> Bool = { $0.contains { browser.hasPrefix($0) } }
        if isOf(["com.apple.Safari", "com.kagi.", "com.duckduckgo."]) {
            self = .controlTab
        } else if browser == "company.thebrowser.Browser" {
            self = .downwards
        } else {
            self = .sideways
        }
    }

    /// Key codes, not characters: the same on every keyboard layout.
    public func press(forward: Bool) -> (key: CGKeyCode, flags: CGEventFlags) {
        // Arrow keys carry these two marks on a real keyboard as well.
        let arrow: CGEventFlags = [.maskCommand, .maskAlternate, .maskNumericPad, .maskSecondaryFn]
        switch self {
        case .sideways: return (forward ? 0x7C : 0x7B, arrow)
        case .downwards: return (forward ? 0x7D : 0x7E, arrow)
        case .controlTab: return (0x30, forward ? .maskControl : [.maskControl, .maskShift])
        }
    }
}
