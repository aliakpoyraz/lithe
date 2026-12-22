import SwiftUI
import LitheUI

/// The mouse group of the Desktop page: which way the wheel turns and what the
/// extra buttons do. Neither touches a trackpad or a Magic Mouse.
///
/// A file of its own, added to the page with one line, so the page can be
/// redrawn without this having to move.
struct MouseSection: View {

    private let scroll = ScrollService.shared
    private let buttons = MouseButtonService.shared

    var body: some View {
        LitheCard(L10n.t("mouse"), symbol: "computermouse", footer: L10n.t("mouse.help")) {
            ScrollSettingsView()

            LitheToggleRow(
                L10n.t("mouse.reverse.vertical"),
                hint: L10n.t("mouse.reverse.vertical.help"),
                isOn: Binding(
                    get: { scroll.reversesVertical },
                    set: { scroll.reversesVertical = $0 }
                )
            )
            LitheToggleRow(L10n.t("mouse.reverse.horizontal"), isOn: Binding(
                get: { scroll.reversesHorizontal },
                set: { scroll.reversesHorizontal = $0 }
            ))

            // Seven actions: a menu, not a segmented control.
            ForEach(MouseButton.allCases) { button in
                LitheSettingRow(L10n.t("mouse.button.\(button.key)")) {
                    Picker("", selection: Binding(
                        get: { buttons.map[button] },
                        set: { buttons.map[button] = $0 }
                    )) {
                        ForEach(MouseAction.allCases) { action in
                            Text(L10n.t("mouse.action.\(action.rawValue)")).tag(action)
                        }
                    }
                    .litheMenuPicker()
                }
            }

            // One notice covers every job of the two taps.
            if scroll.needsTap || buttons.map.isActive { AccessNotice() }
        }
    }
}
