import SwiftUI
import LitheUI

/// The smooth scrolling switch. One switch: the values behind it are fixed,
/// because a scroll feel is judged by hand, not by number. The permission it
/// needs is asked for once, by the section around it.
struct ScrollSettingsView: View {

    @Environment(ScrollService.self) private var scroll

    var body: some View {
        @Bindable var scroll = scroll

        LitheToggleRow(L10n.t("scroll.enable"), hint: L10n.t("scroll.enable.help"), isOn: $scroll.isEnabled)
    }
}
