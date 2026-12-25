import SwiftUI
import LitheUI

/// The trackpad group of the Desktop page: what sliding along each edge does.
struct TrackpadSection: View {

    private let service = TrackpadEdgeService.shared

    var body: some View {
        LitheCard(L10n.t("trackpad"), symbol: "rectangle.and.hand.point.up.left", footer: L10n.t("trackpad.help")) {
            LitheToggleRow(
                L10n.t("trackpad.enabled"),
                hint: L10n.t("trackpad.enabled.help"),
                isOn: Binding(get: { service.isEnabled }, set: { service.isEnabled = $0 })
            )
            .disabled(!service.isSupported)

            LitheTrackpad(symbols: service.map.symbols(), active: service.active, summary: service.map.summary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, LitheDesign.m)
                .opacity(service.isEnabled ? 1 : 0.5)

            // Six jobs and none: a menu, not a segmented control.
            ForEach(TrackpadEdge.allCases) { edge in
                LitheSettingRow(L10n.t("trackpad.edge.\(edge.rawValue)")) {
                    Picker("", selection: Binding(
                        get: { service.map[edge] },
                        set: { service.map[edge] = $0 }
                    )) {
                        ForEach(service.jobs) { job in
                            Text(L10n.t("trackpad.job.\(job.rawValue)")).tag(job)
                        }
                    }
                    .litheMenuPicker()
                }
            }

            if service.needsAccess { AccessNotice() }

            LitheToggleRow(L10n.t("trackpad.haptics"), isOn: Binding(
                get: { service.hasHaptics },
                set: { service.hasHaptics = $0 }
            ))
            LitheToggleRow(
                L10n.t("trackpad.fn"),
                hint: L10n.t("trackpad.fn.help"),
                isOn: Binding(get: { service.needsFn }, set: { service.needsFn = $0 })
            )

            LitheSettingRow(L10n.t("tour.row")) {
                Button(L10n.t("tour.show")) { TrackpadTourWindow.show() }
                    .litheButtonStyle()
            }

            if service.isEnabled, service.map.isActive, !service.isListening {
                Text(L10n.t("trackpad.missing"))
                    .litheFootnote()
                    .padding(.vertical, LitheDesign.s)
            }
        }
    }
}
