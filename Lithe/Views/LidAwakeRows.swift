import SwiftUI
import LitheUI

/// The lid-closed option of Stay awake: rows inside the Stay awake group, not
/// a group of its own. The threshold and status only show while it is on.
struct LidAwakeRows: View {

    private let caffeine = CaffeineService.shared
    private let lid = LidAwake.shared

    var body: some View {
        Group {
            LitheToggleRow(
                L10n.t("lid.enable"),
                hint: L10n.t("lid.enable.help"),
                isOn: Binding(
                    get: { caffeine.keepsAwakeWithLidClosed },
                    set: { caffeine.keepsAwakeWithLidClosed = $0 }
                ),
                isEnabled: !lid.isBusy
            )

            if caffeine.keepsAwakeWithLidClosed || lid.isEngaged {
                LitheSettingRow(L10n.t("lid.threshold")) {
                    LitheCapsulePicker(
                        selection: Binding(get: { lid.threshold }, set: { lid.threshold = $0 }),
                        options: LidAwakePolicy.thresholds.map { .init($0, title: L10n.t("lid.percent", $0)) },
                        fills: false
                    )
                    // The watchdog was started with the value that was set then.
                    .disabled(lid.isEngaged || lid.isBusy)
                }

                LitheSettingRow(L10n.t("lid.status")) {
                    Text(status)
                        .font(LitheDesign.smallFont)
                        .foregroundStyle(lid.isEngaged ? LitheTone.warn.color : LitheTone.neutral.color)
                    if lid.phase == .stuck {
                        Button(L10n.t("lid.revert")) { lid.revertNow() }
                            .litheButtonStyle()
                    }
                }
            }

            if let notice = lid.notice {
                Text(notice)
                    .litheFootnote()
                    .padding(.vertical, LitheDesign.s)
            }
        }
    }

    private var status: String {
        switch lid.phase {
        case .engaging: return L10n.t("lid.status.engaging")
        case .on: return L10n.t("lid.status.on")
        case .releasing: return L10n.t("lid.status.releasing")
        case .stuck: return L10n.t("lid.status.stuck")
        case .off:
            guard caffeine.keepsAwakeWithLidClosed else { return L10n.t("lid.status.off") }
            return L10n.t(caffeine.isActive ? "lid.status.idle" : "lid.status.waiting")
        }
    }
}
