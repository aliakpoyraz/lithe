import SwiftUI
import LitheUI

// Kept in a file of their own so the pages that host them change by one line.

// MARK: - Window

/// The Displays page's two cards for the MacBook's own panel: turning it off
/// with the lid open, and letting brightness go past 100 on a display with HDR
/// headroom.
struct BuiltInDisplaySettings: View {

    @Environment(DisplayCenter.self) private var center
    private let detached = DetachedDisplays.shared
    private let brightness = BrightnessService.shared

    var body: some View {
        if detached.isRelevant(center.screens) {
            LitheCard(L10n.t("builtin.section"), symbol: "laptopcomputer.slash", footer: L10n.t(footnoteKey)) {
                LitheToggleRow(
                    L10n.t("builtin.off"),
                    isOn: Binding(
                        get: { detached.isBuiltInOff },
                        set: { detached.setBuiltInOff($0, screens: center.screens) }
                    ),
                    isEnabled: !(detached.isBusy || (!detached.isBuiltInOff && !detached.canTurnOffBuiltIn(center.screens)))
                )
            }
        }

        // Shown either way, but only live where a display has the headroom:
        // a switch that can be turned on and then does nothing was the bug.
        // A display with HDR plugged in brings it back by itself, through the
        // brightness probe that runs on every reconfiguration.
        let capable = center.screens.contains { brightness.supportsBoost($0) }
        LitheCard(L10n.t("xdr.section"), symbol: "sun.max.trianglebadge.exclamationmark", footer: L10n.t("xdr.help")) {
            LitheToggleRow(
                L10n.t("xdr.allow"),
                isOn: Binding(
                    get: { capable && brightness.allowsAboveHundred },
                    set: { brightness.setAllowsAboveHundred($0) }
                ),
                isEnabled: capable
            )
            // The way out of a picture lifted too far, from any app.
            LitheSettingRow(L10n.t("xdr.lift")) {
                Text(HotkeyService.shared.label(for: .resetDimming))
                    .font(LitheDesign.smallFont)
                    .foregroundStyle(.secondary)
            }
            if !capable {
                VStack(alignment: .leading, spacing: LitheDesign.s) {
                    Label(L10n.t("xdr.unavailable"), systemImage: "info.circle")
                        .font(LitheDesign.smallFont)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(L10n.t("xdr.openDisplays")) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .litheButtonStyle()
                }
                .padding(.vertical, LitheDesign.s)
            }
        }
    }

    private var footnoteKey: String {
        if detached.builtInFailed { return "builtin.failed" }
        if !detached.isBuiltInOff, let reason = detached.whyNotBuiltIn(center.screens) { return reason }
        return "builtin.help"
    }
}

// MARK: - Panel

/// The panel's display page: the same switch, shown only while it can do
/// something — the panel lit with another display beside it, or held off.
struct BuiltInDisplayPanelRow: View {

    @Environment(DisplayCenter.self) private var center
    private let detached = DetachedDisplays.shared

    var body: some View {
        if detached.isBuiltInOff || detached.canTurnOffBuiltIn(center.screens) {
            LitheSettingRow(L10n.t("builtin.off"), detail: detail) {
                LitheSwitch(
                    Binding(
                        get: { detached.isBuiltInOff },
                        set: { detached.setBuiltInOff($0, screens: center.screens) }
                    ),
                    label: L10n.t("builtin.off"),
                    isEnabled: !detached.isBusy
                )
            }
        }
    }

    private var detail: String? {
        if detached.builtInFailed { return L10n.t("builtin.failed") }
        return detached.isBuiltInOff ? L10n.t("builtin.detail.off") : nil
    }
}

// MARK: - Under the brightness slider

/// The line under a brightness slider above 100, or after a lift ended on its
/// own.
struct XDRBoostNote: View {

    let screen: ScreenInfo
    private let brightness = BrightnessService.shared

    var body: some View {
        if let level = brightness.level(for: screen), level > 100 {
            HStack(spacing: LitheDesign.s) {
                Text(L10n.t("xdr.extra", Int(((level - 100) / (BrightnessService.highest - 100) * 100).rounded())))
                    .font(LitheDesign.captionFont)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button(L10n.t("xdr.lift")) { brightness.setLevel(100, for: screen) }
                    .buttonStyle(.borderless)
                    .font(LitheDesign.captionFont)
            }
        } else if let stop = brightness.boostStop(for: screen) {
            Text(L10n.t("xdr.stopped.\(stop.rawValue)"))
                .font(LitheDesign.captionFont)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
