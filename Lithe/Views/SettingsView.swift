import NetworkKit
import SwiftUI
import LitheUI

/// Lithe's own preferences, its shortcuts, and what it is.
struct SettingsView: View {

    @Environment(DisplayCenter.self) private var center
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        @Bindable var settings = center.settings

        LitheCardGrid {
            LitheCard(L10n.t("app.name"), symbol: "gearshape") {
                LitheSettingRow(L10n.t("language")) {
                    Picker("", selection: $settings.language) {
                        ForEach(L10n.Language.allCases) { language in
                            Text(language.nativeName).tag(language)
                        }
                    }
                    .litheMenuPicker()
                }
                LitheToggleRow(L10n.t("settings.launchAtLogin"), isOn: Binding(
                    get: { launchAtLogin },
                    set: { newValue in
                        launchAtLogin = newValue
                        // macOS refuses registration while the user has the item
                        // disabled in System Settings; only they can undo that.
                        if !LaunchAtLogin.set(newValue) {
                            launchAtLogin = LaunchAtLogin.isEnabled
                        }
                    }
                ))
            }

            LitheCard(L10n.t("tab.display"), symbol: "display") {
                LitheToggleRow(L10n.t("settings.autoApply"), isOn: $settings.autoApplyProfiles)
                LitheToggleRow(L10n.t("settings.persist"), hint: L10n.t("settings.persist.help"), isOn: $settings.persistModeChanges)
                LitheToggleRow(L10n.t("settings.showLowRes"), isOn: $settings.showLowResolutionTwins)
                LitheToggleRow(L10n.t("settings.showHidden"), hint: L10n.t("settings.showHidden.help"), isOn: $settings.showHiddenModes)
            }

            UpdatesCard()

            LitheCard(L10n.t("hotkeys"), symbol: "command", footer: L10n.t("hotkey.help")) {
                HotkeysView()
            }
            .litheFullWidth()

        }
    }
}

/// New versions: the daily check, and a check on demand.
private struct UpdatesCard: View {

    private let updates = UpdateService.shared

    var body: some View {
        LitheCard(L10n.t("updates.title"), symbol: "arrow.down.circle", footer: L10n.t("updates.privacy")) {
            if updates.isEnabled {
                LitheToggleRow(L10n.t("updates.auto"), isOn: Binding(
                    get: { updates.automaticallyChecks },
                    set: { updates.automaticallyChecks = $0 }
                ))
                LitheSettingRow(L10n.t("updates.version", AppVersion.short), detail: lastCheck) {
                    Button(L10n.t("updates.check")) { updates.checkNow() }
                        .litheButtonStyle()
                }
            } else {
                Text(L10n.t("updates.localBuild"))
                    .font(LitheDesign.bodyFont)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, LitheDesign.s)
            }
        }
    }

    private var lastCheck: String? {
        updates.lastCheck.map {
            L10n.t("updates.lastCheck", $0.formatted(.relative(presentation: .named)))
        }
    }
}
