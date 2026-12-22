import Foundation

/// One of the reasons someone installs Lithe, as the welcome window asks it.
public enum WelcomeChoice: String, CaseIterable, Identifiable, Sendable {
    case displays, microphone, mouse, awake, network, upkeep

    public enum Permission: Equatable, Sendable {
        case none
        /// Changing the wheel and the buttons.
        case accessibility
        /// Asked by macOS the first time the lid is closed, not here.
        case password
    }

    public var id: String { rawValue }

    public var permission: Permission {
        switch self {
        case .mouse: return .accessibility
        case .awake: return .password
        default: return .none
        }
    }

    /// What it puts in the panel.
    public var panelItems: [PanelItem] {
        switch self {
        case .displays: return [.brightness, .display, .profiles, .scenes]
        case .microphone: return [.micMute]
        case .mouse: return [.smoothScroll, .dockLock]
        case .awake: return [.keepAwake, .presentation]
        case .network: return [.dpi]
        case .upkeep: return [.monitor]
        }
    }
}

extension PanelLayout {

    /// The choices this panel already shows something of.
    public var choices: Set<WelcomeChoice> {
        Set(WelcomeChoice.allCases.filter { $0.panelItems.contains(where: isVisible) })
    }

    /// Brings in what was newly chosen and puts away what no longer is, and
    /// leaves the rest — its order included — as it was. Hidden is not lost:
    /// everything waits under Available. The volume slider belongs to no choice
    /// and always stays, so the panel is never empty.
    public mutating func adapt(from before: Set<WelcomeChoice>, to after: Set<WelcomeChoice>) {
        for choice in WelcomeChoice.allCases {
            switch (before.contains(choice), after.contains(choice)) {
            case (true, false): choice.panelItems.forEach { hide($0) }
            case (false, true): choice.panelItems.forEach { show($0) }
            default: break
            }
        }
    }
}
