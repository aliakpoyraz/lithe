import Foundation

/// Which page of System Settings lets an app move windows and change input
/// events. It has had three names, and directions that use the wrong one send
/// people to a page that does not list Lithe.
///
/// - Up to macOS 26 it is Accessibility.
/// - 27.0 renamed it to Device Control and Data Access.
/// - 27.3 split it: Accessibility is left to assistive tools, and everything
///   else is under System & App Protection Override. That page also has a
///   lesser answer, access to a few chosen apps, which is not enough for an
///   event tap.
///
/// The address of the page has stayed the same throughout.
public enum AccessPane: String, CaseIterable, Sendable {
    case accessibility
    case deviceControl
    case protectionOverride

    public init(_ version: OperatingSystemVersion) {
        switch (version.majorVersion, version.minorVersion) {
        case (..<27, _): self = .accessibility
        case (27, ..<3): self = .deviceControl
        default: self = .protectionOverride
        }
    }

    public static let current = AccessPane(ProcessInfo.processInfo.operatingSystemVersion)

    /// The page's name as System Settings prints it.
    public var name: String { L10n.t("access.pane.\(rawValue)") }

    /// What to press there, in order.
    public var steps: [String] {
        let count = self == .protectionOverride ? 4 : 2
        return (1...count).map { L10n.t("access.steps.\(rawValue).\($0)") }
    }

    /// Whether "yes, but only for these apps" is an answer someone can give.
    public var allowsPartialGrant: Bool { self == .protectionOverride }

    public static let settingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    )!
}
